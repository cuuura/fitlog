package com.fitlog.exercise

import com.fitlog.core.ExerciseAliases
import com.fitlog.core.Exercises
import com.fitlog.program.schema.ProgramValidator
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

/** 합친 종목의 옛 id 를 대상 id 로 바꾼다(체인을 끝까지). 합쳐지지 않았으면 그대로 */
fun Transaction.resolveMergedId(id: UUID): UUID {
    var cur = id
    repeat(10) {
        val next = Exercises.selectAll().where { Exercises.id eq cur }.singleOrNull()?.get(Exercises.mergedIntoId) ?: return cur
        cur = next
    }
    return cur
}

/** 이름 정규화(공백 제거·소문자) 별칭 → 살아 있는 대상 종목 id들. 합치기 체인은 끝까지 따라간다 */
fun Transaction.aliasIndex(uid: UUID): Map<String, List<UUID>> {
    val rows = ExerciseAliases.selectAll().where { ExerciseAliases.userId eq uid }.toList()
    if (rows.isEmpty()) return emptyMap()
    val out = LinkedHashMap<String, LinkedHashSet<UUID>>()
    for (r in rows) {
        val target = resolveMergedId(r[ExerciseAliases.exerciseId])
        val alive = Exercises.selectAll().where { (Exercises.id eq target) and Exercises.deletedAt.isNull() }.any()
        if (alive) out.getOrPut(ProgramValidator.normalizeName(r[ExerciseAliases.name])) { LinkedHashSet() }.add(target)
    }
    return out.mapValues { it.value.toList() }
}

/** 별칭 이름으로 종목 id 를 하나 찾는다. 없거나 여럿이면 null */
fun Transaction.aliasLookup(uid: UUID, name: String): UUID? =
    aliasIndex(uid)[ProgramValidator.normalizeName(name)]?.singleOrNull()

/** Transaction 확장을 호출하기 어려운 곳(수신 객체가 다른 람다 안)에서 쓰는 형태 */
fun resolveMergedIdIn(tx: Transaction, id: UUID): UUID = tx.resolveMergedId(id)
