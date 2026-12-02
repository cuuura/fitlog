package com.fitlog.program.instance

import com.fitlog.engine.ProgramDefinition

internal class WeekdayException(val field: String, message: String) : RuntimeException(message)

private val WEEKDAYS = setOf("MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN")

/**
 * 시작할 때 요일 바꾸기(contracts/v1.1 2절). 정의 사본의 days[].weekday 만 바꾼 새 정의를 돌려준다.
 * 잘못된 키·값은 field = weekdays.<key>, 적용 뒤 같은 요일 중복은 field = weekdays
 */
internal fun applyWeekdays(def: ProgramDefinition, weekdays: Map<String, String>): ProgramDefinition {
    if (weekdays.isEmpty()) return def
    val keys = def.days.map { it.key }.toSet()
    weekdays.forEach { (k, v) ->
        if (k !in keys) throw WeekdayException("weekdays.$k", "unknown day key")
        if (v !in WEEKDAYS) throw WeekdayException("weekdays.$k", "weekday must be one of ${WEEKDAYS.joinToString(", ")}")
    }
    val days = def.days.map { d -> weekdays[d.key]?.let { d.copy(weekday = it) } ?: d }
    // 단계(phases)가 있으면 같은 단계 안에서만 요일이 겹치면 안 된다(단계마다 날 키가 달라 같은 요일을 쓰는 게 정상).
    // 어느 단계에도 안 들어간 날은 따로 한 묶음으로 본다. 단계가 없으면 전체가 한 묶음
    val byKey = days.associateBy { it.key }
    val phases = def.phases.orEmpty()
    val groups: List<Pair<String?, List<String>>> = if (phases.isEmpty()) listOf(null to days.map { it.key })
    else phases.map { it.name to it.days.distinct() } + (null to (byKey.keys - phases.flatMap { it.days }.toSet()).toList())
    groups.forEach { (phase, keys) ->
        val used = keys.mapNotNull { byKey[it]?.weekday }
        if (used.size != used.toSet().size) {
            throw WeekdayException("weekdays", if (phase == null) "two days on the same weekday" else "two days on the same weekday in phase '$phase'")
        }
    }
    return def.copy(days = days)
}
