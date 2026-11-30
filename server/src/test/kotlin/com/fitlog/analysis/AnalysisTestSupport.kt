package com.fitlog.analysis

import com.fitlog.core.BodyMeasurements
import com.fitlog.core.ChangeSeq
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.SessionExercises
import com.fitlog.core.Times
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsText
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.transactions.transaction
import java.math.BigDecimal
import java.time.Instant
import java.util.UUID

/** 분석 테스트 공용 시드 도구 (owner=null 종목은 만들지 않는다) */

class ASetSeed(
    val weight: String? = null,
    val added: String? = null,
    val reps: Int? = null,
    val duration: Int? = null,
    val warmup: Boolean = false,
    val completed: Boolean = true,
    val deleted: Boolean = false,
    val setType: String = "NORMAL",
)

class AExSeed(val exerciseId: UUID, val sets: List<ASetSeed>)

fun w(weight: String, reps: Int) = ASetSeed(weight = weight, reps = reps)

fun seedExercise(
    owner: UUID,
    primary: String,
    secondary: List<String> = emptyList(),
    type: String = "BARBELL",
    equipment: List<String> = emptyList(),
    name: String = "분석 종목 ${Ids.newId().toString().takeLast(8)}",
): UUID {
    val id = Ids.newId()
    transaction {
        Exercises.insert {
            it[Exercises.id] = id
            it[ownerId] = owner
            it[nameKo] = name
            it[Exercises.type] = type
            it[primaryMuscle] = primary
            it[secondaryMuscles] = secondary
            it[Exercises.equipment] = equipment
            it[createdAt] = Times.now()
            it[updatedAt] = Times.now()
            it[serverSeq] = ChangeSeq.next
        }
    }
    return id
}

fun seedSession(
    uid: UUID,
    startedAt: Instant,
    vararg exercises: AExSeed,
    endedAt: Instant? = startedAt.plusSeconds(3600),
    tz: String = "Asia/Seoul",
    deleted: Boolean = false,
): UUID {
    val sid = Ids.newId()
    transaction {
        WorkoutSessions.insert {
            it[id] = sid
            it[userId] = uid
            it[WorkoutSessions.startedAt] = startedAt
            it[WorkoutSessions.endedAt] = endedAt
            it[WorkoutSessions.tz] = tz
            it[sourceCol] = "APP"
            it[createdAt] = Times.now()
            it[updatedAt] = Times.now()
            it[serverSeq] = ChangeSeq.next
            it[deletedAt] = if (deleted) Times.now() else null
        }
        exercises.forEachIndexed { ei, e ->
            val seId = Ids.newId()
            SessionExercises.insert {
                it[id] = seId
                it[sessionId] = sid
                it[exerciseId] = e.exerciseId
                it[position] = ei
                it[updatedAt] = Times.now()
                it[serverSeq] = ChangeSeq.next
            }
            e.sets.forEachIndexed { si, st ->
                WorkoutSets.insert {
                    it[id] = Ids.newId()
                    it[sessionExerciseId] = seId
                    it[position] = si
                    it[isWarmup] = st.warmup
                    it[weightKg] = st.weight?.let(::BigDecimal)
                    it[addedWeightKg] = st.added?.let(::BigDecimal)
                    it[reps] = st.reps
                    it[durationSec] = st.duration
                    it[setType] = st.setType
                    it[completedAt] = if (st.completed) startedAt.plusSeconds(600L + si) else null
                    it[updatedAt] = Times.now()
                    it[serverSeq] = ChangeSeq.next
                    it[deletedAt] = if (st.deleted) Times.now() else null
                }
            }
        }
    }
    return sid
}

fun seedBodyWeight(uid: UUID, at: Instant, kg: String) {
    transaction {
        BodyMeasurements.insert {
            it[id] = Ids.newId()
            it[userId] = uid
            it[measuredAt] = at
            it[weightKg] = BigDecimal(kg)
            it[sourceCol] = "MANUAL"
            it[updatedAt] = Times.now()
            it[serverSeq] = ChangeSeq.next
        }
    }
}

suspend fun HttpResponse.json(): JsonObject = Json.parseToJsonElement(bodyAsText()).jsonObject
suspend fun HttpResponse.jsonList(): JsonArray = Json.parseToJsonElement(bodyAsText()).jsonArray
