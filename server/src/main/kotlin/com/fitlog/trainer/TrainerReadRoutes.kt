@file:UseSerializers(InstantSerializer::class, UUIDSerializer::class)

package com.fitlog.trainer

import com.fitlog.analysis.analysisRead
import com.fitlog.body.BodyMeasurement
import com.fitlog.body.toMeasurement
import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.AppUsers
import com.fitlog.core.BodyMeasurements
import com.fitlog.core.Ids
import com.fitlog.core.InstantSerializer
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.validation
import com.fitlog.program.catalog.ProgramEquipment
import com.fitlog.program.catalog.summary
import com.fitlog.program.instance.PLAN_MAX_COUNT
import com.fitlog.program.instance.instanceView
import com.fitlog.program.instance.ownInstance
import com.fitlog.program.instance.plannedWorkouts
import com.fitlog.program.instance.planBase
import com.fitlog.records.StrengthSummary
import com.fitlog.records.strengthSummary
import com.fitlog.session.Session
import com.fitlog.session.SessionSummary
import com.fitlog.session.listSummaries
import com.fitlog.session.loadSession
import com.fitlog.stats.statsProgress
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import kotlinx.serialization.Serializable
import kotlinx.serialization.UseSerializers
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.encodeToJsonElement
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.greaterEq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.lessEq
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.time.Instant
import java.util.UUID

@Serializable
internal data class MemberOverview(
    val member: MemberRef,
    val shareBody: Boolean,
    /** 회원 `GET /v1/me/strength-summary` 와 같은 모양. shareBody=false 면 체중·체중 배수는 뺀다 */
    val big3: StrengthSummary? = null,
    val latestBody: BodyMeasurement? = null,
    val activePrograms: List<ActiveProgramRef>,
    val recentSessions: List<SessionSummary>,
)

private inline fun <reified T> js(v: T): JsonElement = AppJson.encodeToJsonElement(v)

private fun JsonElement.with(vararg extra: Pair<String, JsonElement>): JsonObject = JsonObject((this as JsonObject) + extra)

private val STATUSES = setOf("ACTIVE", "PAUSED", "FINISHED")

private fun timeQuery(raw: String?, field: String): Instant? = raw?.trim()?.takeIf { it.isNotEmpty() }?.let { Times.parse(it, field) }

/** contracts/v2.0/trainer.md 3.3. 읽기는 기존 서비스를 userId = memberId 로 그대로 부른다(회원 데이터를 복사하지 않는다) */
fun Route.trainerReadRoutes(config: AppConfig) {
    get("/trainer/members/{m}/overview") {
        val ctx = call.trainerCtx()
        val m = ctx.memberId
        val out = dbQuery {
            val member = AppUsers.selectAll().where { AppUsers.id eq m }.single()
            val summary = memberSummaryOf(ctx.trainerId, m)
            val strength = strengthSummary(m).let {
                if (ctx.shareBody) it else it.copy(bodyweightKg = null, bodyweightMultiple = null)
            }
            val latest = if (!ctx.shareBody) null else BodyMeasurements.selectAll().where {
                (BodyMeasurements.userId eq m) and BodyMeasurements.deletedAt.isNull()
            }.orderBy(BodyMeasurements.measuredAt to SortOrder.DESC, BodyMeasurements.id to SortOrder.DESC)
                .limit(1).singleOrNull()?.toMeasurement()
            MemberOverview(
                member = MemberRef(m, member.displayNameOf(), member[AppUsers.email]),
                shareBody = ctx.shareBody, big3 = strength, latestBody = latest,
                activePrograms = summary.activePrograms,
                recentSessions = listSummaries(m, null, 10),
            )
        }
        call.respond(out)
    }

    get("/trainer/members/{m}/sessions") {
        val ctx = call.trainerCtx()
        val q = call.request.queryParameters
        val before = timeQuery(q["before"], "before")
        val from = timeQuery(q["from"], "from")
        val to = timeQuery(q["to"], "to")
        val limit = q["limit"]?.let {
            it.toIntOrNull()?.takeIf { n -> n in 1..100 } ?: validation("limit must be between 1 and 100", "limit")
        } ?: 20
        val out = dbQuery {
            val list = listSummaries(ctx.memberId, before, limit, from, to)
            val counts = feedbackCountBySession(ctx.trainerId, ctx.memberId, list.map { it.id })
            JsonArray(list.map { js(it).with("feedbackCount" to JsonPrimitive(counts[it.id] ?: 0)) })
        }
        call.respond(out)
    }

    get("/trainer/members/{m}/sessions/{sessionId}") {
        val ctx = call.trainerCtx()
        val sid = Ids.parse(call.parameters["sessionId"], "sessionId")
        val out = dbQuery {
            val s: Session = loadSession(ctx.memberId, sid) ?: notFound("session not found")
            js(s).with("feedback" to js(trainerFeedbackFor(ctx.trainerId, ctx.memberId, sid)))
        }
        call.respond(out)
    }

    get("/trainer/members/{m}/body/measurements") {
        val ctx = call.trainerCtx()
        requireBodyShared(ctx.link)
        val q = call.request.queryParameters
        val from = timeQuery(q["from"], "from")
        val to = timeQuery(q["to"], "to")
        val list = dbQuery {
            BodyMeasurements.selectAll().where {
                var c = (BodyMeasurements.userId eq ctx.memberId) and BodyMeasurements.deletedAt.isNull()
                if (from != null) c = c and (BodyMeasurements.measuredAt greaterEq from)
                if (to != null) c = c and (BodyMeasurements.measuredAt lessEq to)
                c
            }.orderBy(BodyMeasurements.measuredAt to SortOrder.DESC, BodyMeasurements.id to SortOrder.DESC)
                .map { it.toMeasurement() }
        }
        call.respond(list)
    }

    get("/trainer/members/{m}/program-instances") {
        val ctx = call.trainerCtx()
        val status = call.request.queryParameters["status"]?.also {
            if (it !in STATUSES) validation("status must be ACTIVE, PAUSED or FINISHED", "status")
        }
        val out = dbQuery {
            lockUser(ctx.memberId)
            ProgramInstances.selectAll().where {
                val base = (ProgramInstances.userId eq ctx.memberId) and ProgramInstances.deletedAt.isNull()
                if (status != null) base and (ProgramInstances.status eq status) else base
            }.orderBy(ProgramInstances.createdAt to SortOrder.DESC, ProgramInstances.id to SortOrder.DESC).toList().map {
                js(instanceView(config.engine, it)).with("assignedByMe" to JsonPrimitive(it[ProgramInstances.assignedBy] == ctx.trainerId))
            }
        }
        call.respond(JsonArray(out))
    }

    get("/trainer/members/{m}/program-instances/{id}") {
        val ctx = call.trainerCtx()
        val id = Ids.parse(call.parameters["id"])
        val out = dbQuery {
            lockUser(ctx.memberId)
            val row = ownInstance(ctx.memberId, id)
            js(instanceView(config.engine, row, withDefinition = true))
                .with("assignedByMe" to JsonPrimitive(row[ProgramInstances.assignedBy] == ctx.trainerId))
        }
        call.respond(out)
    }

    get("/trainer/members/{m}/program-instances/{id}/plan") {
        val ctx = call.trainerCtx()
        val id = Ids.parse(call.parameters["id"])
        val count = call.request.queryParameters["count"]?.let {
            it.toIntOrNull()?.takeIf { n -> n in 1..PLAN_MAX_COUNT } ?: validation("count must be between 1 and $PLAN_MAX_COUNT", "count")
        } ?: 3
        val locationId = call.request.queryParameters["locationId"]?.let { Ids.parse(it, "locationId") }
        val plan = dbQuery {
            lockUser(ctx.memberId)
            val b = planBase(config.engine, ctx.memberId, id)
            plannedWorkouts(config.engine, b.ctx, b.state, count, b.anchor, locationId = locationId)
        }
        call.respond(plan)
    }

    get("/trainer/members/{m}/programs") {
        val ctx = call.trainerCtx()
        val out = dbQuery {
            val rows = Programs.selectAll().where { (Programs.ownerId eq ctx.memberId) and Programs.deletedAt.isNull() }
                .orderBy(Programs.createdAt to SortOrder.DESC, Programs.id to SortOrder.DESC).toList()
            val eq = ProgramEquipment.lookup(this, rows.map { AppJson.decodeFromString(com.fitlog.engine.ProgramDefinition.serializer(), it[Programs.definition]) })
            val assigners = assignedByMap(rows.map { it[Programs.assignedBy] })
            rows.map { js(summary(it, eq, assigners)).with("assignedByMe" to JsonPrimitive(it[Programs.assignedBy] == ctx.trainerId)) }
        }
        call.respond(JsonArray(out))
    }

    get("/trainer/members/{m}/stats/progress") {
        val ctx = call.trainerCtx()
        val q = call.request.queryParameters
        val exerciseId = Ids.parse(q["exerciseId"], "exerciseId")
        val limit = q["limit"]?.let { it.trim().toIntOrNull() ?: validation("limit must be an integer", "limit") }
        call.respond(dbQuery { statsProgress(ctx.memberId, exerciseId, q["from"], q["to"], limit) })
    }

    get("/trainer/members/{m}/analysis/{tool}") {
        val ctx = call.trainerCtx()
        val tool = call.parameters["tool"] ?: notFound("unknown analysis tool")
        val out = analysisRead(ctx.memberId, tool, call.request.queryParameters, includeBody = ctx.shareBody)
        call.respond(out ?: notFound("unknown analysis tool"))
    }
}
