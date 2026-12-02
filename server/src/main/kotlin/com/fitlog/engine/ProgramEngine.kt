package com.fitlog.engine

import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.pow

/**
 * 계산 엔진 (engine.md). 순수 Kotlin: DB·HTTP·시계·난수에 의존하지 않는다.
 *
 * 해석(계약 보충):
 * - 판정은 COMPLETED 이벤트의 planSeq 가 아니라 "그 이벤트를 받는 시점의 state" 위치(nextDayIndex·week)의 계획 기준이다.
 * - plan() 의 "모두 성공" 가정에서 AMRAP_TABLE 의 amrapSet 은 max(목표 횟수, 증가분이 0보다 큰 가장 낮은 표 구간의 minReps) 회로 친다.
 * - CYCLE 규칙의 "이 사이클에서 AMRAP 목표 미달이 있었는지"는 failStreak[key] 에 센다(사이클 끝에 0으로 되돌림).
 * - FIXED 하중은 반올림하지 않는다(사용자가 정한 값 그대로).
 */
object ProgramEngine : ProgramCalculator {

    // ------------------------------------------------------------ 입력·초기 상태

    override fun requiredInputs(program: ProgramDefinition): Map<String, Needs> {
        val result = LinkedHashMap<String, Needs>()
        for (day in program.days) for (de in day.exercises) for (spec in de.sets) {
            when (val load = spec.load) {
                is Load.PercentTm -> result.putIfAbsent(stateKey(program, de.lift, load.of), Needs.TM)
                is Load.Working -> result.putIfAbsent(stateKey(program, de.lift, load.of), Needs.WORKING)
                else -> {}
            }
        }
        for ((key, rule) in program.progression) if (rule is Rule.Stages) result[stateKey(program, key, null)] = Needs.WORKING
        // RPE 하중만 쓰는 키는 E1RM 으로 나온다. 다른 하중도 쓰는 키는 TM·WORKING 그대로(둘 다 필요하면 requiredE1rm 을 본다)
        for (k in requiredE1rm(program)) result.putIfAbsent(k, Needs.E1RM)
        return result
    }

    override fun requiredE1rm(program: ProgramDefinition): Set<String> {
        val out = LinkedHashSet<String>()
        for (day in program.days) for (de in day.exercises) for (spec in de.sets) {
            val load = spec.load
            if (load is Load.Rpe) out += stateKey(program, de.lift, load.of)
        }
        return out
    }

    override fun optionalInputs(program: ProgramDefinition): Set<String> {
        val required = requiredInputs(program)
        val out = LinkedHashSet<String>()
        program.progression.filter { it.value is Rule.Double || isCustomStartWeight(it.value) }.keys
            .map { stateKey(program, it, null) }.filter { required[it] == Needs.WORKING }.forEach { out += it }
        for ((key, lift) in program.lifts) {
            if (key !in required || lift.tmFrom != null) continue
            if (lift.derive != null) out += key
            if (lift.fromFirstSession && required[key] == Needs.WORKING) out += key
            // 슬롯 lift 는 항상 fromFirstSession 처럼: 시작 무게를 비워 두고 첫 운동에서 정한다
            if (lift.slot != null && required[key] == Needs.WORKING) out += key
        }
        return out
    }

    /** CUSTOM RANGE_TOP + WORKING: DOUBLE 처럼 시작 무게를 비워둘 수 있다 */
    private fun isCustomStartWeight(r: Rule): Boolean =
        r is Rule.Custom && r.target == CustomTarget.WORKING && r.success.whenCond == SuccessWhen.RANGE_TOP

    /** plan() 의 "모두 성공" 가정에서 무게를 유지(HOLD)하는 규칙 */
    private fun isHoldAssumed(r: Rule): Boolean = r is Rule.Double ||
        (r is Rule.Custom && (r.success.whenCond == SuccessWhen.RANGE_TOP || r.success.method == SuccessMethod.E1RM))

    override fun initialState(program: ProgramDefinition, tm: Map<String, Double>, working: Map<String, Double>): ProgramState =
        initialState(program, tm, working, emptyMap(), EngineSettings())

    override fun initialState(program: ProgramDefinition, tm: Map<String, Double>, working: Map<String, Double>, settings: EngineSettings): ProgramState =
        initialState(program, tm, working, emptyMap(), settings)

    override fun initialState(program: ProgramDefinition, tm: Map<String, Double>, working: Map<String, Double>, e1rm: Map<String, Double>): ProgramState =
        initialState(program, tm, working, e1rm, EngineSettings())

    override fun initialState(program0: ProgramDefinition, tm: Map<String, Double>, working: Map<String, Double>, e1rm: Map<String, Double>, settings: EngineSettings): ProgramState {
        val program = WeightUnits.effective(program0, settings.lbExerciseIds, settings.minStepKg)
        val optional = optionalInputs(program)
        val required = requiredInputs(program)
        val tmAll = tm.toMutableMap()
        val workingAll = working.toMutableMap()
        // 자동 계산(derive): 사용자가 준 값이 없는 derive 키를 from 의 시작 값 × ratio 로 채운다(사슬 없음)
        for ((key, lift) in program.lifts) {
            val d = lift.derive ?: continue
            val needs = required[key] ?: continue
            if (needs == Needs.E1RM || lift.tmFrom != null) continue
            if (if (needs == Needs.TM) tm.containsKey(key) else working.containsKey(key)) continue
            val fromKey = stateKey(program, d.from, null)
            val base = when (required[fromKey]) {
                Needs.TM -> tm[fromKey]
                Needs.WORKING -> working[fromKey]
                Needs.E1RM, null -> null
            } ?: continue
            val prof = lift.exercise.id?.let { settings.weightSteps[it] }
            val v = if (prof != null && base * d.ratio > 0.0) prof.floorValidKg(base * d.ratio)
            else deriveWeight(base, d.ratio, program.roundingKg!!, unitOf(settings, lift.exercise.id))
            if (needs == Needs.TM) tmAll[key] = v else workingAll[key] = v
        }
        for ((key, needs) in required) {
            if (key in optional || needs == Needs.E1RM) continue
            val ok = if (needs == Needs.TM) tmAll.containsKey(key) else workingAll.containsKey(key)
            require(ok) { "missing ${needs.name} value for key: $key" }
        }
        for (key in requiredE1rm(program)) require(e1rm.containsKey(key)) { "missing E1RM value for key: $key" }
        for ((key, needs) in required) {
            // 비울 수 있는 키 중 TM 은 비운 채 시작할 수 없다(첫 운동에서 정하기는 WORKING 만)
            if (needs == Needs.TM && !tmAll.containsKey(key)) require(false) { "missing TM value for key: $key" }
        }
        return ProgramState(
            tm = tmAll.mapValues { r2(it.value) },
            working = workingAll.mapValues { r2(it.value) },
            nextDayIndex = program.phases?.firstOrNull()?.let { firstDayIndex(program, it) } ?: 0,
            e1rm = e1rm.mapValues { r2(it.value) },
            ladderIndex = program.lifts.mapNotNull { (k, l) ->
                val i = l.ladder?.indexOf(l.exercise.id) ?: -1
                if (i > 0) k to i else null
            }.toMap(),
        )
    }

    /** derive 규칙: base × ratio 를 roundingKg 단위 내림, 0 이하면 roundingKg */
    private fun deriveWeight(base: Double, ratio: Double, roundingKg: Double, unit: WeightUnit): Double {
        if (unit == WeightUnit.LB) {
            // lb 공간에서 lb step 단위 내림. 결과는 소수 둘째 자리 kg
            val stepKg = WeightUnits.lbFriendly(roundingKg)
            val stepLb = BigDecimal(WeightUnits.toLb(stepKg)).setScale(6, RoundingMode.HALF_UP)
            val rawLb = BigDecimal(WeightUnits.toLb(base * ratio)).setScale(6, RoundingMode.HALF_UP)
            val vLb = rawLb.divide(stepLb, 0, RoundingMode.FLOOR).multiply(stepLb)
            return if (vLb.signum() <= 0) r2(stepKg) else r2(WeightUnits.toKg(vLb.toDouble()))
        }
        val step = BigDecimal(roundingKg.toString())
        val raw = BigDecimal(base.toString()).multiply(BigDecimal(ratio.toString()))
        val v = raw.divide(step, 0, RoundingMode.FLOOR).multiply(step).toDouble()
        return if (v <= 0.0) roundingKg else v
    }

    /** 이 상태 키의 working 이 비어 있어도 되는 키(DOUBLE·derive·fromFirstSession). 첫 완료에서 정한다 */
    private fun mayStartEmpty(p: ProgramDefinition, key: String): Boolean =
        p.progression[key].let { it is Rule.Double || (it != null && isCustomStartWeight(it)) } || p.lifts[key]?.let { it.fromFirstSession || it.derive != null || it.slot != null } == true

    // ------------------------------------------------------------ 계획

    override fun plan(program0: ProgramDefinition, state: ProgramState, count: Int, settings: EngineSettings): List<PlannedDay> {
        val program = WeightUnits.effective(program0, settings.lbExerciseIds, settings.minStepKg)
        val out = ArrayList<PlannedDay>()
        var s = state
        for (i in 0 until count) {
            if (s.finished) break
            val day = program.days[s.nextDayIndex]
            val phase = program.phases?.getOrNull(s.phase)
            val expanded = expandDay(program, s, day, settings)
            val planSeq = s.seq + 1
            out += PlannedDay(
                planSeq = planSeq,
                dayIndex = s.nextDayIndex,
                dayKey = day.key,
                dayName = day.name,
                week = s.week,
                cycle = s.cycle,
                confirmed = i == 0,
                phaseKey = phase?.key,
                phaseName = phase?.name,
                exercises = expanded.map { x ->
                    val lift = program.lifts[x.de.lift]
                    PlannedExercise(
                        key = x.de.lift,
                        exerciseId = x.exerciseId,
                        accessory = x.de.accessory,
                        sets = x.sets.mapIndexed { si, xs ->
                            PlannedSet(
                                "${day.key}.${x.index}.$si", if (xs.timed) 0 else xs.reps, xs.weight, xs.amrap, xs.warmup,
                                if (xs.timed || xs.total != null) null else xs.repsMax,
                                xs.restSec, if (xs.drop) "DROP" else null, xs.rpe,
                                if (xs.timed) xs.reps else null, if (xs.timed) xs.repsMax else null, xs.total, xs.rir,
                                rawWeightKg = xs.raw,
                                stepSource = if (xs.raw != null) x.exerciseId?.let { settings.weightStepSources[it] }?.kind else null,
                                stepLabel = if (xs.raw != null) x.exerciseId?.let { settings.weightStepSources[it] }?.label() else null,
                            )
                        },
                        superset = x.de.superset,
                        slot = lift?.slot,
                        ladder = lift?.ladder?.let { LadderInfo((s.ladderIndex[x.de.lift] ?: 0).coerceIn(0, it.lastIndex), it.size) },
                    )
                },
            )
            if (i < count - 1) {
                val next = apply(program, s, ProgramEvent.Completed(planSeq, assumeAllSuccess(program, day, expanded)), settings)
                // DOUBLE·CUSTOM(RANGE_TOP·E1RM) 키는 "모두 성공" 가정에서 무게 유지(HOLD 가정): 상태를 되돌린다
                val keys = program.progression.filter { isHoldAssumed(it.value) }.keys
                val tmKeys = program.progression.filter { isHoldAssumed(it.value) && (it.value as? Rule.Custom)?.target == CustomTarget.TM }.keys
                s = if (keys.isEmpty()) next else next.copy(
                    tm = restore(next.tm, s.tm, tmKeys),
                    working = restore(next.working, s.working, keys),
                    failStreak = restore(next.failStreak, s.failStreak, keys),
                    successStreak = restore(next.successStreak, s.successStreak, keys),
                    periodResult = restore(next.periodResult, s.periodResult, keys),
                    pendingTmDelta = restore(next.pendingTmDelta, s.pendingTmDelta, keys),
                )
            }
        }
        return out
    }

    private fun <V> restore(next: Map<String, V>, from: Map<String, V>, keys: Set<String>): Map<String, V> =
        next.filterKeys { it !in keys } + from.filterKeys { it in keys }

    private fun assumeAllSuccess(program: ProgramDefinition, day: Day, expanded: List<XEx>): List<PerformedExercise> =
        expanded.map { x ->
            val rule = program.progression[x.de.lift]
            val amrapIdx = if (rule is Rule.AmrapTable || (rule is Rule.Custom && rule.success.whenCond == SuccessWhen.AMRAP_REPS)) amrapIndex(x) else -1
            PerformedExercise(
                liftKey = x.de.lift,
                accessory = x.de.accessory,
                sets = x.sets.mapIndexedNotNull { si, xs ->
                    // RPE 하중 세트는 가정에서 뺀다(기록이 없는 것으로 → e1rm 이 계획 계산 중에 흔들리지 않는다)
                    if (xs.rpe != null) return@mapIndexedNotNull null
                    var reps = xs.reps
                    if (si == amrapIdx && rule is Rule.AmrapTable) {
                        val lowestPositive = rule.table.filter { it.incrementKg > 0 }.minOfOrNull { it.minReps }
                        if (lowestPositive != null) reps = maxOf(reps, lowestPositive)
                    } else if (si == amrapIdx && rule is Rule.Custom) {
                        val lowestPositive = rule.steps.orEmpty().filter { it.amount > 0 }.minOfOrNull { it.minReps }
                        if (lowestPositive != null) reps = maxOf(reps, lowestPositive)
                    }
                    PerformedSet(
                        "${day.key}.${x.index}.$si", if (xs.timed) 0 else reps, xs.weight, xs.warmup, if (xs.drop) "DROP" else "NORMAL",
                        durationSec = if (xs.timed) reps else null,
                    )
                },
            )
        }

    // ------------------------------------------------------------ 세트 펼치기

    private data class XSet(
        val reps: Int, val amrap: Boolean, val warmup: Boolean, val weight: Double?, val repsMax: Int? = null, val restSec: Int? = null,
        val drop: Boolean = false,
        /** RPE 하중이면 목표 RPE. 판정에서 드롭 세트처럼 빠지고 e1rm 갱신에만 쓴다 */
        val rpe: Double? = null,
        /** RPE 하중이 기준으로 쓰는 e1rm 키 */
        val eKey: String? = null,
        /** 시간 세트: reps(·repsMax)가 초를 뜻한다 */
        val timed: Boolean = false,
        /** 총 반복 목표 세트(reps = min, repsMax = max) */
        val total: TotalReps? = null,
        val rir: Int? = null,
        /** 중량 단계 프로필로 무게가 바뀐 세트의 반올림 전 값 */
        val raw: Double? = null,
    ) {
        /** 성공·실패 판정에서 빠지는 세트(드롭·RPE) */
        val excluded: Boolean get() = drop || rpe != null
    }
    private class XEx(val de: DayExercise, val index: Int, val exerciseId: String?, val sets: List<XSet>)

    private fun expandDay(p: ProgramDefinition, s: ProgramState, day: Day, settings: EngineSettings): List<XEx> =
        day.exercises.mapIndexedNotNull { ei, de ->
            val liftDef = p.lifts[de.lift]
            val exerciseId = liftDef?.ladder?.let { it[(s.ladderIndex[de.lift] ?: 0).coerceIn(0, it.lastIndex)] }
                ?: liftDef?.exercise?.id
            require(exerciseId != null || liftDef?.slot != null) { "lift has no exercise id: ${de.lift}" }
            val ladderRule = p.progression[de.lift] as? Rule.Ladder
            val stageRule = p.progression[de.lift] as? Rule.Stages
            val sets = ArrayList<XSet>()
            var stageDone = false
            for (spec in de.sets) {
                val weekly = spec.weekly?.getOrNull(s.week - 1)
                if (weekly?.skip == true) continue
                val load = overrideValue(spec.load, weekly?.value)
                val addKg = weekly?.addKg ?: 0.0
                val rest = spec.restSec ?: de.restSec
                if (stageRule != null && !spec.warmup && !spec.drop) {
                    if (stageDone) continue
                    stageDone = true
                    val idx = (s.stage[de.lift] ?: 0).coerceIn(0, stageRule.stages.lastIndex)
                    val st = stageRule.stages[idx]
                    val wr = weightRes(p, s, de, load, exerciseId, settings, addKg)
                    val w = wr.weight
                    repeat(st.sets) { n -> sets += XSet(st.reps, st.lastAmrap && n == st.sets - 1, false, w, null, rest, raw = wr.raw) }
                } else if (spec.totalReps != null) {
                    // 총 반복 목표: 세트 하나로 펼친다(count 무시). 무게는 하중 그대로
                    val t = spec.totalReps
                    val wr = weightRes(p, s, de, load, exerciseId, settings, addKg, maxOf(1, t.min))
                    val w = wr.weight
                    sets += XSet(t.min, false, false, w, t.max?.takeIf { it > t.min }, rest, total = t, raw = wr.raw)
                } else if (spec.durationSec != null) {
                    // 시간 세트: reps 자리에 목표 초(+ 단계 안 목표·누적 증가)를 담는다
                    val add = s.durationAdd[de.lift] ?: 0
                    val base = if (ladderRule != null && !spec.warmup && !spec.drop) s.ladderTarget[de.lift] ?: spec.durationSec else spec.durationSec + add
                    val max = spec.durationMaxSec?.let { it + add }
                    val wr = weightRes(p, s, de, load, exerciseId, settings, addKg, 1)
                    val w = wr.weight
                    repeat(weekly?.count ?: spec.count) { sets += XSet(base, false, spec.warmup, w, max, rest, spec.drop, timed = true, raw = wr.raw) }
                } else {
                    val reps = if (ladderRule != null && !spec.warmup && !spec.drop) s.ladderTarget[de.lift] ?: spec.reps else weekly?.reps ?: spec.reps
                    val wr = weightRes(p, s, de, load, exerciseId, settings, addKg, reps)
                    val w = wr.weight
                    val amrap = weekly?.amrap ?: spec.amrap
                    val repsMax = (weekly?.repsMax ?: spec.repsMax)?.takeIf { !amrap }
                    val rpeLoad = load as? Load.Rpe
                    val rpe = rpeLoad?.targetRpe()
                    val eKey = rpeLoad?.let { stateKey(p, de.lift, it.of) }
                    repeat(weekly?.count ?: spec.count) { sets += XSet(reps, amrap, spec.warmup, w, repsMax, rest, spec.drop, rpe, eKey, rir = spec.rir ?: if (spec.warmup || spec.drop) null else liftDef?.rir ?: p.defaultRir, raw = wr.raw) }
                }
            }
            if (sets.isEmpty()) null else XEx(de, ei, exerciseId, sets)
        }

    private fun overrideValue(load: Load, value: Double?): Load = when {
        value == null -> load
        load is Load.PercentTm -> load.copy(value = value)
        load is Load.Working -> load.copy(value = value)
        else -> load
    }

    private fun unitOf(settings: EngineSettings, exerciseId: String?): WeightUnit =
        if (exerciseId != null && exerciseId in settings.lbExerciseIds) WeightUnit.LB else WeightUnit.KG

    private class WeightRes(val weight: Double?, val raw: Double? = null)

    /** 중량 단계 프로필이 있는 종목: raw(kg) 를 프로필에서 내림(바벨 하한 무시). 바뀐 경우에만 raw 를 함께 돌려준다 */
    private fun stepped(profile: WeightStepProfile?, raw: Double, assisted: Boolean = false, normal: () -> Double): WeightRes {
        // 목록 범위 밖(덤벨 PARTIAL·UNKNOWN)은 목록을 쓰지 않고 기본 반올림(gym-registration-fixes.md 2절)
        if (profile == null || raw <= 0.0 || !profile.usesList(raw)) return WeightRes(normal())
        val w = if (assisted) profile.ceilValidKg(raw) else profile.floorValidKg(raw)
        val r = r2(raw)
        return WeightRes(w, if (kotlin.math.abs(r - w) > 0.004) r else null)
    }

    private fun weightOf(p: ProgramDefinition, s: ProgramState, de: DayExercise, load: Load, exerciseId: String?, settings: EngineSettings, addKg: Double = 0.0, reps: Int = 1): Double? =
        weightRes(p, s, de, load, exerciseId, settings, addKg, reps).weight

    private fun weightRes(p: ProgramDefinition, s: ProgramState, de: DayExercise, load: Load, exerciseId: String?, settings: EngineSettings, addKg: Double = 0.0, reps: Int = 1): WeightRes {
        val barbell = exerciseId != null && exerciseId in settings.barbellExerciseIds
        val unit = unitOf(settings, exerciseId)
        val profile = exerciseId?.let { settings.weightSteps[it] }
        // 보조(ASSISTED) 종목은 위로 올림(보조를 더 주는 쪽이 안전)
        val assisted = exerciseId != null && exerciseId in settings.assistedExerciseIds
        fun round(raw: Double, step: Double, bar: Double): Double =
            if (assisted) roundWeightCeil(raw, step, bar, barbell, unit) else roundWeight(raw, step, bar, barbell, unit)
        val step = if (unit == WeightUnit.LB) WeightUnits.lbFriendly(p.roundingKg!!) else p.roundingKg!!
        val bar = if (unit == WeightUnit.LB) WeightUnits.lbFriendly(p.barKg) else p.barKg
        val add = if (unit == WeightUnit.LB) WeightUnits.lbFriendly(addKg) else addKg
        return when (load) {
            is Load.PercentTm -> {
                val key = stateKey(p, de.lift, load.of)
                val base = checkNotNull(s.tm[key]) { "missing tm for key: $key" }
                val raw = base * load.value + add
                stepped(profile, raw, assisted) { round(raw, step, bar) }
            }
            is Load.Working -> {
                val key = stateKey(p, de.lift, load.of)
                val base = s.working[key]
                    ?: if (mayStartEmpty(p, key)) return WeightRes(null) else error("missing working for key: $key")
                val raw = base * load.value + add
                stepped(profile, raw, assisted) { round(raw, step, bar) }
            }
            is Load.Rpe -> {
                val key = stateKey(p, de.lift, load.of)
                val base = checkNotNull(s.e1rm[key]) { "missing e1rm for key: $key" }
                val raw = base * RpeTable.pct(reps, load.targetRpe()) + add
                stepped(profile, raw, assisted) { round(raw, step, bar) }
            }
            is Load.Fixed -> WeightRes(if (unit == WeightUnit.LB) r2(WeightUnits.lbFriendly(load.kg) + WeightUnits.lbFriendly(addKg)) else load.kg + addKg)
            Load.Bodyweight -> WeightRes(0.0)
            Load.NoLoad -> WeightRes(null)
        }
    }

    /** 하중이 가리키는 실제 상태 키: of ?: 종목 키, 그리고 tmFrom 을 따라간다 */
    internal fun stateKey(p: ProgramDefinition, lift: String, of: String?): String {
        var key = of ?: lift
        var guard = 0
        while (guard++ < 8) key = p.lifts[key]?.tmFrom ?: break
        return key
    }

    /** AMRAP_TABLE 이 볼 세트의 펼친 뒤 인덱스(amrapSet, 없으면 첫 AMRAP 세트). 없으면 -1 */
    private fun amrapIndex(x: XEx): Int =
        x.de.amrapSet ?: x.sets.indexOfFirst { it.amrap && !it.warmup && !it.excluded }

    // ------------------------------------------------------------ 이벤트 적용

    private class M(s: ProgramState, val assisted: Set<String> = emptySet(), val profiles: Map<String, WeightStepProfile> = emptyMap()) {
        val tm = s.tm.toMutableMap()
        val working = s.working.toMutableMap()
        val stage = s.stage.toMutableMap()
        val failStreak = s.failStreak.toMutableMap()
        val pending = s.pendingTmDelta.toMutableMap()
        val successStreak = s.successStreak.toMutableMap()
        val periodResult = s.periodResult.toMutableMap()
        var week = s.week
        var cycle = s.cycle
        var nextDayIndex = s.nextDayIndex
        var seq = s.seq
        val e1rm = s.e1rm.toMutableMap()
        var phase = s.phase
        var weeksDone = s.weeksDone
        var finished = s.finished
        val ladderIndex = s.ladderIndex.toMutableMap()
        val ladderTarget = s.ladderTarget.toMutableMap()
        val durationAdd = s.durationAdd.toMutableMap()

        /**
         * 성공 증량 한 번을 적용한 값. 보조(ASSISTED) 키는 반대로 빼고(0 아래로 안 감), 중량 단계 프로필이 있고 stepUp 이 있으면
         * incrementKg 대신 지금 무게에서 유효 값 stepUp 칸 위(보조면 아래)로 옮긴다
         */
        fun inc(key: String, cur: Double, amount: Double, stepUp: Int? = null): Double {
            val a = key in assisted
            val prof = profiles[key]
            if (stepUp != null && prof != null && cur > 0.0) return r2(prof.stepKg(cur, stepUp, up = !a))
            return if (a) r2(maxOf(0.0, cur - amount)) else r2(cur + amount)
        }

        /** 디로드(비율 pct 감소)를 적용한 값. 보조 키는 보조를 늘린다(× (1 + pct)) */
        fun deload(key: String, cur: Double, pct: Double): Double = r2(if (key in assisted) cur * (1 + pct) else cur * (1 - pct))

        fun toState() = ProgramState(
            tm, working, stage, failStreak, pending, week, cycle, nextDayIndex, seq, successStreak, periodResult,
            e1rm = e1rm, phase = phase, weeksDone = weeksDone, finished = finished,
            ladderIndex = ladderIndex, ladderTarget = ladderTarget, durationAdd = durationAdd,
        )
    }

    override fun apply(program0: ProgramDefinition, state: ProgramState, event: ProgramEvent, settings: EngineSettings): ProgramState {
        val program = WeightUnits.effective(program0, settings.lbExerciseIds, settings.minStepKg)
        val exIds = program.progression.keys.mapNotNull { k -> program.lifts[k]?.exercise?.id?.let { k to it } }
        val m = M(
            state,
            assisted = exIds.filter { it.second in settings.assistedExerciseIds }.mapTo(HashSet()) { it.first },
            profiles = exIds.mapNotNull { (k, id) -> settings.weightSteps[id]?.let { k to it } }.toMap(),
        )
        when (event) {
            is ProgramEvent.Adjusted -> {
                event.tm.forEach { (k, v) -> m.tm[k] = r2(v) }
                event.working.forEach { (k, v) -> m.working[k] = r2(v) }
                event.e1rm.forEach { (k, v) -> m.e1rm[k] = r2(v) }
            }
            // 끝난 프로그램에는 더 이상 회차가 없다(남은 기록이 있어도 상태를 바꾸지 않는다)
            is ProgramEvent.Skipped, is ProgramEvent.Completed -> if (state.finished) return state else applyTurn(program, state, event, settings, m)
        }
        return m.toState()
    }

    private fun applyTurn(program: ProgramDefinition, state: ProgramState, event: ProgramEvent, settings: EngineSettings, m: M) {
        when (event) {
            is ProgramEvent.Adjusted -> {}
            is ProgramEvent.Skipped -> {
                m.seq += 1
                if (event.policy == SkipPolicy.FIXED_DATE) advanceDay(program, m)
            }
            is ProgramEvent.Completed -> {
                if (!event.deload) judge(program, state, event, settings, m)
                m.seq += 1
                advanceDay(program, m)
            }
        }
    }

    private fun judge(p: ProgramDefinition, s: ProgramState, event: ProgramEvent.Completed, settings: EngineSettings, m: M) {
        val day = p.days[s.nextDayIndex]
        // 앱에서 DROP 으로 바꾼 세트는 계획 세트도 판정에서 뺀다(계획의 drop 세트와 같음)
        val droppedKeys = event.exercises.flatMap { it.sets }.filter { it.setType == "DROP" }.mapNotNull { it.plannedSetKey }.toSet()
        val expanded = expandDay(p, s, day, settings).map { x ->
            if (droppedKeys.isEmpty()) x else XEx(x.de, x.index, x.exerciseId, x.sets.mapIndexed { si, xs ->
                if ("${day.key}.${x.index}.$si" in droppedKeys) xs.copy(drop = true) else xs
            })
        }
        // plannedSetKey -> 실제 횟수(워밍업 제외, 같은 키가 여럿이면 최대). 시간 세트는 기록 초
        val timedKeys = expanded.flatMap { x -> x.sets.indices.filter { x.sets[it].timed }.map { "${day.key}.${x.index}.$it" } }.toSet()
        val performed = HashMap<String, Int>()
        for (pe in event.exercises) for (ps in pe.sets) {
            val key = ps.plannedSetKey ?: continue
            if (ps.isWarmup || ps.setType == "DROP") continue
            performed.merge(key, (if (key in timedKeys) ps.durationSec else ps.reps) ?: 0, ::maxOf)
        }
        // 총 반복 세트: 그 lift 의 기록 세트(계획 밖 추가 세트 포함)의 횟수 합계
        for (x in expanded) for (si in x.sets.indices) if (x.sets[si].total != null) {
            performed["${day.key}.${x.index}.$si"] = event.exercises.filter { it.liftKey == x.de.lift && !it.accessory }
                .flatMap { it.sets }.filter { !it.isWarmup && it.setType != "DROP" }.sumOf { it.reps ?: 0 }
        }
        val weights = HashMap<String, Double>()
        // 기록된 RIR(= 10 − 기록 RPE)이 있는 세트: plannedSetKey -> RIR(같은 키가 여럿이면 가장 낮은 값). requireRir 판정용
        val rirRecorded = HashMap<String, Double>()
        for (pe in event.exercises) for (ps in pe.sets) {
            val key = ps.plannedSetKey ?: continue
            if (ps.isWarmup || ps.setType == "DROP") continue
            ps.rpe?.let { rirRecorded.merge(key, 10.0 - it, ::minOf) }
        }
        // RPE 하중 세트의 기록(무게·횟수가 모두 있는 것): plannedSetKey -> (무게, 횟수, 기록 RPE)
        val recorded = HashMap<String, Triple<Double, Int, Double?>>()
        for (pe in event.exercises) for (ps in pe.sets) {
            val key = ps.plannedSetKey ?: continue
            if (ps.isWarmup || ps.setType == "DROP") continue
            ps.weightKg?.let { weights[key] = it }
            if (ps.weightKg != null && ps.reps != null) recorded[key] = Triple(ps.weightKg, ps.reps, ps.rpe)
        }
        fun repsOf(x: XEx, si: Int): Int = performed["${day.key}.${x.index}.$si"] ?: 0
        fun setOk(x: XEx, si: Int): Boolean = repsOf(x, si) >= x.sets[si].reps
        fun allOk(xs: List<XEx>): Boolean = xs.all { x -> x.sets.indices.all { si -> x.sets[si].warmup || x.sets[si].excluded || setOk(x, si) } }

        /** working 이 비어 있는 선택 키: 판정 세트 중 무게 있는 세트의 최소 무게(없으면 null) */
        fun firstWeight(key: String, xs: List<XEx>): Double? {
            if (!mayStartEmpty(p, key)) return null
            if (p.progression[key] !is Rule.Double && requiredInputs(p)[key] != Needs.WORKING) return null
            return xs.flatMap { x -> x.sets.indices.filter { !x.sets[it].warmup && !x.sets[it].excluded }.map { x to it } }
                .mapNotNull { (x, si) -> weights["${day.key}.${x.index}.$si"]?.takeIf { it > 0.0 } }
                .minOrNull()?.let { r2(it) }
        }

        val counted = expanded.filter { !it.de.accessory && it.de.countsForProgression }
        for ((key, rule) in p.progression) {
            val xs = counted.filter { it.de.lift == key }
            if (xs.isEmpty()) continue
            // 그날 이 종목의 판정 세트가 RPE 하중뿐이면(다른 날엔 다른 하중이어도) 규칙은 건드리지 않는다
            if (xs.all { x -> x.sets.all { it.warmup || it.excluded } } && xs.any { x -> x.sets.any { it.rpe != null } }) continue
            if (rule is Rule.Linear || rule is Rule.Double || rule is Rule.Custom) {
                val workSets = xs.flatMap { x -> x.sets.indices.filter { !x.sets[it].warmup && !x.sets[it].excluded }.map { x to it } }
                if (workSets.isNotEmpty() && workSets.all { (x, si) -> x.sets[si].timed }) {
                    judgeTimed(key, rule, workSets, ::repsOf, m)
                    continue
                }
            }
            when (rule) {
                is Rule.NoRule -> {}
                is Rule.Ladder -> judgeLadder(key, rule, xs, p.lifts[key]?.ladder?.size ?: 1, ::repsOf, m)
                is Rule.Linear -> {
                    val w = m.working[key] ?: firstWeight(key, xs) ?: continue
                    m.working[key] = w
                    if (allOk(xs)) {
                        m.working[key] = m.inc(key, w, rule.incrementKg, rule.stepUp)
                        m.failStreak[key] = 0
                    } else {
                        val fs = (m.failStreak[key] ?: 0) + 1
                        if (fs >= rule.failuresBeforeDeload) {
                            m.working[key] = m.deload(key, w, rule.deloadPercent)
                            m.failStreak[key] = 0
                        } else m.failStreak[key] = fs
                    }
                }
                is Rule.Double -> {
                    val judged = xs.flatMap { x -> x.sets.indices.filter { !x.sets[it].warmup && !x.sets[it].excluded }.map { x to it } }
                    if (judged.isEmpty()) continue
                    val w = m.working[key] ?: firstWeight(key, xs) ?: continue
                    m.working[key] = w
                    if (judged.all { (x, si) -> repsOf(x, si) >= (x.sets[si].repsMax ?: x.sets[si].reps) }) {
                        m.working[key] = m.inc(key, w, rule.incrementKg, rule.stepUp)
                        m.failStreak[key] = 0
                    } else if (judged.any { (x, si) -> repsOf(x, si) < x.sets[si].reps }) {
                        val fs = (m.failStreak[key] ?: 0) + 1
                        if (fs >= rule.failuresBeforeDeload) {
                            m.working[key] = m.deload(key, w, rule.deloadPercent)
                            m.failStreak[key] = 0
                        } else m.failStreak[key] = fs
                    } else m.failStreak[key] = 0
                }
                is Rule.Stages -> {
                    val w = m.working[key] ?: firstWeight(key, xs) ?: continue
                    m.working[key] = w
                    if (allOk(xs)) {
                        m.working[key] = m.inc(key, w, rule.incrementKg)
                    } else {
                        val cur = (m.stage[key] ?: 0).coerceIn(0, rule.stages.lastIndex)
                        if (cur < rule.stages.lastIndex) {
                            m.stage[key] = cur + 1
                        } else {
                            m.stage[key] = 0
                            m.working[key] = m.deload(key, w, rule.deloadPercent)
                        }
                    }
                }
                is Rule.AmrapTable -> {
                    val x = xs.first()
                    val idx = amrapIndex(x)
                    if (idx < 0 || idx >= x.sets.size) continue
                    val reps = repsOf(x, idx)
                    val row = rule.table
                        .filter { reps >= it.minReps && (it.maxReps == null || reps <= it.maxReps) }
                        .maxByOrNull { it.minReps }
                    val delta = row?.incrementKg ?: 0.0
                    m.pending[key] = r2((m.pending[key] ?: 0.0) + delta)
                    val fs = if (delta == 0.0) (m.failStreak[key] ?: 0) + 1 else 0
                    m.failStreak[key] = fs
                    if (rule.applyAt == ApplyAt.SESSION) {
                        val tm = m.tm[key] ?: continue
                        var next = m.inc(key, tm, m.pending[key] ?: 0.0)
                        m.pending.remove(key)
                        if (fs >= rule.failuresBeforeDeload) {
                            next = m.deload(key, next, rule.deloadPercent)
                            m.failStreak[key] = 0
                        }
                        m.tm[key] = r2(next)
                    }
                }
                is Rule.Custom -> judgeCustom(key, rule, xs, settings, m, day.key, ::repsOf, weights, ::firstWeight, rirRecorded)
                is Rule.Cycle -> {
                    // 사이클의 마지막 주는 제외하고 AMRAP 세트 목표 미달을 센다
                    val cw = periodWeeks(p, s.phase)
                    if (cw != null && s.week >= cw) continue
                    val miss = xs.any { x -> x.sets.indices.any { si -> x.sets[si].amrap && !x.sets[si].warmup && !x.sets[si].excluded && !setOk(x, si) } }
                    if (miss) m.failStreak[key] = (m.failStreak[key] ?: 0) + 1
                }
            }
        }
        updateE1rm(day, expanded, recorded, m)
    }

    /**
     * 시간 세트만 있는 lift 의 LINEAR·DOUBLE·CUSTOM(ALL_SETS·RANGE_TOP): 횟수 대신 초로 같은 규칙을 적용하고,
     * 증량 대신 목표 초를 incrementSec 만큼 올린다(상태 durationAdd). 실패 감량은 누적 증가분에 곱한다.
     */
    private fun judgeTimed(key: String, rule: Rule, judged: List<Pair<XEx, Int>>, repsOf: (XEx, Int) -> Int, m: M) {
        val add = m.durationAdd[key] ?: 0
        val allReach = judged.all { (x, si) -> repsOf(x, si) >= x.sets[si].reps }
        val allTop = judged.all { (x, si) -> repsOf(x, si) >= (x.sets[si].repsMax ?: x.sets[si].reps) }
        val anyBelow = !allReach
        fun deload(pct: kotlin.Double) { m.durationAdd[key] = (add * (1 - pct)).toInt().coerceAtLeast(0) }
        when (rule) {
            is Rule.Linear -> if (allReach) {
                m.durationAdd[key] = add + rule.incrementSec
                m.failStreak[key] = 0
            } else {
                val fs = (m.failStreak[key] ?: 0) + 1
                if (fs >= rule.failuresBeforeDeload) { deload(rule.deloadPercent); m.failStreak[key] = 0 } else m.failStreak[key] = fs
            }
            is Rule.Double -> if (allTop) {
                m.durationAdd[key] = add + rule.incrementSec
                m.failStreak[key] = 0
            } else if (anyBelow) {
                val fs = (m.failStreak[key] ?: 0) + 1
                if (fs >= rule.failuresBeforeDeload) { deload(rule.deloadPercent); m.failStreak[key] = 0 } else m.failStreak[key] = fs
            } else m.failStreak[key] = 0
            is Rule.Custom -> {
                val success = if (rule.success.whenCond == SuccessWhen.RANGE_TOP) allTop else allReach
                val fail = anyBelow
                if (fail) {
                    m.successStreak[key] = 0
                    val f = rule.failure
                    val n = (m.failStreak[key] ?: 0) + 1
                    if (f != null && n >= f.afterConsecutive) {
                        m.failStreak[key] = 0
                        when (f.method) {
                            FailureMethod.MULTIPLY -> m.durationAdd[key] = (add * f.amount).toInt().coerceAtLeast(0)
                            FailureMethod.SUBTRACT_KG -> m.durationAdd[key] = (add - f.amount.toInt()).coerceAtLeast(0)
                            FailureMethod.NONE -> {}
                        }
                    } else m.failStreak[key] = n
                } else if (success) {
                    m.failStreak[key] = 0
                    val n = (m.successStreak[key] ?: 0) + 1
                    if (n >= rule.success.afterConsecutive) { m.successStreak[key] = 0; m.durationAdd[key] = add + rule.incrementSec } else m.successStreak[key] = n
                } else {
                    m.successStreak[key] = 0
                    m.failStreak[key] = 0
                }
            }
            else -> {}
        }
    }

    /** LADDER: 모든 작업 세트가 상한 이상이면 연속 +1, 연속이 채워지면 다음 단계(마지막이면 그대로)로 올리고 목표를 reset 값으로. 아니면 목표 +1(시간은 +incrementSec, 상한까지) */
    private fun judgeLadder(key: String, rule: Rule.Ladder, xs: List<XEx>, ladderSize: Int, repsOf: (XEx, Int) -> Int, m: M) {
        val judged = xs.flatMap { x -> x.sets.indices.filter { !x.sets[it].warmup && !x.sets[it].excluded }.map { x to it } }
        if (judged.isEmpty()) return
        val timed = judged.first().let { (x, si) -> x.sets[si].timed }
        val upper = (if (timed) rule.upperSec else rule.upperReps) ?: return
        val reset = (if (timed) rule.resetSec else rule.resetReps) ?: return
        val step = if (timed) rule.incrementSec else 1
        val cur = judged.first().let { (x, si) -> x.sets[si].reps }
        val success = judged.all { (x, si) -> repsOf(x, si) >= upper }
        val streak = if (success) (m.successStreak[key] ?: 0) + 1 else 0
        val idx = m.ladderIndex[key] ?: 0
        if (success && streak >= rule.afterConsecutive && idx < ladderSize - 1) {
            m.ladderIndex[key] = idx + 1
            m.ladderTarget[key] = reset
            m.successStreak[key] = 0
        } else {
            m.successStreak[key] = streak
            m.ladderTarget[key] = minOf(cur + step, upper)
        }
    }

    /**
     * RPE 하중 세트를 가진 키마다 그 회차의 탑 세트(기록된 무게·횟수가 있는 첫 RPE 세트)로 e1rm 을 다시 잡는다.
     * 새 e1rm = 무게 ÷ pct(횟수, 기록 RPE ?: 목표 RPE). 횟수가 0 이거나 12 초과면 건너뛰고, 결과는 0.5kg 단위로 반올림.
     */
    private fun updateE1rm(day: Day, expanded: List<XEx>, recorded: Map<String, Triple<Double, Int, Double?>>, m: M) {
        val done = HashSet<String>()
        for (x in expanded) for (si in x.sets.indices) {
            val xs = x.sets[si]
            val key = xs.eKey ?: continue
            if (xs.warmup || key in done) continue
            val (weight, reps, rpe) = recorded["${day.key}.${x.index}.$si"] ?: continue
            done += key
            if (reps < 1 || reps > RPE_MAX_REPS || weight <= 0.0) continue
            val used = (rpe ?: xs.rpe ?: continue).coerceIn(1.0, 10.0)
            m.e1rm[key] = roundHalfKg(weight / RpeTable.pct(reps, used))
        }
    }

    private const val RPE_MAX_REPS = 12

    private fun roundHalfKg(x: Double): Double =
        BigDecimal(x.toString()).multiply(BigDecimal(2)).setScale(0, RoundingMode.HALF_UP).divide(BigDecimal(2)).toDouble()

    /** 지금 단계(없으면 cycleWeeks)의 주 수. judge 가 사이클·단계의 마지막 주를 가르는 데 쓴다 */
    private fun periodWeeks(p: ProgramDefinition, phase: Int): Int? = p.phases?.getOrNull(phase)?.weeks ?: p.cycleWeeks

    /** 다음 날로 넘긴다. 마지막 날 다음이면 주(필요하면 사이클·단계)를 넘기고 주·사이클 끝 처리를 한다 */
    private fun advanceDay(p: ProgramDefinition, m: M) {
        val phases = p.phases
        if (phases != null) { advancePhased(p, m, phases); return }
        m.nextDayIndex += 1
        if (m.nextDayIndex < p.days.size) return
        m.nextDayIndex = 0
        m.week += 1
        if (p.durationWeeks != null) m.weeksDone += 1
        weekEnd(p, m)
        if (p.cycleWeeks != null && m.week > p.cycleWeeks) {
            m.week = 1
            m.cycle += 1
            cycleEnd(p, m)
        }
        val duration = p.durationWeeks ?: return
        when (p.onEnd?.type ?: OnEndType.FINISH) {
            OnEndType.REPEAT ->
                if (m.weeksDone % duration == 0 && p.cycleWeeks == null) { cycleEnd(p, m); m.week = 1; m.cycle += 1 }
            else ->
                if (m.weeksDone >= duration) {
                    if (p.cycleWeeks == null) cycleEnd(p, m)
                    m.finished = true
                }
        }
    }

    private fun firstDayIndex(p: ProgramDefinition, phase: Phase): Int =
        p.days.indexOfFirst { it.key == phase.days.firstOrNull() }.coerceAtLeast(0)

    /** 단계 안에서: 단계의 days 순서로 돌고, 한 바퀴가 한 주. 단계의 주 수를 채우면 cycleEnd 를 한 번 하고 다음 단계로 */
    private fun advancePhased(p: ProgramDefinition, m: M, phases: List<Phase>) {
        val ph = phases[m.phase.coerceIn(0, phases.lastIndex)]
        val pos = ph.days.indexOf(p.days.getOrNull(m.nextDayIndex)?.key)
        if (pos >= 0 && pos + 1 < ph.days.size) {
            m.nextDayIndex = p.days.indexOfFirst { it.key == ph.days[pos + 1] }.coerceAtLeast(0)
            return
        }
        m.week += 1
        m.weeksDone += 1
        weekEnd(p, m)
        if (m.week <= ph.weeks) {
            m.nextDayIndex = firstDayIndex(p, ph)
            return
        }
        cycleEnd(p, m)
        if (m.phase + 1 < phases.size) {
            m.phase += 1
            m.week = 1
            m.nextDayIndex = firstDayIndex(p, phases[m.phase])
        } else if ((p.onEnd?.type ?: OnEndType.REPEAT) == OnEndType.REPEAT) {
            m.phase = 0
            m.week = 1
            m.cycle += 1
            m.nextDayIndex = firstDayIndex(p, phases[0])
        } else {
            m.week = ph.weeks
            m.finished = true
        }
    }

    private fun weekEnd(p: ProgramDefinition, m: M) {
        for ((key, rule) in p.progression) {
            if (rule is Rule.Custom && rule.applyAt == CustomApplyAt.WEEK_END) { customPeriodEnd(key, rule, m); continue }
            if (rule !is Rule.AmrapTable || rule.applyAt != ApplyAt.WEEK_END) continue
            val tm = m.tm[key] ?: continue
            var next = m.inc(key, tm, m.pending[key] ?: 0.0)
            m.pending.remove(key)
            if ((m.failStreak[key] ?: 0) >= rule.failuresBeforeDeload) {
                next = m.deload(key, next, rule.deloadPercent)
                m.failStreak[key] = 0
            }
            m.tm[key] = r2(next)
        }
    }

    private fun cycleEnd(p: ProgramDefinition, m: M) {
        for ((key, rule) in p.progression) {
            if (rule is Rule.Custom && rule.applyAt == CustomApplyAt.CYCLE_END) { customPeriodEnd(key, rule, m); continue }
            if (rule !is Rule.Cycle) continue
            val tm = m.tm[key] ?: continue
            val missed = (m.failStreak[key] ?: 0) > 0
            m.tm[key] = if (missed) m.deload(key, tm, rule.deloadPercent) else m.inc(key, tm, rule.incrementKg)
            m.failStreak[key] = 0
        }
    }

    // ------------------------------------------------------------ CUSTOM 규칙 (v1.2 edit.md 1절·9.5)

    private fun judgeCustom(
        key: String, rule: Rule.Custom, xs: List<XEx>, settings: EngineSettings, m: M,
        dayKey: String, repsOf: (XEx, Int) -> Int, weights: Map<String, Double>, firstWeight: (String, List<XEx>) -> Double?,
        rirRecorded: Map<String, Double> = emptyMap(),
    ) {
        val judged = xs.flatMap { x -> x.sets.indices.filter { !x.sets[it].warmup && !x.sets[it].excluded }.map { x to it } }
        if (judged.isEmpty()) return
        val stateMap = if (rule.target == CustomTarget.TM) m.tm else m.working
        if (stateMap[key] == null) {
            if (rule.target == CustomTarget.TM) return
            // 시작 무게 선택: 첫 회차 최소 무게로 확정(mayStartEmpty 키만)
            stateMap[key] = firstWeight(key, xs) ?: return
        }
        val failureWhen = rule.failure?.whenCond
        var amount = 0.0
        val success: Boolean = when (rule.success.whenCond) {
            SuccessWhen.ALL_SETS -> judged.all { (x, si) -> repsOf(x, si) >= x.sets[si].reps }
            SuccessWhen.RANGE_TOP -> judged.all { (x, si) -> repsOf(x, si) >= (x.sets[si].repsMax ?: x.sets[si].reps) }
            SuccessWhen.AMRAP_REPS -> {
                val x = xs.first()
                val idx = amrapIndex(x)
                amount = if (idx < 0 || idx >= x.sets.size) 0.0 else {
                    val reps = repsOf(x, idx)
                    rule.steps.orEmpty().filter { reps >= it.minReps && (it.maxReps == null || reps <= it.maxReps) }
                        .maxByOrNull { it.minReps }?.amount ?: 0.0
                }
                amount > 0.0
            }
        }
        var e1rm: Double? = null
        // requireRir: RIR 을 기록한 세트는 RIR >= 목표 rir. 목표가 없거나 RIR 을 안 적은 세트는 조건 없음(횟수로만 판정)
        val rirOk = !rule.success.requireRir || judged.all { (x, si) ->
            val target = x.sets[si].rir
            val got = rirRecorded["$dayKey.${x.index}.$si"]
            target == null || got == null || got + 1e-9 >= target
        }
        var effectiveSuccess = success && rirOk
        if (rule.success.method == SuccessMethod.E1RM) {
            e1rm = judged.mapNotNull { (x, si) ->
                val w = weights["$dayKey.${x.index}.$si"] ?: x.sets[si].weight
                estimateOneRm(settings.e1rmFormula, w, repsOf(x, si))
            }.maxOrNull()
            if (e1rm == null) effectiveSuccess = false
        }
        val fail = when {
            failureWhen == FailureWhen.AMRAP_BELOW -> {
                val x = xs.first()
                val idx = amrapIndex(x)
                idx >= 0 && idx < x.sets.size && repsOf(x, idx) < x.sets[idx].reps
            }
            failureWhen == FailureWhen.ANY_SET || (failureWhen == null && rule.success.whenCond != SuccessWhen.AMRAP_REPS) ->
                judged.any { (x, si) -> repsOf(x, si) < x.sets[si].reps }
            else -> false
        }
        val result = if (fail) "FAIL" else if (effectiveSuccess) "SUCCESS" else "HOLD"
        if (rule.applyAt == CustomApplyAt.SESSION) {
            if (rule.success.whenCond == SuccessWhen.AMRAP_REPS) {
                if (result == "SUCCESS") m.pending[key] = r2((m.pending[key] ?: 0.0) + amount) else m.pending.remove(key)
            }
            customApplyResult(key, rule, result, e1rm, m)
        } else {
            if (rule.success.whenCond == SuccessWhen.AMRAP_REPS) m.pending[key] = r2((m.pending[key] ?: 0.0) + amount)
            val prev = m.periodResult[key]
            m.periodResult[key] = when {
                prev == "FAIL" || result == "FAIL" -> "FAIL"
                prev == "SUCCESS" || result == "SUCCESS" -> "SUCCESS"
                else -> "HOLD"
            }
        }
    }

    /** 결과 하나(회차 또는 기간)를 연속 횟수에 반영하고, 임계에 닿으면 값을 바꾼다 */
    private fun customApplyResult(key: String, rule: Rule.Custom, result: String, e1rm: Double?, m: M) {
        val map = if (rule.target == CustomTarget.TM) m.tm else m.working
        val cur = map[key] ?: return
        when (result) {
            "SUCCESS" -> {
                m.failStreak[key] = 0
                val n = (m.successStreak[key] ?: 0) + 1
                if (n >= rule.success.afterConsecutive) {
                    m.successStreak[key] = 0
                    map[key] = when (rule.success.method) {
                        SuccessMethod.ADD_KG ->
                            if (rule.success.whenCond == SuccessWhen.AMRAP_REPS) m.inc(key, cur, m.pending.remove(key) ?: 0.0)
                            else m.inc(key, cur, rule.success.amount, rule.success.stepUp)
                        SuccessMethod.ADD_PERCENT -> r2(if (key in m.assisted) cur * (1 - rule.success.amount) else cur * (1 + rule.success.amount))
                        // 보조 종목은 e1rm 을 쓰지 않는다(1RM 제외, precision-stage3.md 1-2)
                        SuccessMethod.E1RM -> if (key in m.assisted) cur else e1rm?.let { r2(it * rule.success.amount) }?.takeIf { it > cur } ?: cur
                    }
                } else m.successStreak[key] = n
            }
            "FAIL" -> {
                m.successStreak[key] = 0
                val f = rule.failure
                val n = (m.failStreak[key] ?: 0) + 1
                if (f != null && n >= f.afterConsecutive) {
                    m.failStreak[key] = 0
                    val a = key in m.assisted
                    map[key] = when (f.method) {
                        FailureMethod.MULTIPLY -> r2(if (a) cur * (2.0 - f.amount) else cur * f.amount)
                        FailureMethod.SUBTRACT_KG -> r2(if (a) cur + f.amount else cur - f.amount)
                        FailureMethod.NONE -> cur
                    }
                } else m.failStreak[key] = n
            }
            else -> {
                m.successStreak[key] = 0
                m.failStreak[key] = 0
            }
        }
    }

    /** WEEK_END·CYCLE_END: 기간 안에 모은 결과로 한 번 판정한다. 기간 안에 그 키 회차가 없으면 아무 변화 없음 */
    private fun customPeriodEnd(key: String, rule: Rule.Custom, m: M) {
        val result = m.periodResult.remove(key) ?: return
        if (rule.success.whenCond == SuccessWhen.AMRAP_REPS) {
            // amount 는 기간 결과와 관계없이 더해 기간 끝에 반영하고, 실패 연속만 기간 결과로 센다
            val map = if (rule.target == CustomTarget.TM) m.tm else m.working
            val cur = map[key]
            val add = m.pending.remove(key) ?: 0.0
            if (cur != null) map[key] = m.inc(key, cur, add)
            customApplyResult(key, rule, if (result == "FAIL") "FAIL" else "HOLD", null, m)
        } else {
            customApplyResult(key, rule, result, null, m)
        }
    }


    // ------------------------------------------------------------ 1RM·반올림

    override fun estimateOneRm(formula: E1rmFormula, weightKg: Double?, reps: Int?): Double? {
        if (weightKg == null || reps == null || weightKg <= 0.0 || reps !in 1..10) return null
        val v = when (formula) {
            E1rmFormula.EPLEY -> if (reps == 1) weightKg else weightKg * (1 + reps / 30.0)
            E1rmFormula.BRZYCKI -> weightKg * 36.0 / (37 - reps)
            E1rmFormula.LOMBARDI -> weightKg * reps.toDouble().pow(0.10)
        }
        return r2(v)
    }

    override fun roundWeight(kg: Double, roundingKg: Double, barKg: Double?, barbell: Boolean): Double {
        val x = BigDecimal(kg.toString()).setScale(6, RoundingMode.HALF_UP)
        val step = BigDecimal(roundingKg.toString())
        // 가장 가까운 배수, 동률은 내림(양수에서 HALF_DOWN)
        val q = x.divide(step, 12, RoundingMode.HALF_UP).setScale(0, RoundingMode.HALF_DOWN)
        var result = q.multiply(step).toDouble()
        if (barbell && barKg != null && result < barKg) result = barKg
        return result
    }

    /** 위로 올림 반올림(보조 종목). step 의 배수 중 raw 이상 가장 작은 값. LB 종목은 lb 격자 */
    internal fun roundWeightCeil(kg: Double, roundingKg: Double, barKg: Double?, barbell: Boolean, unit: WeightUnit = WeightUnit.KG): Double {
        var result = if (unit == WeightUnit.LB) {
            val lb = BigDecimal(WeightUnits.toLb(kg)).setScale(6, RoundingMode.HALF_UP)
            val stepLb = BigDecimal(WeightUnits.toLb(roundingKg)).setScale(6, RoundingMode.HALF_UP)
            val q = lb.divide(stepLb, 12, RoundingMode.HALF_UP).setScale(0, RoundingMode.CEILING)
            BigDecimal(WeightUnits.toKg(q.multiply(stepLb).toDouble())).setScale(2, RoundingMode.HALF_UP).toDouble()
        } else {
            val x = BigDecimal(kg.toString()).setScale(6, RoundingMode.HALF_UP)
            val step = BigDecimal(roundingKg.toString())
            x.divide(step, 12, RoundingMode.HALF_UP).setScale(0, RoundingMode.CEILING).multiply(step).toDouble()
        }
        if (barbell && barKg != null && result < barKg) result = barKg
        return result
    }

    private fun r2(x: Double): Double = BigDecimal(x.toString()).setScale(2, RoundingMode.HALF_UP).toDouble()
}
