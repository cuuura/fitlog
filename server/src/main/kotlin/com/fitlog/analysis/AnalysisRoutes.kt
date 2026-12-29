package com.fitlog.analysis

import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.dbQuery
import com.fitlog.core.notFound
import com.fitlog.core.userId
import io.ktor.http.HttpStatusCode
import io.ktor.http.Parameters
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.put
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.encodeToJsonElement
import java.util.UUID

private inline fun <reified T> js(v: T): JsonElement = AppJson.encodeToJsonElement(v)

/** 읽기 전용 분석 도구 이름(GET /analysis/{tool}). 트레이너 경로(v2.0)도 같은 함수로 회원 데이터를 읽는다 */
internal val ANALYSIS_READ_TOOLS = listOf(
    "dashboard", "overview", "plateau", "balance", "intensity", "program-review", "goals", "goal-forecast", "success-patterns", "muscle-fatigue",
)

/**
 * [uid] 의 분석 한 가지를 계산해 JSON 으로. 모르는 도구면 null.
 * [includeBody] 가 false 면(회원이 신체 수치 공유를 끔) 체중·체지방과 체중 목표를 내려 주지 않는다
 */
internal suspend fun analysisRead(uid: UUID, tool: String, q: Parameters, includeBody: Boolean = true): JsonElement? = when (tool) {
    "dashboard" -> {
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", DASHBOARD_DEFAULT_WEEKS, DASHBOARD_MIN_WEEKS, DASHBOARD_MAX_WEEKS)
        js(dbQuery { analysisDashboard(analysisCtx(uid, q["tz"]), weeks, includeBody) })
    }
    "overview" -> {
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", DASHBOARD_DEFAULT_WEEKS, DASHBOARD_MIN_WEEKS, DASHBOARD_MAX_WEEKS)
        js(analysisOverview(uid, q["tz"], weeks, includeBody))
    }
    "plateau" -> {
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", PLATEAU_DEFAULT_WEEKS, PLATEAU_MIN_WEEKS, PLATEAU_MAX_WEEKS)
        js(dbQuery { analysisPlateau(analysisCtx(uid, q["tz"]), weeks) })
    }
    "balance" -> {
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", BALANCE_DEFAULT_WEEKS, 1, BALANCE_MAX_WEEKS)
        js(dbQuery { analysisBalance(analysisCtx(uid, q["tz"]), weeks) })
    }
    "intensity" -> {
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", INTENSITY_DEFAULT_WEEKS, INTENSITY_MIN_WEEKS, INTENSITY_MAX_WEEKS)
        js(dbQuery {
            val ctx = analysisCtx(uid, q["tz"])
            IntensityResult(intensityWeeks(ctx.sets, ctx.today, weeks, ctx.formula), BUCKET_EDGES.toList())
        })
    }
    "program-review" -> {
        val limit = checkRange(intQuery(q["limit"], "limit"), "limit", REVIEW_DEFAULT_LIMIT, 1, REVIEW_MAX_LIMIT)
        js(dbQuery { analysisProgramReview(analysisCtx(uid, q["tz"]), limit) })
    }
    "goals" -> js(GoalList(dbQuery { loadGoals(uid, includeBody) }))
    "goal-forecast" -> js(GoalForecasts(dbQuery { goalForecasts(analysisCtx(uid, q["tz"]), includeBody) }))
    "success-patterns" -> {
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", SUCCESS_DEFAULT_WEEKS, SUCCESS_MIN_WEEKS, SUCCESS_MAX_WEEKS)
        js(dbQuery {
            val ctx = analysisCtx(uid, q["tz"])
            successPatterns(ctx.sets, ctx::nameOf, ctx.today, weeks)
        })
    }
    "muscle-fatigue" -> js(dbQuery { analysisMuscleFatigue(analysisCtx(uid, q["tz"])) })
    else -> null
}

/** v1.5 웹 분석 API (contracts/v1.5/analysis.md). 경로는 /v1 아래 상대 경로, 인증·호출 제한은 호출하는 쪽 블록이 건다 */
fun Route.analysisRoutes(config: AppConfig) {
    for (tool in ANALYSIS_READ_TOOLS) {
        get("/analysis/$tool") {
            call.respond(analysisRead(call.userId, tool, call.request.queryParameters) ?: notFound("unknown analysis tool"))
        }
    }

    put("/analysis/goals") {
        val uid = call.userId
        val input = call.receive<GoalInput>()
        call.respond(dbQuery { saveGoal(analysisCtx(uid, null), input) })
    }

    delete("/analysis/goals") {
        val uid = call.userId
        val q = call.request.queryParameters
        dbQuery { deleteGoal(uid, q["type"], q["exerciseId"]) }
        call.respond(HttpStatusCode.NoContent)
    }
}
