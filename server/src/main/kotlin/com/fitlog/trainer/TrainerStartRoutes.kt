package com.fitlog.trainer

import com.fitlog.core.AppConfig
import com.fitlog.core.Ids
import com.fitlog.core.dbQuery
import com.fitlog.core.validation
import com.fitlog.program.catalog.ExerciseIndex
import com.fitlog.program.catalog.Program
import com.fitlog.program.catalog.visibleProgramView
import com.fitlog.program.instance.PreviewRequest
import com.fitlog.program.instance.accessories
import com.fitlog.program.instance.computeFatigue
import com.fitlog.program.instance.ownInstance
import com.fitlog.program.instance.parseReadinessQuery
import com.fitlog.program.instance.previewStart
import com.fitlog.program.instance.slotCandidatesFor
import com.fitlog.program.schema.ExerciseResolver
import com.fitlog.program.schema.ProgramValidator
import com.fitlog.program.schema.ResolveResult
import com.fitlog.program.schema.orThrow
import com.fitlog.recommend.accessoryRecommendations
import com.fitlog.records.programSuggestions
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import kotlinx.serialization.json.JsonElement

/**
 * contracts/v2.0/trainer.md 3.6: 시작 화면용 회원 기준 조회. 전부 읽기·계산이며 아무것도 저장하지 않는다.
 * 기존 로직을 userId = memberId 로 그대로 부른다(제안 시작 무게가 트레이너가 아니라 회원의 1RM 에서 나오게).
 * 프로그램 원본은 기본 템플릿·회원 소유에 더해 트레이너 본인 프로그램(sourceProgramId 배정 전 원본)도 읽을 수 있다.
 */
fun Route.trainerStartRoutes(config: AppConfig) {
    get("/trainer/members/{m}/programs/{id}") {
        val ctx = call.trainerCtx()
        val id = Ids.parse(call.parameters["id"])
        call.respond(dbQuery { visibleProgramView(ctx.memberId, id, ctx.trainerId) })
    }

    // 에디터의 검증: 회원 종목을 먼저, 없으면 트레이너 개인 종목도 인정(배정 때 회원 쪽으로 옮겨진다). 저장하지 않는다
    post("/trainer/members/{m}/programs/validate") {
        val ctx = call.trainerCtx()
        val body: JsonElement = call.receive()
        val def = dbQuery {
            val memberIndex = ExerciseIndex.loadInTx(ctx.memberId)
            val trainerIndex = ExerciseIndex.loadInTx(ctx.trainerId)
            val resolver: ExerciseResolver = resolver@{ ref ->
                val own = memberIndex.resolve(ref)
                if (own is ResolveResult.Found) return@resolver own
                val t = trainerIndex.resolve(ref) as? ResolveResult.Found ?: return@resolver own
                if (trainerIndex.rows.firstOrNull { it.id == t.exerciseId }?.ownerId == ctx.trainerId) t else own
            }
            ProgramValidator.validate(body, resolver).orThrow()
        }
        call.respond(
            Program(
                id = null, name = def.name, description = def.description, category = def.category, level = def.level, family = def.family,
                variantLabel = def.variantLabel, aka = def.aka, rules = def.rules, builtIn = false,
                dayCount = def.days.size, source = "USER", definition = def,
            ),
        )
    }

    get("/trainer/members/{m}/programs/{id}/suggest") {
        val ctx = call.trainerCtx()
        val id = Ids.parse(call.parameters["id"])
        call.respond(dbQuery { programSuggestions(ctx.memberId, id, ctx.trainerId) })
    }

    post("/trainer/members/{m}/programs/{id}/preview") {
        val ctx = call.trainerCtx()
        val id = Ids.parse(call.parameters["id"])
        val body = call.receive<PreviewRequest>()
        call.respond(dbQuery { previewStart(config.engine, ctx.memberId, id, body, ctx.trainerId) })
    }

    get("/trainer/members/{m}/program-instances/{id}/accessories") {
        val ctx = call.trainerCtx()
        val id = Ids.parse(call.parameters["id"])
        call.respond(dbQuery { ownInstance(ctx.memberId, id); accessories(id) })
    }

    get("/trainer/members/{m}/program-instances/{id}/fatigue") {
        val ctx = call.trainerCtx()
        val id = Ids.parse(call.parameters["id"])
        val q = call.request.queryParameters
        val readiness = parseReadinessQuery(q["sleep"], q["energy"], q["soreness"])
        call.respond(dbQuery { computeFatigue(ctx.memberId, id, readiness) })
    }

    get("/trainer/members/{m}/program-instances/{id}/slot-candidates") {
        val ctx = call.trainerCtx()
        val id = Ids.parse(call.parameters["id"])
        val locationId = call.request.queryParameters["locationId"]?.let { Ids.parse(it, "locationId") }
        call.respond(dbQuery { slotCandidatesFor(ctx.memberId, id, call.request.queryParameters["liftKey"], locationId) })
    }

    // 앱 경로 규칙(forMember)은 /v1/recommendations 를 바꾸지 않으므로, 회원 기준이 필요하면 이 경로를 직접 부른다
    get("/trainer/members/{m}/recommendations/accessories") {
        val ctx = call.trainerCtx()
        val q = call.request.queryParameters
        val instanceId = q["instanceId"]?.let { Ids.parse(it, "instanceId") }
        val locationId = q["locationId"]?.let { Ids.parse(it, "locationId") }
        val limit = q["limit"]?.let { it.trim().toIntOrNull() ?: validation("limit must be an integer", "limit") }
        call.respond(dbQuery { accessoryRecommendations(ctx.memberId, instanceId, locationId, limit) })
    }
}
