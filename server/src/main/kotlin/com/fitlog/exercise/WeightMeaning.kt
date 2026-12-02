package com.fitlog.exercise

import com.fitlog.account.parseExerciseWeightMeanings
import com.fitlog.core.Exercises
import com.fitlog.core.UserSettingsTable
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

/*
 * 종목 무게 의미(contracts/v1.2/precision-stage3.md 1절). 유효 값 = 사용자 덮어쓰기("NORMAL" 은 보통으로 덮어씀) > 종목 기본값 > 없음(보통).
 * 이 파일이 의미 조회의 단일 창구다: 다른 곳에서 exercise.weight_meaning 이나 설정 맵을 직접 읽지 않는다.
 */

const val WM_PER_HAND = "PER_HAND"
const val WM_ASSISTED = "ASSISTED"
const val WM_NORMAL = "NORMAL"

/** 종목 컬럼에 저장할 수 있는 값 */
val WEIGHT_MEANINGS = setOf(WM_PER_HAND, WM_ASSISTED)

/** 덮어쓰기 값과 종목 기본값에서 유효 값(PER_HAND|ASSISTED, 없으면 null)을 정한다. 모르는 덮어쓰기 값은 무시 */
fun effectiveMeaning(columnDefault: String?, override: String?): String? = when (override) {
    WM_NORMAL -> null
    WM_PER_HAND, WM_ASSISTED -> override
    else -> columnDefault?.takeIf { it in WEIGHT_MEANINGS }
}

/** 내 덮어쓰기 맵(exerciseId 문자열 → PER_HAND|ASSISTED|NORMAL) */
internal fun Transaction.weightMeaningOverrides(uid: UUID): Map<String, String> =
    UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()
        ?.get(UserSettingsTable.exerciseWeightMeanings)?.let { parseExerciseWeightMeanings(it) }.orEmpty()

/** [ids] 종목의 유효 무게 의미(보통이면 키가 없다). 종목 기본값은 한 번에 읽는다 */
internal fun Transaction.effectiveWeightMeanings(uid: UUID, ids: Collection<UUID>): Map<UUID, String> {
    if (ids.isEmpty()) return emptyMap()
    val overrides = weightMeaningOverrides(uid)
    val defaults = Exercises.select(Exercises.id, Exercises.weightMeaning).where { Exercises.id inList ids.toSet() }
        .associate { it[Exercises.id] to it[Exercises.weightMeaning] }
    val out = HashMap<UUID, String>()
    for (id in ids) effectiveMeaning(defaults[id], overrides[id.toString()])?.let { out[id] = it }
    return out
}

internal fun Transaction.effectiveWeightMeaning(uid: UUID, exerciseId: UUID): String? =
    effectiveWeightMeanings(uid, listOf(exerciseId))[exerciseId]

/** 보조(ASSISTED) 종목인가: 1RM·실행 가능성 계산에서 제외되고 PR 은 낮을수록 좋다 */
internal fun Transaction.isAssisted(uid: UUID, exerciseId: UUID): Boolean =
    effectiveWeightMeaning(uid, exerciseId) == WM_ASSISTED

/** 문자열 종목 id 중 ASSISTED 인 것(엔진 설정용). UUID 가 아닌 값은 무시 */
internal fun Transaction.assistedExerciseIds(uid: UUID, ids: Collection<String>): Set<String> {
    val byUuid = ids.mapNotNull { s -> runCatching { UUID.fromString(s) }.getOrNull()?.let { it to s } }.toMap()
    if (byUuid.isEmpty()) return emptySet()
    return effectiveWeightMeanings(uid, byUuid.keys).filterValues { it == WM_ASSISTED }.keys.mapNotNull { byUuid[it] }.toSet()
}

/** 두 무게 중 더 좋은 쪽. 보조(ASSISTED)처럼 lowerIsBetter 면 낮은 쪽. 기록 통계(PR 계산)가 쓰는 작은 도구 */
fun betterWeight(a: Double, b: Double, lowerIsBetter: Boolean): Double = if (lowerIsBetter) minOf(a, b) else maxOf(a, b)

/** 트랜잭션 안에서 부르는 일반 함수용(Transaction 수신자가 없는 stats 계산): 현재 트랜잭션에서 보조 종목 여부 */
fun isAssistedNow(uid: UUID, exerciseId: UUID): Boolean =
    org.jetbrains.exposed.sql.transactions.TransactionManager.current().isAssisted(uid, exerciseId)

/** [ids] 중 보조(ASSISTED) 종목 id. 현재 트랜잭션에서 */
fun assistedAmongNow(uid: UUID, ids: Collection<UUID>): Set<UUID> =
    org.jetbrains.exposed.sql.transactions.TransactionManager.current()
        .effectiveWeightMeanings(uid, ids.toSet()).filterValues { it == WM_ASSISTED }.keys

/** 종목 목록에 내 유효 무게 의미를 채운다(응답용). 행의 기본값은 이미 [Exercise.weightMeaning] 에 들어 있다 */
internal fun Transaction.withEffectiveMeanings(uid: UUID, list: List<Exercise>): List<Exercise> {
    val overrides = weightMeaningOverrides(uid)
    return list.map { it.copy(weightMeaning = effectiveMeaning(it.weightMeaning, overrides[it.id.toString()])) }
}
