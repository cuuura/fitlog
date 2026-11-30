package com.fitlog.program.catalog

import com.fitlog.core.Exercises
import com.fitlog.engine.ProgramDefinition
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

/**
 * ProgramSummary.equipment(contracts/v1.2/templates-filters.md 2절): 정의가 쓰는 종목(lift 의 exercise·ladder)의 기구 합집합, 알파벳순.
 * 슬롯 lift 는 종목을 고르기 전이라 넣지 않는다.
 */
object ProgramEquipment {
    fun exerciseIds(def: ProgramDefinition): Set<String> = buildSet {
        for (lift in def.lifts.values) {
            lift.exercise.id?.let(::add)
            lift.ladder?.let(::addAll)
        }
    }

    fun of(def: ProgramDefinition, byExercise: Map<String, List<String>>): List<String> =
        exerciseIds(def).flatMap { byExercise[it].orEmpty() }.toSortedSet().toList()

    /** 종목 id(문자열) → 필요한 기구. 모르는 id 는 빠진다 */
    fun lookup(tx: Transaction, defs: Collection<ProgramDefinition>): Map<String, List<String>> {
        val ids = defs.flatMapTo(HashSet()) { exerciseIds(it) }.mapNotNull { runCatching { UUID.fromString(it) }.getOrNull() }
        if (ids.isEmpty()) return emptyMap()
        return with(tx) {
            Exercises.selectAll().where { Exercises.id inList ids }.associate { it[Exercises.id].toString() to it[Exercises.equipment] }
        }
    }
}
