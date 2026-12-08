package com.fitlog.core

import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.transactions.TransactionManager
import org.jetbrains.exposed.sql.Key
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.selectAll

/**
 * 읽기 전용 요청 하나 안에서만 쓰는 트랜잭션 메모. 같은 요청이 user_settings·종목·장소 같은 행을 여러 번 읽는 것을 한 번으로 줄인다.
 * 운영 DB 왕복이 요청당 수십 ms 라 문장 수가 곧 지연이다.
 *
 * 규칙: [readMemo] 블록 밖에서는 메모가 꺼져 있어 [memoized] 는 항상 바로 읽는다(쓰기 경로는 영향 없음).
 * 블록 안에서 메모된 테이블(user_settings, exercise, gym_*, program 등)에 쓰게 되면 [clearMemo] 를 호출한다.
 */
private val MEMO_KEY = Key<MutableMap<Any, Any?>>()

/** 이 트랜잭션에서 [block] 동안 메모를 켠다. 이미 켜져 있으면 그대로 쓴다. 끝나면 비운다 */
inline fun <T> Transaction.readMemo(block: () -> T): T {
    val outer = memoEnabled()
    if (!outer) enableMemo()
    try {
        return block()
    } finally {
        if (!outer) disableMemo()
    }
}

@PublishedApi internal fun Transaction.memoEnabled(): Boolean = getUserData(MEMO_KEY) != null
@PublishedApi internal fun Transaction.enableMemo() = putUserData(MEMO_KEY, HashMap())
@PublishedApi internal fun Transaction.disableMemo() { removeUserData(MEMO_KEY) }

/** 쓰기가 일어났을 수 있는 지점에서 메모를 비운다(켜져 있을 때만) */
fun Transaction.clearMemo() { getUserData(MEMO_KEY)?.clear() }

/** 메모가 켜져 있으면 [key] 로 한 번만 [load] 한다. 꺼져 있으면 매번 [load] */
@Suppress("UNCHECKED_CAST")
fun <T> Transaction.memoized(key: Any, load: () -> T): T {
    val m = getUserData(MEMO_KEY) ?: return load()
    if (m.containsKey(key)) return m[key] as T
    return load().also { m[key] = it }
}

/** 메모가 켜져 있을 때 이미 채워 둔 값(없으면 null). 미리 읽어 둔(prefetch) 값을 쓰는 곳이 쓴다 */
@Suppress("UNCHECKED_CAST")
fun <T> Transaction.memoPeek(key: Any): T? = getUserData(MEMO_KEY)?.get(key) as T?

/** 메모가 켜져 있으면 [key] 에 값을 넣는다(꺼져 있으면 무시) */
fun Transaction.memoPut(key: Any, value: Any?) { getUserData(MEMO_KEY)?.put(key, value) }

/** 현재 트랜잭션 */
fun currentTx(): Transaction = TransactionManager.current()

/** 사용자 설정 행. 읽기 메모가 켜져 있으면 요청당 한 번만 읽는다 */
fun Transaction.userSettingsRow(uid: java.util.UUID): org.jetbrains.exposed.sql.ResultRow? = memoized(Pair("user_settings", uid)) {
    UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()
}

/** 종목 행에서 계획 계산이 읽는 값(type, 기본 무게 의미) */
class ExerciseBasic(val type: String, val weightMeaning: String?)

/**
 * [ids] 종목의 type·weight_meaning. 삭제 여부는 보지 않는다(원래 쿼리와 같다). 없는 종목은 결과에 없다.
 * 메모가 켜져 있으면 이미 읽은 종목은 다시 읽지 않고 빠진 것만 한 번에 읽는다
 */
fun Transaction.exerciseBasics(ids: Collection<java.util.UUID>): Map<java.util.UUID, ExerciseBasic> {
    if (ids.isEmpty()) return emptyMap()
    fun load(want: Collection<java.util.UUID>): Map<java.util.UUID, ExerciseBasic> =
        Exercises.select(Exercises.id, Exercises.type, Exercises.weightMeaning).where { Exercises.id inList want.toSet().toList() }
            .associate { it[Exercises.id] to ExerciseBasic(it[Exercises.type], it[Exercises.weightMeaning]) }
    if (!memoEnabled()) return load(ids)
    @Suppress("UNCHECKED_CAST")
    val cache = memoized("exercise_basics") { HashMap<java.util.UUID, ExerciseBasic?>() } as HashMap<java.util.UUID, ExerciseBasic?>
    val missing = ids.filter { it !in cache }.toSet()
    if (missing.isNotEmpty()) {
        val got = load(missing)
        for (id in missing) cache[id] = got[id]
    }
    val out = HashMap<java.util.UUID, ExerciseBasic>()
    for (id in ids) cache[id]?.let { out[id] = it }
    return out
}
