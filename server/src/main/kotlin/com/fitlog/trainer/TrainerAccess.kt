package com.fitlog.trainer

import com.fitlog.core.ApiException
import com.fitlog.core.AppUsers
import com.fitlog.core.ErrorCode
import com.fitlog.core.Ids
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.core.TrainerLinks
import com.fitlog.core.dbQuery
import com.fitlog.core.notFound
import com.fitlog.core.userId
import io.ktor.server.application.ApplicationCall
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

/*
 * 트레이너 접근 규칙(contracts/v2.0/trainer.md 2절). 트레이너 경로의 권한 판단은 전부 이 파일을 거친다.
 */

/** 트레이너 기능을 켜지 않았으면 403 TRAINER_DISABLED */
internal fun Transaction.requireTrainer(uid: UUID) {
    val enabled = AppUsers.selectAll().where { AppUsers.id eq uid }.singleOrNull()?.get(AppUsers.trainerEnabled) ?: false
    if (!enabled) throw ApiException(ErrorCode.TRAINER_DISABLED, "trainer mode is not enabled")
}

/**
 * 트레이너-회원 ACTIVE 연결. 없으면(남의 회원·연결 끝남·비활성 회원 포함) 404 MEMBER_NOT_FOUND —
 * 남의 회원이 존재하는지 알 수 없게 한다.
 */
internal fun Transaction.requireLink(trainerId: UUID, memberId: UUID): ResultRow {
    val link = TrainerLinks.selectAll().where {
        (TrainerLinks.trainerId eq trainerId) and (TrainerLinks.memberId eq memberId) and (TrainerLinks.status eq "ACTIVE")
    }.singleOrNull()
    val memberOk = link != null &&
        AppUsers.selectAll().where { (AppUsers.id eq memberId) and AppUsers.disabledAt.isNull() }.any()
    if (link == null || !memberOk) throw ApiException(ErrorCode.MEMBER_NOT_FOUND, "member not found")
    return link
}

/** 신체 수치는 회원이 공유를 껐으면(share_body=false) 403 BODY_NOT_SHARED */
internal fun requireBodyShared(link: ResultRow) {
    if (!link[TrainerLinks.shareBody]) throw ApiException(ErrorCode.BODY_NOT_SHARED, "member does not share body measurements")
}

/** 회원 프로그램을 쓰려면 assigned_by = 트레이너여야 한다. 없는 프로그램은 404, 남이 배정했거나 회원 것이면 403 NOT_ASSIGNED_BY_YOU */
internal fun Transaction.requireAssignedProgram(trainerId: UUID, memberId: UUID, programId: UUID): ResultRow {
    val row = Programs.selectAll().where {
        (Programs.id eq programId) and (Programs.ownerId eq memberId) and Programs.deletedAt.isNull()
    }.singleOrNull() ?: notFound("program not found")
    if (row[Programs.assignedBy] != trainerId) throw ApiException(ErrorCode.NOT_ASSIGNED_BY_YOU, "program was not assigned by you")
    return row
}

/** 인스턴스 쓰기 규칙: 위와 같다(assigned_by = 트레이너) */
internal fun Transaction.requireAssignedInstance(trainerId: UUID, memberId: UUID, instanceId: UUID): ResultRow {
    val row = ProgramInstances.selectAll().where {
        (ProgramInstances.id eq instanceId) and (ProgramInstances.userId eq memberId) and ProgramInstances.deletedAt.isNull()
    }.singleOrNull() ?: notFound("program instance not found")
    if (row[ProgramInstances.assignedBy] != trainerId) {
        throw ApiException(ErrorCode.NOT_ASSIGNED_BY_YOU, "program instance was not assigned by you")
    }
    return row
}

/** 트레이너 경로 한 요청의 주체: 요청한 트레이너, 대상 회원, 연결 행 */
internal class TrainerCtx(val trainerId: UUID, val memberId: UUID, val link: ResultRow) {
    val shareBody: Boolean get() = link[TrainerLinks.shareBody]
}

/** `{m}` 경로 매개변수를 읽어 requireTrainer + requireLink 를 통과시킨다 */
internal suspend fun ApplicationCall.trainerCtx(): TrainerCtx {
    val trainerId = userId
    val memberId = Ids.parse(parameters["m"], "memberId")
    return dbQuery {
        requireTrainer(trainerId)
        TrainerCtx(trainerId, memberId, requireLink(trainerId, memberId))
    }
}
