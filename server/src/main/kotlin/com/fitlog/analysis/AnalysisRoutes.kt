package com.fitlog.analysis

import com.fitlog.core.AppConfig
import com.fitlog.core.dbQuery
import com.fitlog.core.userId
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.put

/** v1.5 웹 분석 API (contracts/v1.5/analysis.md). 경로는 /v1 아래 상대 경로, 인증·호출 제한은 호출하는 쪽 블록이 건다 */
fun Route.analysisRoutes(config: AppConfig) {
    get("/analysis/dashboard") {
        val uid = call.userId
        val q = call.request.queryParameters
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", DASHBOARD_DEFAULT_WEEKS, DASHBOARD_MIN_WEEKS, DASHBOARD_MAX_WEEKS)
        call.respond(dbQuery { analysisDashboard(analysisCtx(uid, q["tz"]), weeks) })
    }

    get("/analysis/plateau") {
        val uid = call.userId
        val q = call.request.queryParameters
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", PLATEAU_DEFAULT_WEEKS, PLATEAU_MIN_WEEKS, PLATEAU_MAX_WEEKS)
        call.respond(dbQuery { analysisPlateau(analysisCtx(uid, q["tz"]), weeks) })
    }

    get("/analysis/balance") {
        val uid = call.userId
        val q = call.request.queryParameters
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", BALANCE_DEFAULT_WEEKS, 1, BALANCE_MAX_WEEKS)
        call.respond(dbQuery { analysisBalance(analysisCtx(uid, q["tz"]), weeks) })
    }

    get("/analysis/intensity") {
        val uid = call.userId
        val q = call.request.queryParameters
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", INTENSITY_DEFAULT_WEEKS, INTENSITY_MIN_WEEKS, INTENSITY_MAX_WEEKS)
        call.respond(dbQuery {
            val ctx = analysisCtx(uid, q["tz"])
            IntensityResult(intensityWeeks(ctx.sets, ctx.today, weeks, ctx.formula), BUCKET_EDGES.toList())
        })
    }

    get("/analysis/program-review") {
        val uid = call.userId
        val q = call.request.queryParameters
        val limit = checkRange(intQuery(q["limit"], "limit"), "limit", REVIEW_DEFAULT_LIMIT, 1, REVIEW_MAX_LIMIT)
        call.respond(dbQuery { analysisProgramReview(analysisCtx(uid, q["tz"]), limit) })
    }

    get("/analysis/goals") {
        val uid = call.userId
        call.respond(GoalList(dbQuery { loadGoals(uid) }))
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

    get("/analysis/goal-forecast") {
        val uid = call.userId
        val q = call.request.queryParameters
        call.respond(GoalForecasts(dbQuery { goalForecasts(analysisCtx(uid, q["tz"])) }))
    }

    get("/analysis/success-patterns") {
        val uid = call.userId
        val q = call.request.queryParameters
        val weeks = checkRange(intQuery(q["weeks"], "weeks"), "weeks", SUCCESS_DEFAULT_WEEKS, SUCCESS_MIN_WEEKS, SUCCESS_MAX_WEEKS)
        call.respond(dbQuery {
            val ctx = analysisCtx(uid, q["tz"])
            successPatterns(ctx.sets, ctx::nameOf, ctx.today, weeks)
        })
    }

    get("/analysis/muscle-fatigue") {
        val uid = call.userId
        val q = call.request.queryParameters
        call.respond(dbQuery { analysisMuscleFatigue(analysisCtx(uid, q["tz"])) })
    }
}
