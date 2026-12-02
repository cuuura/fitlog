package com.fitlog.program.history

import com.fitlog.core.UUIDSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import java.util.UUID

/*
 * contracts/v1.2/program-history.md 공용 모양. 프로그램 쪽 함수는 ProgramHistory.kt, 인스턴스 쪽은 InstanceHistory.kt 에 둔다.
 * 함수 이름(두 작업 갈래가 서로 부른다):
 *   ProgramHistory.kt : Transaction.listProgramRevisions(uid, programId, limit): List<ProgramRevisionView>
 *                       Transaction.getProgramRevision(uid, programId, revision): ProgramRevisionView   (definition 포함)
 *                       Transaction.restoreProgramRevision(engine, uid, programId, revision, apply: ApplyTarget?, expectedRevision: Int?, actor): ProgramUpdateResult
 *   InstanceHistory.kt: Transaction.recordInstanceChange(instanceId, userId, kind, actor, before: JsonElement?, after: JsonElement?): UUID
 *                       Transaction.listInstanceChanges(uid, instanceId, limit): List<InstanceChangeView>
 *                       Transaction.revertInstanceChange(engine, uid, instanceId, changeId, actor): RevertResult
 */

@Serializable
data class ProgramRevisionView(
    val revision: Int,
    val name: String,
    val actor: String,
    val actorLabel: String? = null,
    val reason: String? = null,
    val restoredFrom: Int? = null,
    val createdAt: String,
    /** 단건 조회에만 */
    val definition: JsonElement? = null,
)

@Serializable
data class DefinitionChange(val path: String, val before: JsonElement?, val after: JsonElement?)

/** 1-3 applyToInstances: true = ACTIVE·PAUSED 전부, Ids = 그중 지정 */
sealed interface ApplyTarget {
    data object All : ApplyTarget
    data class Ids(val ids: List<UUID>) : ApplyTarget
}

/** 프로그램 수정·되돌리기 결과(1-2·1-3). program 은 Program DTO JSON */
data class ProgramUpdateResult(
    val program: kotlinx.serialization.json.JsonObject,
    val revision: Int,
    val changed: Boolean,
    val changes: List<DefinitionChange>,
    val changesTruncated: Boolean,
    val appliedInstanceIds: List<UUID>,
    val activeInstanceIds: List<UUID>,
)

@Serializable
data class InstanceChangeView(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    val kind: String,
    val actor: String,
    val actorLabel: String? = null,
    val reason: String? = null,
    val before: JsonElement? = null,
    val after: JsonElement? = null,
    @Serializable(with = UUIDSerializer::class) val revertedBy: UUID? = null,
    val createdAt: String,
)

/** 인스턴스 되돌리기 결과: 새 REVERT 변경 id, 사람이 읽는 메시지. 인스턴스 본문은 호출자가 다시 읽는다 */
data class RevertResult(val revertChangeId: UUID, val message: String)
