package com.fitlog.analysis

import com.fitlog.core.InstantSerializer
import com.fitlog.core.UUIDSerializer
import com.fitlog.records.Big3
import com.fitlog.stats.mondayOf
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.Transaction
import java.time.Instant
import java.time.LocalDate
import java.util.UUID

/* v1.5 분석 1절: 대시보드. 상세와 같은 계산 함수를 불러 칸마다 요약만 만든다 */

const val DASHBOARD_DEFAULT_WEEKS = 12
const val DASHBOARD_MIN_WEEKS = 4
const val DASHBOARD_MAX_WEEKS = 26
internal const val STRENGTH_FLAT_PCT = 0.5
internal const val FATIGUE_HIGH = 65
internal const val FATIGUE_MODERATE = 45
internal const val FATIGUE_WARN_REASON = 70
internal const val INTENSITY_MIN_SETS = 10
internal const val INTENSITY_TREND_DELTA = 0.04
internal const val HEAVY_HIGH_SHARE = 0.15
internal const val BODY_DELTA_KG = 0.5
internal const val REVIEW_TILE_ITEMS = 4

@Serializable
data class TileItem(
    val key: String,
    val nameKo: String? = null,
    @Serializable(with = UUIDSerializer::class) val exerciseId: UUID? = null,
    val value: Double? = null,
    val secondary: Double? = null,
    val status: String? = null,
    val date: String? = null,
)

@Serializable
data class Tile(
    val key: String,
    val group: String,
    val value: Double? = null,
    val unit: String? = null,
    val delta: Double? = null,
    val series: List<Double?>? = null,
    val warn: Boolean = false,
    val status: String? = null,
    val reason: String? = null,
    val count: Int? = null,
    val date: String? = null,
    val items: List<TileItem> = emptyList(),
)

@Serializable
data class Dashboard(
    val weeks: Int,
    @Serializable(with = InstantSerializer::class) val generatedAt: Instant,
    val tiles: List<Tile>,
)

private fun List<Double?>.firstLast(): Pair<Double, Double>? {
    val nn = filterNotNull()
    return if (nn.size < 2) null else nn.first() to nn.last()
}

private fun strengthTile(ctx: AnalysisCtx, weeks: Int): Tile {
    val total = big3Series(ctx.sets, ctx.today, weeks, ctx.formula)
    val lifts = carriedLiftSeries(ctx.sets, ctx.today, weeks, ctx.formula)
    val fl = total.firstLast()
    val delta = fl?.let { r2(it.second - it.first) }
    val pct = fl?.let { (it.second - it.first) / it.first * 100.0 }
    val status = when {
        pct == null -> "NO_DATA"
        pct >= STRENGTH_FLAT_PCT -> "RISING"
        pct <= -STRENGTH_FLAT_PCT -> "FALLING"
        else -> "FLAT"
    }
    val items = Big3.lifts.mapIndexedNotNull { i, (key, id) ->
        val cur = lifts[i].filterNotNull().lastOrNull() ?: return@mapIndexedNotNull null
        val first = lifts[i].filterNotNull().first()
        TileItem(key, ctx.nameOf(id), id, r2(cur), r2(cur - first))
    }
    return Tile(
        "STRENGTH_TREND", "STRENGTH", total.filterNotNull().lastOrNull()?.let(::r2), "KG", delta, total.map { it?.let(::r2) },
        warn = status == "FALLING", status = status,
        reason = when (status) { "RISING" -> "STRENGTH_UP"; "FALLING" -> "STRENGTH_DOWN"; "FLAT" -> "STRENGTH_FLAT"; else -> "NO_DATA" },
        items = items,
    )
}

private fun plateauTile(plateau: PlateauResult): Tile {
    val stuck = plateau.exercises.filter { it.status != "RISING" }
    if (plateau.exercises.isEmpty()) return Tile("PLATEAU", "STRENGTH", status = "NO_DATA", reason = "NO_DATA")
    if (stuck.isEmpty()) return Tile("PLATEAU", "STRENGTH", status = "OK", reason = "PLATEAU_NONE", count = 0)
    val worst = stuck.maxWithOrNull(compareBy<PlateauExercise> { it.stalledWeeks }.thenBy { if (it.status == "FALLING") 1 else 0 })!!
    return Tile(
        "PLATEAU", "STRENGTH", worst.stalledWeeks.toDouble(), "WEEKS", series = worst.series.map { it.e1rmKg },
        warn = true, status = if (stuck.any { it.status == "FALLING" }) "FALLING" else "STALLED", reason = "PLATEAU_FOUND", count = stuck.size,
        items = stuck.take(3).map { TileItem(it.exerciseId.toString(), it.nameKo, it.exerciseId, it.slopePctPerWeek, it.stalledWeeks.toDouble(), it.status) },
    )
}

private fun goalTile(forecasts: List<GoalForecast>): Tile {
    if (forecasts.isEmpty()) return Tile("GOAL_FORECAST", "STRENGTH", status = "NO_GOALS", reason = "NO_GOALS")
    val onTrack = forecasts.filter { it.status == "ON_TRACK" }
    val nearest = onTrack.minByOrNull { it.predictedDate!! }
    val (status, reason) = when {
        onTrack.isNotEmpty() -> "ON_TRACK" to "GOALS_ON_TRACK"
        forecasts.all { it.status == "REACHED" } -> "REACHED" to "ALL_REACHED"
        else -> "NO_TREND" to "GOAL_NO_TREND"
    }
    return Tile(
        "GOAL_FORECAST", "STRENGTH", status = status, reason = reason, date = nearest?.predictedDate, count = forecasts.size,
        items = forecasts.map {
            TileItem(it.key, it.nameKo, it.exerciseId, it.currentKg?.let { c -> r3(c / it.targetKg) }, null, it.status, it.predictedDate)
        },
    )
}

private fun fatigueTile(f: MuscleFatigueResult): Tile {
    val top = f.muscles.firstOrNull() ?: return Tile("MUSCLE_FATIGUE", "RECOVERY", status = "NO_DATA", reason = "NO_DATA", count = f.upcomingConflicts.size, warn = f.upcomingConflicts.isNotEmpty())
    val status = if (top.score >= FATIGUE_HIGH) "HIGH" else if (top.score >= FATIGUE_MODERATE) "MODERATE" else "LOW"
    val reason = when {
        f.upcomingConflicts.isNotEmpty() -> "UPCOMING_CONFLICT"
        top.score >= FATIGUE_WARN_REASON -> "HIGH_FATIGUE"
        else -> "OK"
    }
    return Tile(
        "MUSCLE_FATIGUE", "RECOVERY", top.score.toDouble(), "SCORE", series = top.series.map { it.score.toDouble() },
        warn = f.upcomingConflicts.isNotEmpty(), status = status, reason = reason, count = f.upcomingConflicts.size,
        items = f.muscles.take(4).map { TileItem(it.muscle, value = it.score.toDouble()) },
    )
}

private fun intensityTile(weeks: List<IntensityWeek>): Tile {
    val shares = weeks.map { it.heavyShare }
    val latest = weeks.lastOrNull { it.total >= INTENSITY_MIN_SETS }
    if (latest == null) return Tile("INTENSITY", "RECOVERY", unit = "PERCENT_FRACTION", series = shares, status = "NO_DATA", reason = "NO_DATA")
    val firstAvg = shares.take(4).filterNotNull().takeIf { it.size >= 2 }?.average()
    val lastAvg = shares.takeLast(4).filterNotNull().takeIf { it.size >= 2 }?.average()
    val diff = if (firstAvg != null && lastAvg != null && weeks.size >= 8) lastAvg - firstAvg else 0.0
    val status = if (diff >= INTENSITY_TREND_DELTA) "RISING" else if (diff <= -INTENSITY_TREND_DELTA) "FALLING" else "STABLE"
    val share = latest.heavyShare ?: 0.0
    val reason = when {
        share >= HEAVY_HIGH_SHARE -> "HEAVY_HIGH"
        status == "RISING" -> "HEAVY_RISING"
        status == "FALLING" -> "HEAVY_FALLING"
        else -> "STABLE"
    }
    return Tile("INTENSITY", "RECOVERY", share, "PERCENT_FRACTION", series = shares, warn = reason == "HEAVY_HIGH", status = status, reason = reason)
}

private fun balanceTile(b: BalanceResult): Tile {
    val known = b.ratios.filter { it.status != "NO_DATA" }
    val out = known.count { it.status != "IN" }
    val (status, reason) = if (known.isEmpty()) "NO_DATA" to "NO_DATA" else if (out > 0) "OUT_OF_RANGE" to "OUT_OF_RANGE" else "BALANCED" to "BALANCED"
    return Tile(
        "BALANCE", "BALANCE", b.ratios.firstOrNull { it.key == "PUSH_PULL" }?.value, "RATIO", warn = out > 0, status = status, reason = reason,
        count = out, items = b.ratios.map { TileItem(it.key, value = it.value, status = it.status) },
    )
}

private fun bodyTile(ctx: AnalysisCtx, weeks: Int, weights: List<Pair<LocalDate, Double>>, fat: Double?, extras: List<Pair<String, Double>> = emptyList()): Tile {
    val ws = weekStarts(ctx.today, weeks)
    val byWeek = weights.groupBy { mondayOf(it.first) }
    val series = ws.map { w -> byWeek[w]?.map { it.second }?.average()?.let(::r2) }
    val nn = series.filterNotNull()
    val items = (if (fat != null) listOf(TileItem("BODY_FAT_PCT", value = fat)) else emptyList()) +
        extras.map { (k, v) -> TileItem(k, value = v) }
    if (nn.isEmpty()) return Tile("BODY", "BALANCE", series = series, status = "NO_DATA", reason = "NO_DATA", items = items)
    val delta = if (nn.size >= 2) r2(nn.last() - nn.first()) else 0.0
    val (status, reason) = if (delta <= -BODY_DELTA_KG) "DOWN" to "WEIGHT_DOWN" else if (delta >= BODY_DELTA_KG) "UP" to "WEIGHT_UP" else "FLAT" to "WEIGHT_FLAT"
    return Tile("BODY", "BALANCE", nn.last(), "KG", delta, series, status = status, reason = reason, items = items)
}

/** 가장 약한 칸은 성공률이 1 미만이고 전체보다 이만큼 이상 낮을 때만 알린다 */
internal const val WEAKEST_CELL_GAP = 0.05
/** 출석 경고 표본 */
internal const val ATTENDANCE_MIN_PLANNED = 6
internal const val ATTENDANCE_MIN_DAYS = 14L

private fun successTile(p: SuccessPatterns, nameOf: (UUID) -> String): Tile {
    if (p.overall.sets == 0) return Tile("SUCCESS_PATTERNS", "HABIT", unit = "PERCENT_FRACTION", status = "NO_DATA", reason = "NO_DATA")
    val items = ArrayList<TileItem>()
    p.restDays.forEach { items += TileItem("REST_${it.bucket}", value = it.rate) }
    val weakest = p.weekdayExercise.minWithOrNull(compareBy<WeekdayCell> { it.rate }.thenByDescending { it.sets })
        ?.takeIf { it.rate < 1.0 && (p.overall.rate ?: 0.0) - it.rate >= WEAKEST_CELL_GAP - 1e-9 }
    weakest?.let { items += TileItem("WEAKEST_CELL", nameOf(it.exerciseId), it.exerciseId, it.rate, it.weekday.toDouble()) }
    return Tile(
        "SUCCESS_PATTERNS", "HABIT", p.overall.rate, "PERCENT_FRACTION", status = "OK",
        reason = if (weakest != null) "WEAKEST_CELL" else "OK", items = items,
    )
}

private fun programTile(r: ProgramReview, total: Int, today: LocalDate): Tile {
    if (r.programs.isEmpty()) return Tile("PROGRAM_REVIEW", "HABIT", unit = "KG_PER_WEEK", count = 0, status = "NONE", reason = "NONE")
    val main = r.programs.firstOrNull { it.status == "ACTIVE" } ?: r.programs.first()
    val enough = main.attendance.planned >= ATTENDANCE_MIN_PLANNED &&
        java.time.temporal.ChronoUnit.DAYS.between(LocalDate.parse(main.startDate), today) >= ATTENDANCE_MIN_DAYS
    val low = enough && (main.attendance.rate ?: 1.0) < REVIEW_LOW_ATTENDANCE
    return Tile(
        "PROGRAM_REVIEW", "HABIT", main.big3.gainPerWeekKg, "KG_PER_WEEK", status = if (main.status == "ACTIVE") "ACTIVE" else "ENDED",
        reason = if (low) "LOW_ATTENDANCE" else "OK", count = total,
        items = r.programs.take(REVIEW_TILE_ITEMS).map { TileItem(it.instanceId.toString(), it.name, null, it.big3.gainPerWeekKg, it.attendance.rate) },
    )
}

/** [includeBody] 가 false(트레이너에게 신체 수치 비공유)면 BODY 칸은 NO_DATA, 목표 칸에서 체중 목표를 뺀다 */
internal fun Transaction.analysisDashboard(ctx: AnalysisCtx, weeks: Int, includeBody: Boolean = true): Dashboard {
    val plateau = plateauAnalysis(ctx.sets, ctx::nameOf, ctx.today, PLATEAU_DEFAULT_WEEKS, ctx.formula)
    val forecasts = goalForecasts(ctx, includeBody)
    val fatigue = analysisMuscleFatigue(ctx)
    val intensity = intensityWeeks(ctx.sets, ctx.today, weeks, ctx.formula)
    val balance = analysisBalance(ctx, BALANCE_DEFAULT_WEEKS)
    val success = successPatterns(ctx.sets, ctx::nameOf, ctx.today, SUCCESS_DEFAULT_WEEKS)
    val review = analysisProgramReview(ctx, REVIEW_TILE_ITEMS)
    val tiles = listOf(
        strengthTile(ctx, weeks), plateauTile(plateau), goalTile(forecasts),
        fatigueTile(fatigue), intensityTile(intensity),
        balanceTile(balance),
        if (includeBody) bodyTile(ctx, weeks, loadWeights(ctx, weeks * 7L + 7), latestBodyFatPct(ctx.uid), latestBodyExtras(ctx.uid))
        else Tile("BODY", "BALANCE", status = "NO_DATA", reason = "NO_DATA"),
        successTile(success, ctx::nameOf), programTile(review, countProgramInstances(ctx.uid), ctx.today),
    )
    return Dashboard(weeks, ctx.now, tiles)
}
