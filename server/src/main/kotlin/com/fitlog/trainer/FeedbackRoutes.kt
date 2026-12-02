package com.fitlog.trainer

import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.AppUsers
import com.fitlog.core.ErrorCode
import com.fitlog.core.Ids
import com.fitlog.core.ProgramInstances
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.TrainerFeedbackReads
import com.fitlog.core.TrainerFeedbacks
import com.fitlog.core.TrainerLinks
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.core.dbQuery
import com.fitlog.core.forbidden
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.core.validation
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.patch
import io.ktor.server.routing.post
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.neq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.notInSubQuery
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.insertIgnore
import org.jetbrains.exposed.sql.select
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.util.UUID

private val TARGET_TYPES = setOf("SESSION", "SESSION_EXERCISE", "SET", "PROGRAM_INSTANCE")
private const val BODY_MAX = 2000

private fun targetNotFound(msg: String = "feedback target not found"): Nothing = throw ApiException(ErrorCode.TARGET_NOT_FOUND, msg)

private fun checkBody(raw: String): String {
    val b = raw.trim()
    if (b.length !in 1..BODY_MAX) validation("body must be 1-$BODY_MAX characters", "body")
    return b
}

/** 피드백 행들을 응답으로. [viewer] 기준 read(자기가 쓴 것은 항상 true) */
private fun Transaction.toFeedbacks(rows: List<ResultRow>, viewer: UUID): List<Feedback> {
    if (rows.isEmpty()) return emptyList()
    val ids = rows.map { it[TrainerFeedbacks.id] }
    val readIds = TrainerFeedbackReads.select(TrainerFeedbackReads.feedbackId)
        .where { (TrainerFeedbackReads.userId eq viewer) and (TrainerFeedbackReads.feedbackId inList ids) }
        .map { it[TrainerFeedbackReads.feedbackId] }.toSet()
    val authors = assignedByMap(rows.map { it[TrainerFeedbacks.authorId] })
    return rows.map { r ->
        val author = r[TrainerFeedbacks.authorId]
        Feedback(
            id = r[TrainerFeedbacks.id], memberId = r[TrainerFeedbacks.memberId],
            author = FeedbackAuthor(author, authors[author]?.displayName ?: "", author != r[TrainerFeedbacks.memberId]),
            targetType = r[TrainerFeedbacks.targetType], targetId = r[TrainerFeedbacks.targetId],
            sessionId = r[TrainerFeedbacks.sessionId], parentId = r[TrainerFeedbacks.parentId], body = r[TrainerFeedbacks.body],
            createdAt = r[TrainerFeedbacks.createdAt], updatedAt = r[TrainerFeedbacks.updatedAt],
            read = author == viewer || r[TrainerFeedbacks.id] in readIds,
        )
    }
}

/**
 * 이 트레이너가 볼 수 있는 회원 피드백(삭제 제외, 최근순): 첫 글을 이 트레이너가 쓴 대화(답글 포함)만.
 * 같은 회원을 맡은 다른 트레이너의 피드백과 그 답글은 보이지 않는다.
 */
internal fun Transaction.trainerThreads(trainerId: UUID, memberId: UUID, sessionId: UUID? = null): List<ResultRow> {
    val all = TrainerFeedbacks.selectAll().where {
        val c = TrainerFeedbacks.memberId eq memberId
        if (sessionId != null) c and (TrainerFeedbacks.sessionId eq sessionId) else c
    }.toList()
    val byId = all.associateBy { it[TrainerFeedbacks.id] }
    fun rootAuthor(r: ResultRow): UUID {
        var cur = r
        var guard = 0
        while (guard++ < 100) cur = cur[TrainerFeedbacks.parentId]?.let { byId[it] } ?: break
        return cur[TrainerFeedbacks.authorId]
    }
    return all.filter { it[TrainerFeedbacks.deletedAt] == null && rootAuthor(it) == trainerId }
        .sortedWith(compareByDescending<ResultRow> { it[TrainerFeedbacks.createdAt] }.thenByDescending { it[TrainerFeedbacks.id] })
}

/** 트레이너 기준 안 읽은 회원 답글 수(자기 대화의 회원 글 중 읽음 표시 없는 것) */
internal fun Transaction.unreadFeedbackForTrainer(trainerId: UUID, memberId: UUID): Int {
    val mine = trainerThreads(trainerId, memberId).filter { it[TrainerFeedbacks.authorId] == memberId }
    if (mine.isEmpty()) return 0
    val ids = mine.map { it[TrainerFeedbacks.id] }
    val read = TrainerFeedbackReads.select(TrainerFeedbackReads.feedbackId)
        .where { (TrainerFeedbackReads.userId eq trainerId) and (TrainerFeedbackReads.feedbackId inList ids) }
        .map { it[TrainerFeedbackReads.feedbackId] }.toSet()
    return ids.count { it !in read }
}

/** 세션 id → 이 트레이너가 볼 수 있는 피드백 수(세션·종목·세트 대상 전부) */
internal fun Transaction.feedbackCountBySession(trainerId: UUID, memberId: UUID, sessionIds: Collection<UUID>): Map<UUID, Int> {
    if (sessionIds.isEmpty()) return emptyMap()
    val want = sessionIds.toSet()
    return trainerThreads(trainerId, memberId).mapNotNull { it[TrainerFeedbacks.sessionId] }.filter { it in want }
        .groupingBy { it }.eachCount()
}

/** 이 트레이너가 볼 수 있는 피드백 응답(세션 상세용 등) */
internal fun Transaction.trainerFeedbackFor(trainerId: UUID, memberId: UUID, sessionId: UUID? = null, limit: Int? = null): List<Feedback> {
    val rows = trainerThreads(trainerId, memberId, sessionId).let { if (limit != null) it.take(limit) else it }
    return toFeedbacks(rows, trainerId)
}

/** 피드백 대상이 회원 것인지 확인하고 (세션 안이면) 세션 id 를 돌려준다. 없으면 404 TARGET_NOT_FOUND */
private fun Transaction.resolveTarget(memberId: UUID, type: String, targetId: UUID): UUID? = when (type) {
    "SESSION" -> {
        WorkoutSessions.selectAll().where {
            (WorkoutSessions.id eq targetId) and (WorkoutSessions.userId eq memberId) and WorkoutSessions.deletedAt.isNull()
        }.singleOrNull() ?: targetNotFound("session not found")
        targetId
    }
    "SESSION_EXERCISE" -> {
        SessionExercises.join(WorkoutSessions, JoinType.INNER, SessionExercises.sessionId, WorkoutSessions.id).selectAll().where {
            (SessionExercises.id eq targetId) and SessionExercises.deletedAt.isNull() and
                (WorkoutSessions.userId eq memberId) and WorkoutSessions.deletedAt.isNull()
        }.singleOrNull()?.get(SessionExercises.sessionId) ?: targetNotFound("session exercise not found")
    }
    "SET" -> {
        WorkoutSets.join(SessionExercises, JoinType.INNER, WorkoutSets.sessionExerciseId, SessionExercises.id)
            .join(WorkoutSessions, JoinType.INNER, SessionExercises.sessionId, WorkoutSessions.id).selectAll().where {
                (WorkoutSets.id eq targetId) and WorkoutSets.deletedAt.isNull() and SessionExercises.deletedAt.isNull() and
                    (WorkoutSessions.userId eq memberId) and WorkoutSessions.deletedAt.isNull()
            }.singleOrNull()?.get(SessionExercises.sessionId) ?: targetNotFound("set not found")
    }
    "PROGRAM_INSTANCE" -> {
        ProgramInstances.selectAll().where {
            (ProgramInstances.id eq targetId) and (ProgramInstances.userId eq memberId) and ProgramInstances.deletedAt.isNull()
        }.singleOrNull() ?: targetNotFound("program instance not found")
        null
    }
    else -> validation("targetType must be one of $TARGET_TYPES", "targetType")
}

private fun Transaction.insertFeedback(
    memberId: UUID, authorId: UUID, targetType: String, targetId: UUID, sessionId: UUID?, parentId: UUID?, body: String,
): UUID {
    val id = Ids.newId()
    val now = Times.now()
    TrainerFeedbacks.insert {
        it[TrainerFeedbacks.id] = id
        it[TrainerFeedbacks.memberId] = memberId
        it[TrainerFeedbacks.authorId] = authorId
        it[TrainerFeedbacks.targetType] = targetType
        it[TrainerFeedbacks.targetId] = targetId
        it[TrainerFeedbacks.sessionId] = sessionId
        it[TrainerFeedbacks.parentId] = parentId
        it[TrainerFeedbacks.body] = body
        it[createdAt] = now
        it[updatedAt] = now
    }
    return id
}

private fun Transaction.feedbackById(id: UUID): ResultRow? =
    TrainerFeedbacks.selectAll().where { (TrainerFeedbacks.id eq id) and TrainerFeedbacks.deletedAt.isNull() }.singleOrNull()

/** 첫 글(루트)을 쓴 사람. 부모가 지워졌어도 거슬러 올라간다 */
private fun Transaction.rootAuthor(row: ResultRow): UUID {
    var cur = row
    var guard = 0
    while (guard++ < 100) {
        val pid = cur[TrainerFeedbacks.parentId] ?: break
        cur = TrainerFeedbacks.selectAll().where { TrainerFeedbacks.id eq pid }.singleOrNull() ?: break
    }
    return cur[TrainerFeedbacks.authorId]
}

private fun Transaction.activeLinkExists(trainerId: UUID, memberId: UUID): Boolean = TrainerLinks.selectAll().where {
    (TrainerLinks.trainerId eq trainerId) and (TrainerLinks.memberId eq memberId) and (TrainerLinks.status eq "ACTIVE")
}.any()

private fun limitOf(raw: String?): Int {
    val n = raw?.let { it.toIntOrNull() ?: validation("limit must be an integer", "limit") } ?: 50
    if (n !in 1..200) validation("limit must be between 1 and 200", "limit")
    return n
}

private fun parseUuidQuery(raw: String?, field: String): UUID? = raw?.takeIf { it.isNotBlank() }?.let { Ids.parse(it, field) }

/** contracts/v2.0/trainer.md 3.5. authenticate 블록 안에서 /v1 아래에 등록한다 */
fun Route.feedbackRoutes(config: AppConfig) {
    // ---- 트레이너
    post("/trainer/members/{m}/feedback") {
        val ctx = call.trainerCtx()
        val req = call.receive<CreateFeedbackRequest>()
        val body = checkBody(req.body)
        val created = dbQuery {
            lockUser(ctx.memberId)
            val parent = req.parentId?.let { pid ->
                val p = feedbackById(pid)
                // 내 대화(첫 글이 내가 쓴 것)에만 답글을 이어 쓸 수 있다
                if (p == null || p[TrainerFeedbacks.memberId] != ctx.memberId || rootAuthor(p) != ctx.trainerId) {
                    targetNotFound("parent feedback not found")
                }
                p
            }
            val type: String
            val target: UUID
            val session: UUID?
            if (parent != null) {
                type = parent[TrainerFeedbacks.targetType]
                target = parent[TrainerFeedbacks.targetId]
                session = parent[TrainerFeedbacks.sessionId]
            } else {
                type = req.targetType ?: validation("targetType is required", "targetType")
                target = req.targetId ?: validation("targetId is required", "targetId")
                session = resolveTarget(ctx.memberId, type, target)
            }
            val id = insertFeedback(ctx.memberId, ctx.trainerId, type, target, session, parent?.get(TrainerFeedbacks.id), body)
            toFeedbacks(listOf(TrainerFeedbacks.selectAll().where { TrainerFeedbacks.id eq id }.single()), ctx.trainerId).single()
        }
        call.respond(HttpStatusCode.Created, created)
    }

    get("/trainer/members/{m}/feedback") {
        val ctx = call.trainerCtx()
        val sessionId = parseUuidQuery(call.request.queryParameters["sessionId"], "sessionId")
        val limit = limitOf(call.request.queryParameters["limit"])
        call.respond(FeedbackList(dbQuery { trainerFeedbackFor(ctx.trainerId, ctx.memberId, sessionId, limit) }))
    }

    // ---- 회원
    get("/feedback") {
        val uid = call.userId
        val q = call.request.queryParameters
        val sessionId = parseUuidQuery(q["sessionId"], "sessionId")
        val unreadOnly = q["unreadOnly"]?.toBooleanStrictOrNull() ?: false
        val limit = limitOf(q["limit"])
        val items = dbQuery {
            val readByMe = TrainerFeedbackReads.select(TrainerFeedbackReads.feedbackId).where { TrainerFeedbackReads.userId eq uid }
            val rows = TrainerFeedbacks.selectAll().where {
                var c = (TrainerFeedbacks.memberId eq uid) and TrainerFeedbacks.deletedAt.isNull()
                if (sessionId != null) c = c and (TrainerFeedbacks.sessionId eq sessionId)
                if (unreadOnly) c = c and (TrainerFeedbacks.authorId neq uid) and (TrainerFeedbacks.id notInSubQuery readByMe)
                c
            }.orderBy(TrainerFeedbacks.createdAt to SortOrder.DESC, TrainerFeedbacks.id to SortOrder.DESC).limit(limit).toList()
            toFeedbacks(rows, uid)
        }
        call.respond(FeedbackList(items))
    }

    get("/feedback/unread-count") {
        val uid = call.userId
        val count = dbQuery {
            val readByMe = TrainerFeedbackReads.select(TrainerFeedbackReads.feedbackId).where { TrainerFeedbackReads.userId eq uid }
            TrainerFeedbacks.selectAll().where {
                (TrainerFeedbacks.memberId eq uid) and TrainerFeedbacks.deletedAt.isNull() and (TrainerFeedbacks.authorId neq uid) and
                    (TrainerFeedbacks.id notInSubQuery readByMe)
            }.count().toInt()
        }
        call.respond(UnreadCount(count))
    }

    post("/feedback") {
        val uid = call.userId
        val req = call.receive<ReplyRequest>()
        val body = checkBody(req.body)
        val created = dbQuery {
            lockUser(uid)
            val parent = feedbackById(req.parentId)
            if (parent == null || parent[TrainerFeedbacks.memberId] != uid) targetNotFound("parent feedback not found")
            val id = insertFeedback(
                uid, uid, parent[TrainerFeedbacks.targetType], parent[TrainerFeedbacks.targetId], parent[TrainerFeedbacks.sessionId],
                parent[TrainerFeedbacks.id], body,
            )
            toFeedbacks(listOf(TrainerFeedbacks.selectAll().where { TrainerFeedbacks.id eq id }.single()), uid).single()
        }
        call.respond(HttpStatusCode.Created, created)
    }

    patch("/feedback/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val body = checkBody(call.receive<EditFeedbackRequest>().body)
        val updated = dbQuery {
            val row = feedbackById(id)
            if (row == null || (row[TrainerFeedbacks.authorId] != uid && row[TrainerFeedbacks.memberId] != uid)) notFound("feedback not found")
            if (row[TrainerFeedbacks.authorId] != uid) forbidden("only the author can edit")
            TrainerFeedbacks.update({ TrainerFeedbacks.id eq id }) {
                it[TrainerFeedbacks.body] = body
                it[updatedAt] = Times.now()
            }
            toFeedbacks(listOf(TrainerFeedbacks.selectAll().where { TrainerFeedbacks.id eq id }.single()), uid).single()
        }
        call.respond(updated)
    }

    delete("/feedback/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        dbQuery {
            val row = TrainerFeedbacks.selectAll().where { TrainerFeedbacks.id eq id }.singleOrNull()
            if (row == null || (row[TrainerFeedbacks.authorId] != uid && row[TrainerFeedbacks.memberId] != uid)) notFound("feedback not found")
            if (row[TrainerFeedbacks.authorId] != uid) forbidden("only the author can delete")
            if (row[TrainerFeedbacks.deletedAt] == null) {
                val now = Times.now()
                TrainerFeedbacks.update({ TrainerFeedbacks.id eq id }) {
                    it[deletedAt] = now
                    it[updatedAt] = now
                }
            }
        }
        call.respond(HttpStatusCode.NoContent)
    }

    post("/feedback/read") {
        val uid = call.userId
        val req = call.receive<ReadFeedbackRequest>()
        if (req.ids.size > 500) validation("ids must have at most 500 items", "ids")
        dbQuery {
            val rows = TrainerFeedbacks.selectAll().where {
                (TrainerFeedbacks.id inList req.ids.toSet()) and TrainerFeedbacks.deletedAt.isNull()
            }.toList()
            val linkedMembers = HashMap<UUID, Boolean>()
            val now = Times.now()
            for (r in rows) {
                if (r[TrainerFeedbacks.authorId] == uid) continue // 내가 쓴 것은 늘 읽음
                // 내가 받은 회원 본인이거나, 내가 맡은 회원의 내 대화인 것만 처리하고 나머지는 무시
                val visible = r[TrainerFeedbacks.memberId] == uid ||
                    (linkedMembers.getOrPut(r[TrainerFeedbacks.memberId]) { activeLinkExists(uid, r[TrainerFeedbacks.memberId]) } &&
                        rootAuthor(r) == uid)
                if (!visible) continue
                TrainerFeedbackReads.insertIgnore {
                    it[feedbackId] = r[TrainerFeedbacks.id]
                    it[userId] = uid
                    it[readAt] = now
                }
            }
        }
        call.respond(HttpStatusCode.NoContent)
    }
}
