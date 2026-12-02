package com.fitlog.program.catalog

import com.fitlog.trainer.assignedByMap
import com.fitlog.trainer.assignedByOf
import com.fitlog.core.ApiException
import com.fitlog.core.AppConfig
import com.fitlog.core.AppJson
import com.fitlog.core.ErrorCode
import com.fitlog.core.Ids
import com.fitlog.core.Programs
import com.fitlog.core.Times
import com.fitlog.core.UUIDSerializer
import com.fitlog.core.dbQuery
import com.fitlog.core.forbidden
import com.fitlog.core.notFound
import com.fitlog.core.userId
import com.fitlog.core.validation
import com.fitlog.core.lockUser
import com.fitlog.engine.ProgramCalculator
import com.fitlog.engine.ProgramDefinition
import com.fitlog.program.history.ApplyTarget
import com.fitlog.program.history.ChangeActor
import com.fitlog.program.history.ProgramUpdateResult
import com.fitlog.program.history.applyProgramUpdate
import com.fitlog.program.history.getProgramRevision
import com.fitlog.program.history.listProgramRevisions
import com.fitlog.program.history.parseApplyTarget
import com.fitlog.program.history.parseExpectedRevision
import com.fitlog.program.history.restoreProgramRevision
import com.fitlog.program.history.toResponse
import com.fitlog.program.history.writeProgram
import io.ktor.server.request.receiveText
import com.fitlog.engine.ProgramEngine
import com.fitlog.engine.ProgramRules
import com.fitlog.program.Durations
import com.fitlog.program.SessionMinutes
import com.fitlog.program.schema.ProgramValidator
import com.fitlog.program.schema.orThrow
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import com.fitlog.core.ProgramInstances
import kotlinx.serialization.json.JsonArray
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.jetbrains.exposed.exceptions.ExposedSQLException
import org.jetbrains.exposed.sql.ResultRow
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.insert
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.util.UUID

/** openapi ProgramSummary */
@Serializable
data class ProgramSummary(
    @Serializable(with = UUIDSerializer::class) val id: UUID,
    val templateKey: String? = null,
    val name: String,
    val description: String? = null,
    val category: String? = null,
    val level: String? = null,
    val family: String? = null,
    val variantLabel: String? = null,
    val aka: List<String>? = null,
    val rules: ProgramRules? = null,
    val builtIn: Boolean,
    val dayCount: Int,
    val source: String,
    @Serializable(with = UUIDSerializer::class) val importBatchId: UUID? = null,
    /** 회당 어림 시간(분) 범위. 계산 실패 시 생략 */
    val sessionMinutes: SessionMinutes? = null,
    /** v1.2 2차: 정의만으로 정해지는 전체 주 수(phases 주 합계 또는 durationWeeks) */
    val totalWeeks: Int? = null,
    val phaseCount: Int? = null,
    /** v1.2 4차: 필요한 기구 코드 합집합(슬롯 제외). 계산 못 하면 생략. contracts/v1.2/templates-filters.md 2절 */
    val equipment: List<String>? = null,
    /** v2.0: 트레이너가 배정한 프로그램이면 그 트레이너 */
    val assignedBy: com.fitlog.trainer.AssignedBy? = null,
)

/** openapi Program. 저장 전 미리보기(validate)에서는 id 가 없다 */
@Serializable
data class Program(
    @Serializable(with = UUIDSerializer::class) val id: UUID? = null,
    val templateKey: String? = null,
    val name: String,
    val description: String? = null,
    val category: String? = null,
    val level: String? = null,
    val family: String? = null,
    val variantLabel: String? = null,
    val aka: List<String>? = null,
    val rules: ProgramRules? = null,
    val builtIn: Boolean,
    val dayCount: Int,
    val source: String,
    val definition: ProgramDefinition,
    @Serializable(with = UUIDSerializer::class) val importBatchId: UUID? = null,
    val sessionMinutes: SessionMinutes? = null,
    val assignedBy: com.fitlog.trainer.AssignedBy? = null,
    /** v1.2 2단계: 정의 버전(저장할 때마다 +1). 저장 전 미리보기(validate)에서는 생략 */
    val revision: Int? = null,
)

private fun decode(text: String): ProgramDefinition = AppJson.decodeFromString(ProgramDefinition.serializer(), text)

internal fun summary(r: ResultRow, equipmentById: Map<String, List<String>>? = null, assigners: Map<UUID, com.fitlog.trainer.AssignedBy> = emptyMap()): ProgramSummary {
    val def = decode(r[Programs.definition])
    return ProgramSummary(
        id = r[Programs.id], templateKey = r[Programs.templateKey], name = r[Programs.name],
        description = def.description, category = def.category, level = def.level, family = def.family,
        variantLabel = def.variantLabel, aka = def.aka, rules = def.rules, builtIn = r[Programs.ownerId] == null,
        dayCount = def.days.size, source = r[Programs.sourceCol], importBatchId = r[Programs.importBatchId],
        sessionMinutes = Durations.sessionMinutes(ProgramEngine, r[Programs.definition]),
        totalWeeks = def.phases?.sumOf { it.weeks } ?: def.durationWeeks, phaseCount = def.phases?.size,
        equipment = equipmentById?.let { ProgramEquipment.of(def, it) },
        assignedBy = r[Programs.assignedBy]?.let { assigners[it] },
    )
}

private fun program(r: ResultRow, assigners: Map<UUID, com.fitlog.trainer.AssignedBy> = emptyMap()): Program {
    val def = decode(r[Programs.definition])
    return Program(
        id = r[Programs.id], templateKey = r[Programs.templateKey], name = r[Programs.name],
        description = def.description, category = def.category, level = def.level, family = def.family,
        variantLabel = def.variantLabel, aka = def.aka, rules = def.rules, builtIn = r[Programs.ownerId] == null,
        dayCount = def.days.size, source = r[Programs.sourceCol], definition = def,
        importBatchId = r[Programs.importBatchId],
        sessionMinutes = Durations.sessionMinutes(ProgramEngine, r[Programs.definition]),
        assignedBy = r[Programs.assignedBy]?.let { assigners[it] },
        revision = r[Programs.revision],
    )
}

/** 프로그램 행 하나의 응답용 변환(assignedBy 이름 조회 포함) */
internal fun Transaction.programView(r: ResultRow): Program = program(r, assignedByMap(listOf(r[Programs.assignedBy])))

/**
 * PUT /v1/programs/{id} 와 MCP update_program 이 같이 쓴다. 내 프로그램만(기본 템플릿 403, 남의 것·없음 404).
 * 저장하면 revision 이 오르고 스냅샷이 남는다(같은 내용이면 그대로). [apply] 가 있으면 같은 트랜잭션에서 진행 중 인스턴스에도 적용한다.
 * [onApplied]: 인스턴스마다 적용 직후(MCP 처방 차단 검사, 던지면 전부 되돌려진다).
 */
suspend fun updateProgram(
    engine: ProgramCalculator, uid: UUID, id: UUID, name: String?, definition: JsonElement,
    actor: ChangeActor = ChangeActor.USER, expectedRevision: Int? = null, apply: ApplyTarget? = null,
    onApplied: (Transaction.(UUID, com.fitlog.program.instance.Instance) -> Unit)? = null,
): ProgramUpdateResult {
    // 권한 확인이 먼저(남의 프로그램에 검증 결과를 흘리지 않는다)
    dbQuery {
        val row = Programs.selectAll().where { (Programs.id eq id) and Programs.deletedAt.isNull() }.firstOrNull()
            ?: notFound("program not found")
        val owner = row[Programs.ownerId]
        if (owner == null) forbidden("built-in templates cannot be edited")
        if (owner != uid) notFound("program not found")
    }
    var defEl = definition
    if (name != null) {
        val defObj = defEl as? JsonObject ?: validation("definition must be an object", "definition")
        defEl = JsonObject(defObj + ("name" to JsonPrimitive(name)))
    }
    val index = ExerciseIndex.load(uid)
    val def = ProgramValidator.validate(defEl, index.resolver).orThrow()
    return dbQuery { applyProgramUpdate(engine, uid, id, def.name, def, actor, expectedRevision, apply, onApplied = onApplied) }
}

/** 템플릿 + uid 소유 프로그램 단건(+extraOwner 소유도). 없으면 404 */
internal fun Transaction.visibleProgramView(uid: UUID, id: UUID, extraOwner: UUID? = null): Program =
    Programs.selectAll().where {
        val own = Programs.ownerId.isNull() or (Programs.ownerId eq uid)
        (Programs.id eq id) and Programs.deletedAt.isNull() and (if (extraOwner == null) own else own or (Programs.ownerId eq extraOwner))
    }.firstOrNull()?.let { programView(it) } ?: notFound("program not found")

/** A1 소유 (v0.2). 경로는 /v1 아래 상대 경로로 등록한다 */
fun Route.programRoutes(config: AppConfig) {
    // 템플릿 시드는 프로세스당 한 번(Application.kt 수정 없이)
    ProgramTemplates.seedOnce()

    get("/programs") {
        val uid = call.userId
        val source = call.request.queryParameters["source"]
        if (source != null && source != "TEMPLATE" && source != "MINE") validation("source must be TEMPLATE or MINE", "source")
        val list = dbQuery {
            val visible = when (source) {
                "TEMPLATE" -> Programs.ownerId.isNull()
                "MINE" -> Programs.ownerId eq uid
                else -> Programs.ownerId.isNull() or (Programs.ownerId eq uid)
            }
            val rows = Programs.selectAll().where { Programs.deletedAt.isNull() and visible }.toList()
            val eq = ProgramEquipment.lookup(this, rows.map { decode(it[Programs.definition]) })
            val assigners = assignedByMap(rows.map { it[Programs.assignedBy] })
            rows.map { summary(it, eq, assigners) }
        }
        // 템플릿은 고정 순서(id 순), 내 것은 뒤
        call.respond(list.sortedWith(compareBy({ !it.builtIn }, { it.id.toString() })))
    }

    post("/programs/validate") {
        val uid = call.userId
        val body: JsonElement = call.receive()
        val index = ExerciseIndex.load(uid)
        val def = ProgramValidator.validate(body, index.resolver).orThrow()
        call.respond(
            Program(
                id = null, name = def.name, description = def.description, category = def.category, level = def.level, family = def.family,
        variantLabel = def.variantLabel, aka = def.aka, rules = def.rules, builtIn = false,
                dayCount = def.days.size, source = "USER", definition = def,
            ),
        )
    }

    post("/programs") {
        val uid = call.userId
        val body: JsonElement = call.receive()
        val obj = body as? JsonObject ?: validation("body must be an object")
        for (k in obj.keys) if (k != "id" && k != "definition") validation("unknown property '$k'", k)
        val idEl = obj["id"] as? JsonPrimitive
        if (idEl == null || !idEl.isString) validation("id is required", "id")
        val id = Ids.parse(idEl.content)
        val defEl = obj["definition"] ?: validation("definition is required", "definition")
        val index = ExerciseIndex.load(uid)
        val def = ProgramValidator.validate(defEl, index.resolver).orThrow()
        val text = AppJson.encodeToString(def)
        val now = Times.now()

        val saved = try {
            dbQuery {
                val existing = Programs.selectAll().where { Programs.id eq id }.firstOrNull()
                if (existing != null && existing[Programs.ownerId] != uid) {
                    throw ApiException(ErrorCode.CONFLICT, "program id is already used", "id")
                }
                lockUser(uid)
                writeProgram(
                    id, uid, def.name, text, ChangeActor.USER, applyOnSame = true,
                    onInsert = {
                        it[Programs.sourceCol] = "USER"
                        it[Programs.createdAt] = now
                        it[Programs.updatedAt] = now
                    },
                    onUpdate = {
                        it[Programs.updatedAt] = now
                        it[Programs.deletedAt] = null
                    },
                )
                Programs.selectAll().where { Programs.id eq id }.first().let { programView(it) }
            }
        } catch (e: ExposedSQLException) {
            // 같은 id 동시 등록 경합
            throw ApiException(ErrorCode.CONFLICT, "program id is already used", "id")
        }
        call.respond(HttpStatusCode.Created, saved)
    }

    get("/programs/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        call.respond(dbQuery { visibleProgramView(uid, id) })
    }

    // v1.2 edit.md 3절: 내 프로그램 정의 고치기. 진행 중 인스턴스는 바뀌지 않는다(적용은 PUT definition)
    put("/programs/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val body: JsonElement = call.receive()
        val obj = body as? JsonObject ?: validation("body must be an object")
        for (k in obj.keys) if (k != "name" && k != "definition" && k != "expectedRevision" && k != "applyToInstances") validation("unknown property '$k'", k)
        val defEl = obj["definition"] ?: validation("definition is required", "definition")
        val name = obj["name"]?.let { n ->
            val p = n as? JsonPrimitive
            if (p == null || !p.isString) validation("name must be a string", "name")
            p.content
        }
        val expected = parseExpectedRevision(obj["expectedRevision"])
        val apply = parseApplyTarget(obj["applyToInstances"])
        call.respond(updateProgram(config.engine, uid, id, name, defEl, ChangeActor.USER, expected, apply).toResponse(apply != null))
    }

    // v1.2 program-history.md 2절: 프로그램 revision 목록·단건·되돌리기
    get("/programs/{id}/revisions") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        call.respond(dbQuery { listProgramRevisions(uid, id, 100) })
    }

    get("/programs/{id}/revisions/{rev}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val rev = call.parameters["rev"]?.toIntOrNull() ?: validation("rev must be an integer", "rev")
        call.respond(dbQuery { getProgramRevision(uid, id, rev) })
    }

    post("/programs/{id}/revisions/{rev}/restore") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        val rev = call.parameters["rev"]?.toIntOrNull() ?: validation("rev must be an integer", "rev")
        val text = call.receiveText()
        val obj = (if (text.isBlank()) JsonObject(emptyMap()) else AppJson.parseToJsonElement(text)) as? JsonObject
            ?: validation("body must be an object")
        for (k in obj.keys) if (k != "expectedRevision" && k != "applyToInstances") validation("unknown property '$k'", k)
        val expected = parseExpectedRevision(obj["expectedRevision"])
        val apply = parseApplyTarget(obj["applyToInstances"])
        call.respond(
            dbQuery { restoreProgramRevision(config.engine, uid, id, rev, apply, expected, ChangeActor.USER) }.toResponse(apply != null),
        )
    }

    delete("/programs/{id}") {
        val uid = call.userId
        val id = Ids.parse(call.parameters["id"])
        dbQuery {
            val row = Programs.selectAll().where { Programs.id eq id and Programs.deletedAt.isNull() }.firstOrNull()
                ?: notFound("program not found")
            val owner = row[Programs.ownerId]
            if (owner == null) forbidden("built-in templates cannot be deleted")
            if (owner != uid) notFound("program not found")
            val now = Times.now()
            Programs.update({ Programs.id eq id }) {
                it[deletedAt] = now
                it[updatedAt] = now
            }
        }
        call.respond(HttpStatusCode.NoContent)
    }
}
