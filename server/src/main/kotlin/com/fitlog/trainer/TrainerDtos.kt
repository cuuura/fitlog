@file:UseSerializers(InstantSerializer::class, UUIDSerializer::class)

package com.fitlog.trainer

import com.fitlog.core.AppUsers
import com.fitlog.core.InstantSerializer
import com.fitlog.core.UUIDSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.selectAll
import java.time.Instant
import java.util.UUID

/** 사용자 표시 이름: displayName 이 없으면 이메일 앞부분 */
internal fun ResultRow.displayNameOf(): String =
    this[AppUsers.displayName]?.takeIf { it.isNotBlank() } ?: this[AppUsers.email].substringBefore('@')

/** 프로그램·인스턴스 응답의 `assignedBy` (additive, 트레이너 탈퇴 후엔 생략) */
@Serializable
data class AssignedBy(val id: UUID, val displayName: String)

/** 사용자 id 들 → AssignedBy. 없는 id 는 빠진다 */
internal fun Transaction.assignedByMap(ids: Collection<UUID?>): Map<UUID, AssignedBy> {
    val set = ids.filterNotNull().toSet()
    if (set.isEmpty()) return emptyMap()
    return AppUsers.selectAll().where { AppUsers.id inList set }
        .associate { it[AppUsers.id] to AssignedBy(it[AppUsers.id], it.displayNameOf()) }
}

internal fun Transaction.assignedByOf(id: UUID?): AssignedBy? = if (id == null) null else assignedByMap(listOf(id))[id]

/** program-history.md 0절: 트레이너 변경 주체. label = 표시 이름(없으면 id) */
internal fun Transaction.trainerActor(trainerId: UUID): com.fitlog.program.history.ChangeActor =
    com.fitlog.program.history.ChangeActor.trainer(
        AppUsers.selectAll().where { AppUsers.id eq trainerId }.singleOrNull()?.displayNameOf() ?: trainerId.toString(),
    )

@Serializable
data class UserRef(val id: UUID, val displayName: String)

@Serializable
data class MemberRef(val id: UUID, val displayName: String, val email: String)

@Serializable
data class SetRoleRequest(val enabled: Boolean)

@Serializable
data class TrainerEnabledResponse(val trainerEnabled: Boolean)

// ---------------------------------------------------------------- 초대·연결

@Serializable
data class CreateInviteRequest(val note: String? = null, val maxUses: Int? = null, val expiresInDays: Int? = null)

@Serializable
data class Invite(
    val id: UUID,
    val code: String,
    val note: String? = null,
    val maxUses: Int,
    val usedCount: Int,
    val expiresAt: Instant,
    val createdAt: Instant,
    /** ACTIVE | USED_UP | EXPIRED | REVOKED */
    val state: String,
)

@Serializable
data class InviteList(val items: List<Invite>)

@Serializable
data class InvitePreview(val code: String, val trainer: UserRef, val expiresAt: Instant)

@Serializable
data class AcceptInviteRequest(val shareBody: Boolean? = null)

@Serializable
data class MyTrainer(val linkId: UUID, val trainer: UserRef, val shareBody: Boolean, val since: Instant)

@Serializable
data class MyTrainerList(val items: List<MyTrainer>)

@Serializable
data class PatchMyTrainerRequest(val shareBody: Boolean)

@Serializable
data class ActiveProgramRef(val instanceId: UUID, val name: String, val assignedByMe: Boolean)

@Serializable
data class MemberSummary(
    val linkId: UUID,
    val member: MemberRef,
    val label: String? = null,
    val shareBody: Boolean,
    val since: Instant,
    val lastSessionAt: Instant? = null,
    val sessionsLast7d: Int,
    val activePrograms: List<ActiveProgramRef>,
    val unreadFeedback: Int,
)

@Serializable
data class MemberSummaryList(val items: List<MemberSummary>)

/** label 키가 있으면 그 값으로(null·빈 문자열 = 지우기), 없으면 유지. JSON 에서 직접 읽는다 */
@Serializable
data class PatchMemberRequest(val label: String? = null)

// ---------------------------------------------------------------- 피드백

@Serializable
data class FeedbackAuthor(val id: UUID, val displayName: String, val isTrainer: Boolean)

@Serializable
data class Feedback(
    val id: UUID,
    val memberId: UUID,
    val author: FeedbackAuthor,
    val targetType: String,
    val targetId: UUID,
    val sessionId: UUID? = null,
    val parentId: UUID? = null,
    val body: String,
    val createdAt: Instant,
    val updatedAt: Instant,
    /** 요청자 기준 읽음(자기가 쓴 것은 항상 true) */
    val read: Boolean,
)

@Serializable
data class FeedbackList(val items: List<Feedback>)

@Serializable
data class CreateFeedbackRequest(
    val targetType: String? = null,
    val targetId: UUID? = null,
    val parentId: UUID? = null,
    val body: String,
)

@Serializable
data class ReplyRequest(val parentId: UUID, val body: String)

@Serializable
data class EditFeedbackRequest(val body: String)

@Serializable
data class ReadFeedbackRequest(val ids: List<UUID> = emptyList())

@Serializable
data class UnreadCount(val count: Int)

@Serializable
data class CreateMemberProgramResponse(val programId: UUID)
