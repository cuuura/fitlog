package com.fitlog.exercise

import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.ErrorCode
import com.fitlog.core.ExerciseMerges
import com.fitlog.core.Ids
import com.fitlog.core.Times
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.userId
import com.fitlog.core.validation
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.update

/** contracts/v1.2/gym-machine-stage5-merge.md 4절 */
fun Route.exerciseMergeRoutes(@Suppress("UNUSED_PARAMETER") config: AppConfig) {
    post("/exercises/{fromId}/merge/preview") {
        val uid = call.userId
        val fromId = Ids.parse(call.parameters["fromId"], "fromId")
        val body = call.receive<MergeBody>()
        call.respond(previewMerge(uid, fromId, body.intoExerciseId, body.machine?.toSpec()))
    }

    post("/exercises/{fromId}/merge") {
        val uid = call.userId
        val fromId = Ids.parse(call.parameters["fromId"], "fromId")
        val body = call.receive<MergeBody>()
        val spec = body.machine?.toSpec()
        val dto = dbQuery {
            val id = doMerge(uid, fromId, body.intoExerciseId, spec, "APP")
            mergeDtos(listOf(ownMerge(uid, id))).single()
        }
        call.respond(dto)
    }

    get("/exercise-merges") {
        val uid = call.userId
        val status = call.request.queryParameters["status"]?.also {
            if (it !in MERGE_STATUSES) validation("status must be one of $MERGE_STATUSES", "status")
        }
        call.respond(dbQuery { lockUser(uid); listMerges(uid, status) })
    }

    post("/exercise-merges/{id}/undo") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val dto = dbQuery {
            lockUser(uid)
            val row = ownMerge(uid, id)
            if (row[ExerciseMerges.status] != "DONE") throw ApiException(ErrorCode.CONFLICT, "merge is not in DONE status (${row[ExerciseMerges.status]})")
            val until = row[ExerciseMerges.undoUntil]
            if (until == null || Times.now().isAfter(until)) throw ApiException(ErrorCode.GONE, "the 30-day undo period has passed")
            val skipped = doUndo(uid, row)
            mergeDtos(listOf(ownMerge(uid, id)), mapOf(id to skipped)).single()
        }
        call.respond(dto)
    }

    post("/exercise-merges/{id}/approve") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val dto = dbQuery {
            lockUser(uid)
            expirePendingMerges(uid)
            val row = ownMerge(uid, id)
            when (row[ExerciseMerges.status]) {
                "PENDING" -> {}
                "EXPIRED" -> throw ApiException(ErrorCode.GONE, "merge request has expired")
                else -> throw ApiException(ErrorCode.CONFLICT, "merge request is already decided")
            }
            approveMerge(uid, row)
            mergeDtos(listOf(ownMerge(uid, id))).single()
        }
        call.respond(dto)
    }

    post("/exercise-merges/{id}/reject") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val dto = dbQuery {
            lockUser(uid)
            expirePendingMerges(uid)
            val row = ownMerge(uid, id)
            when (row[ExerciseMerges.status]) {
                "PENDING" -> {}
                "EXPIRED" -> throw ApiException(ErrorCode.GONE, "merge request has expired")
                else -> throw ApiException(ErrorCode.CONFLICT, "merge request is already decided")
            }
            ExerciseMerges.update({ ExerciseMerges.id eq id }) { it[status] = "REJECTED"; it[decidedAt] = Times.now() }
            mergeDtos(listOf(ownMerge(uid, id))).single()
        }
        call.respond(dto)
    }
}
