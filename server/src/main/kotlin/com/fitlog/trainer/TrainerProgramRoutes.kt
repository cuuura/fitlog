package com.fitlog.trainer

import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.ChangeSeq
import com.fitlog.core.ErrorCode
import com.fitlog.core.Exercises
import com.fitlog.core.Ids
import com.fitlog.core.Programs
import com.fitlog.core.Times
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.engine.ProgramDefinition
import com.fitlog.program.catalog.ExerciseIndex
import com.fitlog.program.history.ChangeActor
import com.fitlog.program.history.writeProgram
import com.fitlog.program.instance.DayOrderRequest
import com.fitlog.program.instance.PatchInstance
import com.fitlog.program.instance.ReplaceDefinition
import com.fitlog.program.instance.StartInstance
import com.fitlog.program.instance.SwapLift
import com.fitlog.program.instance.patchInstance
import com.fitlog.program.instance.planMoveRoutes
import com.fitlog.program.instance.putDayOrder
import com.fitlog.program.instance.replaceInstanceDefinition
import com.fitlog.program.instance.startInstance
import com.fitlog.program.instance.swapInstanceLift
import com.fitlog.program.schema.ExerciseResolver
import com.fitlog.program.schema.ProgramValidator
import com.fitlog.program.schema.ResolveResult
import com.fitlog.program.schema.orThrow
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.patch
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.util.UUID

/**
 * 프로그램 정의를 회원 계정 기준으로 검증한다(기존 프로그램 검증기 그대로). 종목은 기본 종목·회원 종목만 참조할 수 있고,
 * 트레이너 개인 종목을 참조하면 회원 계정에 같은 이름 종목을 만들어(이미 있으면 그것을 써서) id 를 바꿔 넣는다.
 * 호출자는 lockUser(memberId) 를 먼저 호출한 트랜잭션 안에서 부른다.
 */
internal fun Transaction.validateForMember(trainerId: UUID, memberId: UUID, definition: JsonElement): ProgramDefinition {
    val memberIndex = ExerciseIndex.loadInTx(memberId)
    val trainerIndex = ExerciseIndex.loadInTx(trainerId)
    // 트레이너 종목 id -> 회원 쪽 종목 id, 새로 만들어야 하는 것만 따로
    val mapped = LinkedHashMap<String, UUID>()
    val toCreate = LinkedHashMap<String, UUID>()
    val resolver: ExerciseResolver = resolver@{ ref ->
        val own = memberIndex.resolve(ref)
        if (own is ResolveResult.Found) return@resolver own
        val t = trainerIndex.resolve(ref) as? ResolveResult.Found ?: return@resolver own
        val row = trainerIndex.rows.firstOrNull { it.id == t.exerciseId }
        if (row == null || row.ownerId != trainerId) return@resolver own
        val newId = mapped.getOrPut(row.id) {
            val key = ProgramValidator.normalizeName(row.nameKo)
            val same = memberIndex.rows.firstOrNull { it.ownerId == memberId && ProgramValidator.normalizeName(it.nameKo) == key }
            if (same != null) UUID.fromString(same.id) else Ids.newId().also { toCreate[row.id] = it }
        }
        ResolveResult.Found(newId.toString())
    }
    val def = ProgramValidator.validate(definition, resolver).orThrow()
    val now = Times.now()
    for ((trainerExerciseId, newId) in toCreate) {
        val src = Exercises.selectAll().where { Exercises.id eq UUID.fromString(trainerExerciseId) }.single()
        Exercises.insert {
            it[id] = newId
            it[ownerId] = memberId
            it[nameKo] = src[Exercises.nameKo]
            it[nameEn] = src[Exercises.nameEn]
            it[type] = src[Exercises.type]
            it[primaryMuscle] = src[Exercises.primaryMuscle]
            it[secondaryMuscles] = src[Exercises.secondaryMuscles]
            it[equipment] = src[Exercises.equipment]
            it[createdAt] = now
            it[updatedAt] = now
            it[serverSeq] = ChangeSeq.next // 회원 기기가 pull 로 새 종목을 받는다
        }
    }
    return def
}

/** program-history.md 0절: 트레이너 변경 주체(label = 표시 이름, 없으면 id) */
internal fun Transaction.trainerActor(trainerId: UUID): ChangeActor =
    ChangeActor.trainer(assignedByOf(trainerId)?.displayName ?: trainerId.toString())

/** contracts/v2.0/trainer.md 3.4. authenticate 블록 안에서 /v1 아래에 등록한다 */
fun Route.trainerProgramRoutes(config: AppConfig) {
    post("/trainer/members/{m}/programs") {
        val ctx = call.trainerCtx()
        val obj = call.receive<JsonElement>() as? JsonObject ?: validation("body must be an object")
        for (k in obj.keys) if (k != "definition" && k != "sourceProgramId") validation("unknown property '$k'", k)
        val sourceId = obj["sourceProgramId"]?.let {
            val p = it as? JsonPrimitive
            if (p == null || !p.isString) validation("sourceProgramId must be a UUID string", "sourceProgramId")
            Ids.parse(p.content, "sourceProgramId")
        }
        if (sourceId == null && obj["definition"] == null) validation("definition or sourceProgramId is required", "definition")
        if (sourceId != null && obj["definition"] != null) validation("send only one of definition and sourceProgramId", "definition")
        val programId = dbQuery {
            lockUser(ctx.memberId)
            val defEl: JsonElement = if (sourceId != null) {
                // 트레이너 본인 프로그램이나 기본 템플릿만 복사할 수 있다
                val src = Programs.selectAll().where {
                    (Programs.id eq sourceId) and Programs.deletedAt.isNull() and (Programs.ownerId.isNull() or (Programs.ownerId eq ctx.trainerId))
                }.singleOrNull() ?: notFound("program not found")
                AppJson.parseToJsonElement(src[Programs.definition])
            } else obj.getValue("definition")
            val def = validateForMember(ctx.trainerId, ctx.memberId, defEl)
            val id = Ids.newId()
            val now = Times.now()
            writeProgram(
                id, ctx.memberId, def.name, AppJson.encodeToString(def), trainerActor(ctx.trainerId),
                onInsert = {
                    // program.source CHECK 에 TRAINER 가 없어(V19 는 그대로) USER 로 두고 assigned_by 로 구분한다
                    it[Programs.sourceCol] = "USER"
                    it[Programs.assignedBy] = ctx.trainerId
                    it[Programs.createdAt] = now
                    it[Programs.updatedAt] = now
                },
            )
            id
        }
        call.respond(HttpStatusCode.Created, CreateMemberProgramResponse(programId))
    }

    put("/trainer/members/{m}/programs/{programId}") {
        val ctx = call.trainerCtx()
        val programId = Ids.parse(call.parameters["programId"], "programId")
        val obj = call.receive<JsonElement>() as? JsonObject ?: validation("body must be an object")
        for (k in obj.keys) if (k != "definition") validation("unknown property '$k'", k)
        val defEl = obj["definition"] ?: validation("definition is required", "definition")
        dbQuery {
            requireAssignedProgram(ctx.trainerId, ctx.memberId, programId)
            lockUser(ctx.memberId)
            val def = validateForMember(ctx.trainerId, ctx.memberId, defEl)
            writeProgram(
                programId, ctx.memberId, def.name, AppJson.encodeToString(def), trainerActor(ctx.trainerId),
                onUpdate = { it[Programs.updatedAt] = Times.now() },
            )
        }
        call.respond(CreateMemberProgramResponse(programId))
    }

    post("/trainer/members/{m}/program-instances") {
        val ctx = call.trainerCtx()
        val body = call.receive<StartInstance>()
        val out = dbQuery {
            // 기본 템플릿이거나 내가 배정한 프로그램만 시작할 수 있다(회원이 직접 만든 프로그램은 건드리지 않는다)
            val program = Programs.selectAll().where { (Programs.id eq body.programId) and Programs.deletedAt.isNull() }.singleOrNull()
            if (program != null && program[Programs.ownerId] == ctx.memberId && program[Programs.assignedBy] != ctx.trainerId) {
                throw ApiException(ErrorCode.NOT_ASSIGNED_BY_YOU, "program was not assigned by you")
            }
            startInstance(config.engine, ctx.memberId, body, assignedBy = ctx.trainerId, actor = trainerActor(ctx.trainerId))
        }
        call.respond(HttpStatusCode.Created, out)
    }

    // 기존 인스턴스 편집 경로를 트레이너 접두사로 그대로 노출(내가 배정한 인스턴스만)
    route("/trainer/members/{m}/program-instances/{id}") {
        patch {
            val ctx = call.trainerCtx()
            val id = Ids.parse(call.parameters["id"])
            val body = call.receive<PatchInstance>()
            call.respond(dbQuery {
                requireAssignedInstance(ctx.trainerId, ctx.memberId, id)
                patchInstance(config.engine, ctx.memberId, id, body, trainerActor(ctx.trainerId))
            })
        }

        put("/definition") {
            val ctx = call.trainerCtx()
            val id = Ids.parse(call.parameters["id"])
            val body = call.receive<ReplaceDefinition>()
            call.respond(dbQuery {
                requireAssignedInstance(ctx.trainerId, ctx.memberId, id)
                lockUser(ctx.memberId)
                val def = validateForMember(ctx.trainerId, ctx.memberId, body.definition)
                replaceInstanceDefinition(config.engine, ctx.memberId, id, def, body.tm, body.working, body.e1rm, actor = trainerActor(ctx.trainerId))
            })
        }

        post("/swap") {
            val ctx = call.trainerCtx()
            val id = Ids.parse(call.parameters["id"])
            val body = call.receive<SwapLift>()
            call.respond(dbQuery {
                requireAssignedInstance(ctx.trainerId, ctx.memberId, id)
                swapInstanceLift(config.engine, ctx.memberId, id, body, trainerActor(ctx.trainerId))
            })
        }

        put("/day-order") {
            val ctx = call.trainerCtx()
            val id = Ids.parse(call.parameters["id"])
            val body = call.receive<DayOrderRequest>()
            call.respond(dbQuery {
                requireAssignedInstance(ctx.trainerId, ctx.memberId, id)
                putDayOrder(ctx.memberId, id, body)
            })
        }

        // 회차 날짜 옮기기: 기존 라우트를 그대로 쓰되 대상 사용자를 회원으로 바꾼다
        planMoveRoutes(config) {
            val trainerId = userId
            val memberId = Ids.parse(parameters["m"], "memberId")
            val id = Ids.parse(parameters["id"])
            dbQuery {
                requireTrainer(trainerId)
                requireLink(trainerId, memberId)
                requireAssignedInstance(trainerId, memberId, id)
            }
            memberId
        }
    }
}
