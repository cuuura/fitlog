@file:UseSerializers(com.fitlog.core.InstantSerializer::class, com.fitlog.core.UUIDSerializer::class)

package com.fitlog.analysis

import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import java.time.Instant
import java.util.UUID

/* v1.5 분석 개편: `GET /v1/analysis/overview` 응답(contracts/v1.5/analysis-overview.md 1절). 코드와 숫자만, null 은 생략 */

@Serializable
data class Overview(
    val weeks: Int,
    val generatedAt: Instant,
    val today: String,
    val program: OvProgram? = null,
    val decision: OvDecision,
    val strength: OvStrength,
    val exercises: List<OvExercise>,
    val muscles: List<OvMuscle>,
    val musclesBasis: String,
    val body: OvBody,
    val flow: OvFlow,
)

@Serializable
data class OvProgram(
    val instanceId: UUID,
    val name: String,
    val startDate: String,
    val weekNo: Int,
    val totalWeeks: Int? = null,
    val repeats: Boolean,
    val completed: Int,
    val daysPerWeek: Int,
    val endsSoon: Boolean,
)

// ---------------------------------------------------------------- 판단

@Serializable
data class OvDecision(
    val headline: String,
    val sessionsToJudge: Int? = null,
    val changes: Int,
    val stats: OvStats,
    val items: List<OvDecisionItem>,
)

@Serializable
data class OvStats(val setSuccessRate: Double? = null, val attendanceRate: Double? = null, val improving: Int, val tracked: Int)

@Serializable
data class OvDecisionItem(
    val key: String,
    val action: String,
    val reason: String,
    val muscles: List<String>? = null,
    val sets: Int? = null,
    val value: Double? = null,
    val target: Double? = null,
    val week: Int? = null,
    val count: Int? = null,
    val days: Int? = null,
    val exerciseId: UUID? = null,
    val nameKo: String? = null,
    val weeks: Int? = null,
)

// ---------------------------------------------------------------- 근력

@Serializable
data class OvStrength(
    val totalKg: Double? = null,
    val lowKg: Double? = null,
    val highKg: Double? = null,
    val estimated: Boolean,
    val deltaKg: Double? = null,
    val forecastTotalKg: Double? = null,
    val forecastDate: String? = null,
    val lifts: List<OvLift>,
)

@Serializable
data class OvLift(
    val key: String,
    val exerciseId: UUID,
    val nameKo: String,
    val currentKg: Double? = null,
    val source: String,
    val estimated: Boolean,
    val lowKg: Double? = null,
    val highKg: Double? = null,
    val basis: OvBasis? = null,
    val status: String,
    val series: List<OvPoint>,
    val forecast: OvForecast? = null,
)

@Serializable
data class OvBasis(
    val exerciseId: UUID? = null,
    val nameKo: String? = null,
    val weightKg: Double,
    val reps: Int,
    val date: String,
    val ratio: Double? = null,
)

@Serializable
data class OvPoint(val weekStart: String, val kg: Double)

@Serializable
data class OvForecast(val kind: String, val date: String, val kg: Double, val lowKg: Double, val highKg: Double)

// ---------------------------------------------------------------- 종목별 진척

@Serializable
data class OvExercise(
    val exerciseId: UUID,
    val nameKo: String,
    val meaning: String,
    val sessions: Int,
    val status: String,
    val baseline: OvSetPoint? = null,
    val baselineKind: String? = null,
    val last: OvSetPoint,
    val deltaKg: Double? = null,
    val deltaReps: Int? = null,
    val deltaSec: Int? = null,
    val stalledWeeks: Int? = null,
)

@Serializable
data class OvSetPoint(val date: String, val weightKg: Double? = null, val reps: Int? = null, val durationSec: Int? = null)

// ---------------------------------------------------------------- 부위·몸·흐름

@Serializable
data class OvMuscle(
    val muscle: String, val done: Double, val planned: Double, val target: Double, val typical: Double? = null,
    /** BACK 행에만: 등·광배를 한 부위로 센 값 */
    val groupDone: Double? = null, val groupPlanned: Double? = null,
)

@Serializable
data class OvBody(
    val status: String,
    val weightKg: Double? = null,
    val deltaKg: Double? = null,
    val from: String? = null,
    val to: String? = null,
    val pctPerWeek: Double? = null,
    val fatPct: Double? = null,
    val composition: OvComposition? = null,
    val series: List<OvPoint>,
)

@Serializable
data class OvComposition(val from: OvCompositionPoint, val to: OvCompositionPoint)

@Serializable
data class OvCompositionPoint(val date: String, val weightKg: Double, val leanKg: Double, val fatKg: Double)

@Serializable
data class OvFlow(
    val weeks: List<OvFlowWeek>,
    val currentDone: Int,
    val currentPlanned: Int,
    val weeksSinceLight: Int,
    val nextLightWeekNo: Int? = null,
)

@Serializable
data class OvFlowWeek(
    val weekStart: String,
    val weekNo: Int? = null,
    val done: Int,
    val planned: Int,
    val current: Boolean,
    val light: Boolean,
)
