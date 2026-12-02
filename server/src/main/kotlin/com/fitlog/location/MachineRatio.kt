package com.fitlog.location

import com.fitlog.core.AppJson
import com.fitlog.core.Exercises
import com.fitlog.core.GymMachines
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.engine.BaseMachineRef
import com.fitlog.exercise.assistedExerciseIds
import com.fitlog.engine.E1rmFormula
import com.fitlog.engine.MachineRatio
import com.fitlog.engine.ProgramEngine
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import org.jetbrains.exposed.sql.JoinType
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greater
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.neq
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Duration
import java.time.Instant
import java.util.UUID

/**
 * 종목–기구 연동 4단계(contracts/v1.2/gym-machine-stage4-ratio.md 1절): 기준 기구 대비 기구별 환산 비율.
 * 프로그램 상태는 종목 하나로 두고, 기구마다 '기준 기구의 몇 배'를 곱해 처방한다. BARBELL 종목은 비율을 쓰지 않는다(null).
 */

const val RATIO_MIN = 0.30
const val RATIO_MAX = 3.00
private const val BASE_WINDOW_DAYS = 180L
private const val RATIO_WINDOW_DAYS = 90L
private const val RATIO_MIN_SESSIONS = 2

/** 기구 응답의 계산 비율(그 기구에 연결된 종목마다) */
@Serializable
data class ExerciseRatio(val exerciseId: String, val value: Double, val source: String, val basisSessions: Int? = null)

fun parseBaseMachine(text: String): Map<String, String> =
    runCatching { AppJson.decodeFromString(MapSerializer(String.serializer(), String.serializer()), text) }.getOrDefault(emptyMap())

fun encodeBaseMachine(m: Map<String, String>): String = AppJson.encodeToString(MapSerializer(String.serializer(), String.serializer()), m)

fun round2(v: Double): Double = BigDecimal.valueOf(v).setScale(2, RoundingMode.HALF_UP).toDouble()

class RatioStat {
    val sessions180 = HashSet<UUID>()
    var firstAt: Instant? = null
    val sessions90 = HashSet<UUID>()
    var best90: Double = 0.0
}

/** 한 사용자·종목 묶음의 비율 계산에 필요한 값을 한 번 읽어 둔 것 */
class RatioBook internal constructor(
    private val barbells: Set<String>,
    private val overrides: Map<UUID, Double>,
    private val base: Map<String, UUID>,
    private val stats: Map<String, Map<UUID, RatioStat>>,
    private val machineNames: Map<UUID, String>,
) {
    fun baseMachineRef(exerciseId: String): BaseMachineRef? =
        base[exerciseId]?.let { BaseMachineRef(it.toString(), machineNames[it] ?: "기구") }

    fun baseMachineId(exerciseId: String): UUID? = base[exerciseId]

    /** 종목 [exerciseId] 를 기구 [machineId] 로 할 때의 비율. BARBELL 종목이면 null */
    fun ratio(exerciseId: String, machineId: UUID): MachineRatio? {
        if (exerciseId in barbells) return null
        val b = base[exerciseId]
        val ref = baseMachineRef(exerciseId)
        overrides[machineId]?.let { return MachineRatio(round2(it), "MANUAL", baseMachine = ref) }
        if (b == null) return MachineRatio(1.0, "NONE")
        if (b == machineId) return MachineRatio(1.0, "BASE", baseMachine = ref)
        val sm = stats[exerciseId]?.get(machineId)
        val sb = stats[exerciseId]?.get(b)
        if (sm != null && sb != null && sm.sessions90.size >= RATIO_MIN_SESSIONS && sb.sessions90.size >= RATIO_MIN_SESSIONS && sm.best90 > 0 && sb.best90 > 0) {
            val v = round2((sm.best90 / sb.best90).coerceIn(RATIO_MIN, RATIO_MAX))
            return MachineRatio(v, "AUTO", sm.sessions90.size, ref)
        }
        return MachineRatio(1.0, "UNKNOWN", baseMachine = ref)
    }

    companion object {
        val EMPTY = RatioBook(emptySet(), emptyMap(), emptyMap(), emptyMap(), emptyMap())
    }
}

/**
 * [exerciseIds] 의 비율 자료를 읽는다. 사용자 지정 비율(ratio_override)은 [machineIds] 와 기록에 나온 기구 모두 읽는다(삭제된 기구 포함).
 * [excludeSessionId] 를 주면 그 세션 기록은 자료에서 뺀다(그 세션 저장 시점의 비율을 구할 때)
 */
fun Transaction.ratioBook(
    uid: UUID, exerciseIds: Collection<String>, machineIds: Collection<UUID> = emptyList(),
    now: Instant = Times.now(), excludeSessionId: UUID? = null,
): RatioBook {
    val ids = exerciseIds.mapNotNull { runCatching { UUID.fromString(it) }.getOrNull() }.distinct()
    if (ids.isEmpty()) return RatioBook.EMPTY
    // 바벨 종목과 보조(ASSISTED, 가벼울수록 어려움) 종목은 비율을 쓰지 않는다
    val barbells = Exercises.selectAll().where { (Exercises.id inList ids) and (Exercises.type eq "BARBELL") }
        .map { it[Exercises.id].toString() }.toSet() + assistedExerciseIds(uid, ids.map { it.toString() })
    val live = ids.map { it.toString() }.filter { it !in barbells }
    if (live.isEmpty()) return RatioBook(barbells, emptyMap(), emptyMap(), emptyMap(), emptyMap())
    val liveIds = live.map { UUID.fromString(it) }
    val settings = UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()
    val formula = settings?.get(UserSettingsTable.e1rmFormula)?.let { runCatching { E1rmFormula.valueOf(it) }.getOrNull() } ?: E1rmFormula.EPLEY
    val chosenBase = settings?.get(UserSettingsTable.baseMachine)?.let(::parseBaseMachine).orEmpty()
        .mapNotNull { (k, v) -> runCatching { UUID.fromString(v) }.getOrNull()?.let { k to it } }.toMap()

    val since180 = now.minus(Duration.ofDays(BASE_WINDOW_DAYS))
    val since90 = now.minus(Duration.ofDays(RATIO_WINDOW_DAYS))
    val join = WorkoutSets
        .join(SessionExercises, JoinType.INNER, WorkoutSets.sessionExerciseId, SessionExercises.id)
        .join(WorkoutSessions, JoinType.INNER, SessionExercises.sessionId, WorkoutSessions.id)
    val stats = HashMap<String, HashMap<UUID, RatioStat>>()
    join.selectAll().where {
        var c = (WorkoutSessions.userId eq uid) and WorkoutSessions.deletedAt.isNull() and WorkoutSessions.endedAt.isNotNull() and
            (WorkoutSessions.startedAt greaterEq since180) and SessionExercises.deletedAt.isNull() and SessionExercises.machineId.isNotNull() and
            (SessionExercises.exerciseId inList liveIds) and WorkoutSets.deletedAt.isNull() and (WorkoutSets.isWarmup eq false) and
            WorkoutSets.completedAt.isNotNull() and WorkoutSets.weightKg.isNotNull() and (WorkoutSets.weightKg greater BigDecimal.ZERO) and
            WorkoutSets.reps.isNotNull() and (WorkoutSets.reps greaterEq 1)
        if (excludeSessionId != null) c = c and (WorkoutSessions.id neq excludeSessionId)
        c
    }.forEach { r ->
        val ex = r[SessionExercises.exerciseId].toString()
        val m = r[SessionExercises.machineId]!!
        val sid = r[WorkoutSessions.id]
        val at = r[WorkoutSessions.startedAt]
        val st = stats.getOrPut(ex) { HashMap() }.getOrPut(m) { RatioStat() }
        st.sessions180 += sid
        if (st.firstAt == null || at < st.firstAt!!) st.firstAt = at
        if (at >= since90) {
            st.sessions90 += sid
            ProgramEngine.estimateOneRm(formula, r[WorkoutSets.weightKg]!!.toDouble(), r[WorkoutSets.reps]!!)?.let { if (it > st.best90) st.best90 = it }
        }
    }
    val base = HashMap<String, UUID>()
    for (ex in live) {
        val chosen = chosenBase[ex]
        if (chosen != null) { base[ex] = chosen; continue }
        val byM = stats[ex] ?: continue
        val pick = byM.entries.minWithOrNull(
            compareByDescending<Map.Entry<UUID, RatioStat>> { it.value.sessions180.size }
                .thenBy { it.value.firstAt ?: Instant.MAX }.thenBy { it.key },
        ) ?: continue
        base[ex] = pick.key
    }
    val allIds = (base.values + machineIds + stats.values.flatMap { it.keys }).distinct()
    val rows = if (allIds.isEmpty()) emptyList() else GymMachines.selectAll().where { GymMachines.id inList allIds }.toList()
    val names = rows.associate { it[GymMachines.id] to it[GymMachines.name] }
    val overrides = rows.mapNotNull { r -> r[GymMachines.ratioOverride]?.let { r[GymMachines.id] to it.toDouble() } }.toMap()
    return RatioBook(barbells, overrides, base, stats, names)
}

/** 기구들에 연결 종목별 계산 비율을 붙인다(REST·MCP 응답용). 읽기 전용 */
fun Transaction.attachRatios(uid: UUID, machines: List<Machine>): List<Machine> {
    if (machines.isEmpty()) return machines
    val book = ratioBook(uid, machines.flatMap { it.exerciseIds }, machines.map { UUID.fromString(it.id) })
    return machines.map { m ->
        val mid = UUID.fromString(m.id)
        m.copy(ratios = m.exerciseIds.mapNotNull { ex ->
            book.ratio(ex, mid)?.let { ExerciseRatio(ex, it.value, it.source, it.basisSessions) }
        }.takeIf { it.isNotEmpty() })
    }
}
