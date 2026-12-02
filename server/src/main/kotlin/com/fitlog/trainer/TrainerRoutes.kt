package com.fitlog.trainer

import com.fitlog.account.isAdminUser
import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.AppUsers
import com.fitlog.core.ErrorCode
import com.fitlog.core.Ids
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.Times
import com.fitlog.core.TrainerInvites
import com.fitlog.core.TrainerLinks
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.dbQuery
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.security.Bucket
import com.fitlog.security.withRateLimit
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.patch
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import org.jetbrains.exposed.exceptions.ExposedSQLException
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.max
import org.jetbrains.exposed.sql.select
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.security.SecureRandom
import java.time.Duration
import java.time.Instant
import java.util.UUID

/** 초대 코드 글자: 대문자+숫자에서 헷갈리는 0 O 1 I L 제외 */
private const val CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
private const val CODE_LENGTH = 8
private val random = SecureRandom()

internal fun generateInviteCode(): String = String(CharArray(CODE_LENGTH) { CODE_ALPHABET[random.nextInt(CODE_ALPHABET.length)] })

/** 입력 코드 정규화: 공백·하이픈 제거, 대문자 */
internal fun normalizeInviteCode(raw: String): String = raw.filter { !it.isWhitespace() && it != '-' }.uppercase()

private const val INVITE_DEFAULT_DAYS = 7
private const val INVITE_MAX_DAYS = 30
private const val NOTE_MAX = 100
private const val LABEL_MAX = 50

private fun inviteState(r: ResultRow, now: Instant): String = when {
    r[TrainerInvites.revokedAt] != null -> "REVOKED"
    !r[TrainerInvites.expiresAt].isAfter(now) -> "EXPIRED"
    r[TrainerInvites.usedCount] >= r[TrainerInvites.maxUses] -> "USED_UP"
    else -> "ACTIVE"
}

private fun ResultRow.toInvite(now: Instant) = Invite(
    id = this[TrainerInvites.id], code = this[TrainerInvites.code], note = this[TrainerInvites.note],
    maxUses = this[TrainerInvites.maxUses], usedCount = this[TrainerInvites.usedCount],
    expiresAt = this[TrainerInvites.expiresAt], createdAt = this[TrainerInvites.createdAt], state = inviteState(this, now),
)

private fun invalidInvite(): Nothing = throw ApiException(ErrorCode.INVITE_INVALID, "invite code is invalid or expired")

/**
 * 회원이 쓸 수 있는 초대인지 확인(미리보기·수락 공용). 없음·만료·취소·소진·트레이너 꺼짐 404 INVITE_INVALID,
 * 자기 초대 409 INVITE_SELF, 이미 연결 409 ALREADY_LINKED. [lock] 이면 행 잠금(동시 수락에서 max_uses 보장)
 */
private fun Transaction.usableInvite(rawCode: String, memberId: UUID, lock: Boolean): Pair<ResultRow, ResultRow> {
    val code = normalizeInviteCode(rawCode)
    if (code.length != CODE_LENGTH) invalidInvite()
    val q = TrainerInvites.selectAll().where { TrainerInvites.code eq code }
    val inv = (if (lock) q.forUpdate() else q).singleOrNull() ?: invalidInvite()
    val now = Times.now()
    if (inv[TrainerInvites.revokedAt] != null || !inv[TrainerInvites.expiresAt].isAfter(now)) invalidInvite()
    val trainer = AppUsers.selectAll().where {
        (AppUsers.id eq inv[TrainerInvites.trainerId]) and AppUsers.disabledAt.isNull()
    }.singleOrNull()
    if (trainer == null || !trainer[AppUsers.trainerEnabled]) invalidInvite()
    if (inv[TrainerInvites.trainerId] == memberId) throw ApiException(ErrorCode.INVITE_SELF, "you cannot use your own invite")
    val linked = TrainerLinks.selectAll().where {
        (TrainerLinks.trainerId eq inv[TrainerInvites.trainerId]) and (TrainerLinks.memberId eq memberId) and (TrainerLinks.status eq "ACTIVE")
    }.any()
    if (linked) throw ApiException(ErrorCode.ALREADY_LINKED, "already linked to this trainer")
    if (inv[TrainerInvites.usedCount] >= inv[TrainerInvites.maxUses]) invalidInvite()
    return inv to trainer
}

private fun Transaction.myTrainer(link: ResultRow): MyTrainer {
    val t = AppUsers.selectAll().where { AppUsers.id eq link[TrainerLinks.trainerId] }.single()
    return MyTrainer(
        link[TrainerLinks.id], UserRef(t[AppUsers.id], t.displayNameOf()), link[TrainerLinks.shareBody], link[TrainerLinks.createdAt],
    )
}

private fun Transaction.endLink(linkId: UUID, by: UUID) {
    TrainerLinks.update({ TrainerLinks.id eq linkId }) {
        it[status] = "ENDED"
        it[endedAt] = Times.now()
        it[endedBy] = by
    }
}

private fun Transaction.memberSummary(trainerId: UUID, link: ResultRow, member: ResultRow): MemberSummary {
    val m = member[AppUsers.id]
    val maxStart = WorkoutSessions.startedAt.max()
    val last = WorkoutSessions.select(maxStart).where { (WorkoutSessions.userId eq m) and WorkoutSessions.deletedAt.isNull() }
        .single()[maxStart]
    val weekAgo = Times.now().minus(Duration.ofDays(7))
    val recent = WorkoutSessions.selectAll().where {
        (WorkoutSessions.userId eq m) and WorkoutSessions.deletedAt.isNull() and (WorkoutSessions.startedAt greaterEq weekAgo)
    }.count().toInt()
    val programs = ProgramInstances.selectAll().where {
        (ProgramInstances.userId eq m) and ProgramInstances.deletedAt.isNull() and (ProgramInstances.status eq "ACTIVE")
    }.orderBy(ProgramInstances.createdAt to SortOrder.DESC).map {
        ActiveProgramRef(it[ProgramInstances.id], activeName(it), it[ProgramInstances.assignedBy] == trainerId)
    }
    return MemberSummary(
        linkId = link[TrainerLinks.id],
        member = MemberRef(m, member.displayNameOf(), member[AppUsers.email]),
        label = link[TrainerLinks.memberLabel],
        shareBody = link[TrainerLinks.shareBody],
        since = link[TrainerLinks.createdAt],
        lastSessionAt = last,
        sessionsLast7d = recent,
        activePrograms = programs,
        unreadFeedback = unreadFeedbackForTrainer(trainerId, m),
    )
}

/** 인스턴스 이름: 정의 사본의 name(없으면 프로그램 이름) */
internal fun Transaction.activeName(instance: ResultRow): String {
    val fromDef = runCatching {
        (com.fitlog.core.AppJson.parseToJsonElement(instance[ProgramInstances.definition]) as kotlinx.serialization.json.JsonObject)["name"]
            ?.let { (it as? kotlinx.serialization.json.JsonPrimitive)?.content }
    }.getOrNull()
    return fromDef ?: Programs.selectAll().where { Programs.id eq instance[ProgramInstances.programId] }.singleOrNull()?.get(Programs.name) ?: ""
}

internal fun Transaction.memberSummaryOf(trainerId: UUID, memberId: UUID): MemberSummary {
    val link = requireLink(trainerId, memberId)
    val member = AppUsers.selectAll().where { AppUsers.id eq memberId }.single()
    return memberSummary(trainerId, link, member)
}

/** contracts/v2.0/trainer.md 3.1·3.2. authenticate 블록 안에서 /v1 아래에 등록한다 */
fun Route.trainerRoutes(config: AppConfig) {
    // ---- 3.1 역할
    put("/me/trainer") {
        val uid = call.userId
        val body = call.receive<SetRoleRequest>()
        val enabled = dbQuery {
            if (body.enabled && !config.trainerSelfEnable && !isAdminUser(config, uid)) {
                throw ApiException(ErrorCode.TRAINER_SELF_ENABLE_OFF, "only an administrator can enable trainer mode")
            }
            setTrainerEnabled(uid, body.enabled)
        }
        call.respond(TrainerEnabledResponse(enabled))
    }

    // ---- 3.2 트레이너 쪽 초대
    post("/trainer/invites") {
        val uid = call.userId
        val req = call.receive<CreateInviteRequest>()
        val note = req.note?.trim()?.takeIf { it.isNotEmpty() }
        if (note != null && note.length > NOTE_MAX) validation("note must be at most $NOTE_MAX characters", "note")
        val maxUses = req.maxUses ?: 1
        if (maxUses !in 1..100) validation("maxUses must be between 1 and 100", "maxUses")
        val days = req.expiresInDays ?: INVITE_DEFAULT_DAYS
        if (days !in 1..INVITE_MAX_DAYS) validation("expiresInDays must be between 1 and $INVITE_MAX_DAYS", "expiresInDays")
        val invite = dbQuery {
            requireTrainer(uid)
            val now = Times.now()
            var code = generateInviteCode()
            while (TrainerInvites.selectAll().where { TrainerInvites.code eq code }.any()) code = generateInviteCode()
            val id = Ids.newId()
            TrainerInvites.insert {
                it[TrainerInvites.id] = id
                it[trainerId] = uid
                it[TrainerInvites.code] = code
                it[TrainerInvites.note] = note
                it[TrainerInvites.maxUses] = maxUses
                it[usedCount] = 0
                it[expiresAt] = now.plus(Duration.ofDays(days.toLong()))
                it[createdAt] = now
            }
            TrainerInvites.selectAll().where { TrainerInvites.id eq id }.single().toInvite(now)
        }
        call.respond(HttpStatusCode.Created, invite)
    }

    get("/trainer/invites") {
        val uid = call.userId
        val items = dbQuery {
            requireTrainer(uid)
            val now = Times.now()
            TrainerInvites.selectAll().where { TrainerInvites.trainerId eq uid }
                .orderBy(TrainerInvites.createdAt to SortOrder.DESC, TrainerInvites.id to SortOrder.DESC)
                .limit(50).map { it.toInvite(now) }
        }
        call.respond(InviteList(items))
    }

    delete("/trainer/invites/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        dbQuery {
            requireTrainer(uid)
            val row = TrainerInvites.selectAll().where { (TrainerInvites.id eq id) and (TrainerInvites.trainerId eq uid) }.singleOrNull()
                ?: notFound("invite not found")
            if (row[TrainerInvites.revokedAt] == null) {
                TrainerInvites.update({ TrainerInvites.id eq id }) { it[revokedAt] = Times.now() }
            }
        }
        call.respond(HttpStatusCode.NoContent)
    }

    // ---- 3.2 회원 쪽 미리보기·수락(코드 추측 방지: AUTH 버킷)
    withRateLimit(config, Bucket.AUTH) {
        get("/trainer-invites/{code}") {
            val uid = call.userId
            val code = call.parameters["code"] ?: invalidInvite()
            val preview = dbQuery {
                val (inv, trainer) = usableInvite(code, uid, lock = false)
                InvitePreview(inv[TrainerInvites.code], UserRef(trainer[AppUsers.id], trainer.displayNameOf()), inv[TrainerInvites.expiresAt])
            }
            call.respond(preview)
        }

        post("/trainer-invites/{code}/accept") {
            val uid = call.userId
            val code = call.parameters["code"] ?: invalidInvite()
            val req = runCatching { call.receive<AcceptInviteRequest>() }.getOrDefault(AcceptInviteRequest())
            val mine = try {
                dbQuery {
                    val (inv, _) = usableInvite(code, uid, lock = true)
                    val linkId = Ids.newId()
                    TrainerLinks.insert {
                        it[id] = linkId
                        it[trainerId] = inv[TrainerInvites.trainerId]
                        it[memberId] = uid
                        it[inviteId] = inv[TrainerInvites.id]
                        it[status] = "ACTIVE"
                        it[shareBody] = req.shareBody ?: true
                        it[createdAt] = Times.now()
                    }
                    TrainerInvites.update({ TrainerInvites.id eq inv[TrainerInvites.id] }) {
                        it[usedCount] = inv[TrainerInvites.usedCount] + 1
                    }
                    myTrainer(TrainerLinks.selectAll().where { TrainerLinks.id eq linkId }.single())
                }
            } catch (e: ExposedSQLException) {
                if (e.sqlState == "23505") throw ApiException(ErrorCode.ALREADY_LINKED, "already linked to this trainer")
                throw e
            }
            call.respond(HttpStatusCode.Created, mine)
        }
    }

    // ---- 3.2 회원의 연결 관리
    get("/me/trainers") {
        val uid = call.userId
        val items = dbQuery {
            TrainerLinks.selectAll().where { (TrainerLinks.memberId eq uid) and (TrainerLinks.status eq "ACTIVE") }
                .orderBy(TrainerLinks.createdAt to SortOrder.ASC).map { myTrainer(it) }
        }
        call.respond(MyTrainerList(items))
    }

    patch("/me/trainers/{linkId}") {
        val uid = call.userId
        val linkId = Ids.parse(call.parameters["linkId"], "linkId")
        val req = call.receive<PatchMyTrainerRequest>()
        val mine = dbQuery {
            ownActiveLink(uid, linkId)
            TrainerLinks.update({ TrainerLinks.id eq linkId }) { it[shareBody] = req.shareBody }
            myTrainer(TrainerLinks.selectAll().where { TrainerLinks.id eq linkId }.single())
        }
        call.respond(mine)
    }

    delete("/me/trainers/{linkId}") {
        val uid = call.userId
        val linkId = Ids.parse(call.parameters["linkId"], "linkId")
        dbQuery {
            ownActiveLink(uid, linkId)
            endLink(linkId, uid)
        }
        call.respond(HttpStatusCode.NoContent)
    }

    // ---- 3.2 트레이너의 회원 목록·관리
    get("/trainer/members") {
        val uid = call.userId
        val items = dbQuery {
            requireTrainer(uid)
            val links = TrainerLinks.selectAll().where { (TrainerLinks.trainerId eq uid) and (TrainerLinks.status eq "ACTIVE") }
                .orderBy(TrainerLinks.createdAt to SortOrder.ASC).toList()
            val members = AppUsers.selectAll().where {
                (AppUsers.id inList links.map { it[TrainerLinks.memberId] }) and AppUsers.disabledAt.isNull()
            }.associateBy { it[AppUsers.id] }
            links.mapNotNull { l -> members[l[TrainerLinks.memberId]]?.let { memberSummary(uid, l, it) } }
        }
        call.respond(MemberSummaryList(items))
    }

    patch("/trainer/members/{m}") {
        val ctx = call.trainerCtx()
        val req = call.receive<PatchMemberRequest>()
        val label = req.label?.trim()?.takeIf { it.isNotEmpty() }
        if (label != null && label.length > LABEL_MAX) validation("label must be at most $LABEL_MAX characters", "label")
        val summary = dbQuery {
            TrainerLinks.update({ TrainerLinks.id eq ctx.link[TrainerLinks.id] }) { it[memberLabel] = label }
            memberSummaryOf(ctx.trainerId, ctx.memberId)
        }
        call.respond(summary)
    }

    delete("/trainer/members/{m}") {
        val ctx = call.trainerCtx()
        dbQuery { endLink(ctx.link[TrainerLinks.id], ctx.trainerId) }
        call.respond(HttpStatusCode.NoContent)
    }
}

private fun Transaction.ownActiveLink(memberId: UUID, linkId: UUID): ResultRow =
    TrainerLinks.selectAll().where {
        (TrainerLinks.id eq linkId) and (TrainerLinks.memberId eq memberId) and (TrainerLinks.status eq "ACTIVE")
    }.singleOrNull() ?: notFound("trainer link not found")

/**
 * 트레이너 기능 켜기·끄기(본인·관리자 경로 공용). 끄기는 활성 연결이 있으면 409 HAS_ACTIVE_MEMBERS.
 * 호출한 쪽이 켜도 되는지(TRAINER_SELF_ENABLE) 먼저 확인한다
 */
internal fun Transaction.setTrainerEnabled(uid: UUID, enabled: Boolean): Boolean {
    if (!AppUsers.selectAll().where { AppUsers.id eq uid }.any()) notFound("user not found")
    if (!enabled) {
        val has = TrainerLinks.selectAll().where { (TrainerLinks.trainerId eq uid) and (TrainerLinks.status eq "ACTIVE") }.any()
        if (has) throw ApiException(ErrorCode.HAS_ACTIVE_MEMBERS, "end all active member links first")
    }
    AppUsers.update({ AppUsers.id eq uid }) {
        it[trainerEnabled] = enabled
        it[updatedAt] = Times.now()
    }
    return enabled
}
