package com.fitlog.program.instance

import com.fitlog.engine.ProgramDefinition
import java.time.LocalDate

/** SHIFT 계획 한 회차의 입력. [knownDate] 는 이미 정해진 날짜(옮긴 날짜·미래 시작일)이고 없으면 null */
data class ShiftRowInput(val dayIndex: Int, val phaseKey: String?, val knownDate: LocalDate? = null)

/**
 * SHIFT 회차의 예상 날짜(contracts/v1.2/instance-weekdays.md 8절). 앱 plan_dates.dart `datedPlan` 과 같은 규칙의 서버 단일 구현.
 * [rows] 는 계획 순서. 알려진 날짜는 그대로 쓰고, 요일이 있는 날은 직전 회차 다음 날(첫 회차는 [from])부터 그 요일,
 * 요일이 없으면 주당 회차 수로 고르게 띄운다(주 4회면 0·1·3·5일째). [lastDone](마지막 운동한 날)이 있으면 그날을 0일째로 이어서 센다.
 * 어느 날짜도 [from] 보다 앞서지 않는다.
 */
fun estimateShiftDates(def: ProgramDefinition, rows: List<ShiftRowInput>, from: LocalDate, lastDone: LocalDate? = null): List<LocalDate> {
    val out = ArrayList<LocalDate>(rows.size)
    // 마지막으로 한 운동이 있으면 그날을 간격 계산의 첫 회차 자리로 본다(운동 다음 날부터 간격을 새로 세면 월·화·수처럼 연달아 잡힘)
    var prev: LocalDate? = lastDone
    var k = if (lastDone != null) 1 else 0 // 간격 계산에서 이미 지난 회차 수(알려진 날짜 뒤에는 1부터 다시)
    for (r in rows) {
        val known = r.knownDate
        val date: LocalDate
        if (known != null) {
            date = known
            k = 1 // 알려진 날짜(미래 시작일·옮긴 날짜)는 간격 계산의 첫 회차 자리다
        } else {
            val wd = weekdayOf(def.days.getOrNull(r.dayIndex)?.weekday)
            if (wd != null) {
                var d = prev?.plusDays(1) ?: from
                if (d.isBefore(from)) d = from
                date = nextOnOrAfter(d, wd)
            } else {
                val perWeek = perWeekOf(def, r.phaseKey)
                val step = if (k == 0) 1 else maxOf(1, (k * 7 / perWeek) - ((k - 1) * 7 / perWeek))
                val base = prev?.plusDays(step.toLong()) ?: from
                date = if (base.isBefore(from)) from else base
                k++
            }
        }
        out.add(date)
        prev = date
    }
    return out
}

private fun perWeekOf(def: ProgramDefinition, phaseKey: String?): Int {
    val phases = def.phases
    val n = if (!phases.isNullOrEmpty()) {
        (phases.firstOrNull { it.key == phaseKey } ?: phases.first()).days.size
    } else def.days.size
    return n.coerceIn(1, 7)
}
