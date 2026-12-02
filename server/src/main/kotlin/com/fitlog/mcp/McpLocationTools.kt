package com.fitlog.mcp

import com.fitlog.account.ensureSettings
import com.fitlog.core.AppJson
import com.fitlog.core.Exercises
import com.fitlog.core.GymLocations
import com.fitlog.core.UserSettingsTable
import com.fitlog.core.SessionExercises
import com.fitlog.core.WorkoutSessions
import com.fitlog.core.WorkoutSets
import com.fitlog.location.loadMachines
import com.fitlog.account.patchBaseMachine
import com.fitlog.location.ratioBook
import com.fitlog.location.machineContext
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNotNull
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.select
import com.fitlog.core.Times
import com.fitlog.core.dbQuery
import com.fitlog.core.lockUser
import com.fitlog.core.validation
import com.fitlog.location.Location
import com.fitlog.location.LocationInput
import com.fitlog.location.Machine
import com.fitlog.location.LOAD_BASES
import com.fitlog.location.MACHINE_KINDS
import com.fitlog.location.mergeMachineJson
import com.fitlog.location.MAX_MACHINES
import com.fitlog.location.PlaceVals
import com.fitlog.location.Plate
import com.fitlog.location.LIST_STATUSES
import com.fitlog.location.ReviewItem
import com.fitlog.location.SRC_AI
import com.fitlog.location.alive
import com.fitlog.exercise.EQUIPMENT_CODES
import com.fitlog.location.copyLocation
import com.fitlog.location.createLocation
import com.fitlog.location.loadLocation
import com.fitlog.location.parseMachine
import com.fitlog.location.parsePlace
import com.fitlog.location.placeVals
import com.fitlog.location.replaceLocation
import com.fitlog.location.validated
import com.fitlog.place.searchPlaces
import com.fitlog.engine.WeightStepProfile
import com.fitlog.exercise.aliasLookup
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.inList
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.SortOrder
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.update
import java.util.UUID

private val idS = S.str("UUID", format = "uuid")

private val machineS = S.obj(
    "id" to S.str("기구 id(선택). 같은 id 의 기구가 있으면 수정", format = "uuid"),
    "name" to S.str("기구 이름 1~40자. 같은 장소에서 대소문자 무시 중복 불가. id 가 없으면 이름이 같은 기구를 수정"),
    "kind" to S.str("PIN(핀·스택) | PLATE_LOADED | CABLE | SMITH | OTHER", enum = MACHINE_KINDS),
    "exerciseIds" to S.arr(idS, "연결 종목 id 0~20개(보이는 종목만). 보내면 통째로 교체(기존 연결이 사라짐). 한 종목을 여러 기구에 연결해도 됩니다. 하나만 더하려면 addExerciseIds"),
    "addExerciseIds" to S.arr(idS, "기존 연결은 두고 이 종목들만 추가. exerciseIds 와 같이 보내면 오류"),
    "removeExerciseIds" to S.arr(idS, "이 종목들의 연결만 해제. exerciseIds 와 같이 보내면 오류"),
    "weightSteps" to S.anyObj("이 기구의 중량 단계 프로필(set_exercise_weight_steps 의 프로필과 같은 모양). null 이면 단계 삭제(연결만 남김)"),
    "emptyWeightKg" to S.num("빈 무게 kg(썰매·스미스 바 등, 0~500). null 이면 삭제", min = 0.0, max = 500.0),
    "loadBasis" to S.str("무게 표기: TOTAL(빈 무게 포함 합계) | PER_SIDE(양쪽 원판 합계, 빈 무게 제외) | STACK(스택 핀 숫자 그대로) | PER_ARM(한쪽 팔에 걸린 무게: 팔마다 따로 스택·원판이면 그 팔 숫자, 양쪽 40씩 = 40. 좌우 독립 기구 권장). 기록·처방의 weightKg 가 이 뜻입니다. null 이면 모름", enum = LOAD_BASES),
    "note" to S.str("메모 0~200자. 빈 문자열·null 이면 삭제"),
    "ratioOverride" to S.num("기준 기구 대비 비율 0.30~3.00(기구별 환산). 사용자가 '이 기구는 기준 기구보다 10% 가볍게 느껴진다'면 0.90. null 이면 지우고 자동 계산으로. 바벨 종목에는 쓰이지 않음", min = 0.30, max = 3.00),
    "brand" to S.str("제조사(예: Hammer Strength) 1~40자. 모르면 비우고 지어내지 마세요. null·빈 문자열이면 삭제"),
    "model" to S.str("모델명 1~60자. 모르면 비우고 지어내지 마세요. null·빈 문자열이면 삭제"),
    "isoLateral" to S.bool("좌우 독립(iso-lateral) 기구인지: 양팔이 따로 움직이는 플레이트 로드·핀 머신. 기본 false. 좌우 독립 기구는 loadBasis PER_ARM(한쪽 무게)으로 저장하세요"),
    "makeBase" to S.bool("true 면 이 기구를 연결된 종목들의 기준 기구로 지정(설정 baseMachine). 처방 비율이 이 기구 기준이 됩니다"),
    required = listOf("name"),
    desc = "기구 한 개. 기존 기구는 보낸 필드만 바뀝니다",
)

private val locationOutS = S.obj(
    "id" to idS, "name" to S.str(), "isDefault" to S.bool(), "barKg" to S.num(),
    "plates" to S.arr(S.anyObj("{kg, pairs?} pairs 가 없으면 충분히 있음")), "dumbbells" to S.arr(S.num()), "equipment" to S.arr(S.str()),
    "dumbbellsStatus" to S.str("덤벨 목록 상태: COMPLETE(전부) | PARTIAL(일부) | UNKNOWN. 전부가 아니면 목록 최솟값~최댓값 안의 무게만 목록으로 내림", enum = LIST_STATUSES),
    "platesStatus" to S.str("원판 목록 상태 COMPLETE | PARTIAL | UNKNOWN", enum = LIST_STATUSES),
    "equipmentStatus" to S.str("장비 목록 상태: COMPLETE(목록에 없으면 실제로 없음) | PARTIAL(일부, 없는 것도 있을 수 있음) | UNKNOWN", enum = LIST_STATUSES),
    "machinesStatus" to S.str("기구 목록 상태: COMPLETE(목록에 없으면 실제로 없음) | PARTIAL | UNKNOWN", enum = LIST_STATUSES),
    "platesAssumed" to S.str("원판 목록이 비어 있으면 STANDARD(표준 원판 기준 계산)"),
    "reviewItems" to S.arr(S.anyObj("{code, message, machineId?, suggestions?[{exerciseId,name}], count?}"), "서버가 계산한 점검 목록(DUMBBELLS_PARTIAL, DUMBBELLS_EMPTY, PLATES_ASSUMED, MACHINE_UNLINKED, MACHINES_UNVERIFIED, ISO_LATERAL_NO_SINGLE, EQUIPMENT_PARTIAL, MACHINES_PARTIAL, ISO_LATERAL_BASIS). 사용자에게 알려 주세요"),
    "address" to S.str(), "lat" to S.num(), "lng" to S.num(), "placeProvider" to S.str(), "placeId" to S.str(),
    "machines" to S.arr(S.anyObj("기구 + exerciseNames(연결 종목 이름) + preview(단계 앞 10개, 프로필 단위)")),
    "isCurrent" to S.bool("현재 장소인지"),
    required = listOf("id", "name", "machines"),
)

private fun Transaction.exerciseNames(ids: Collection<String>): Map<String, String> {
    val u = ids.distinct().mapNotNull { runCatching { UUID.fromString(it) }.getOrNull() }
    if (u.isEmpty()) return emptyMap()
    return Exercises.selectAll().where { Exercises.id inList u }.associate { it[Exercises.id].toString() to it[Exercises.nameKo] }
}

internal fun fmtNum(x: Double): String = if (x == Math.rint(x)) x.toLong().toString() else x.toString()

private fun locationJson(loc: Location, current: Boolean, names: Map<String, String>, compact: Boolean = false): JsonObject = buildJsonObject {
    put("id", loc.id.toString())
    put("name", loc.name)
    put("isDefault", loc.isDefault)
    put("barKg", loc.barKg)
    put("plates", AppJson.encodeToJsonElement(ListSerializer(Plate.serializer()), loc.plates))
    put("dumbbells", JsonArray(loc.dumbbells.map { JsonPrimitive(it) }))
    put("dumbbellsStatus", loc.dumbbellsStatus)
    put("platesStatus", loc.platesStatus)
    put("equipmentStatus", loc.equipmentStatus)
    put("machinesStatus", loc.machinesStatus)
    loc.platesAssumed?.let { put("platesAssumed", it) }
    put("reviewItems", AppJson.encodeToJsonElement(ListSerializer(ReviewItem.serializer()), loc.reviewItems))
    put("equipment", JsonArray(loc.equipment.map { JsonPrimitive(it) }))
    loc.address?.let { put("address", it) }
    loc.lat?.let { put("lat", it) }
    loc.lng?.let { put("lng", it) }
    loc.placeProvider?.let { put("placeProvider", it) }
    loc.placeId?.let { put("placeId", it) }
    put("machines", buildJsonArray {
        loc.machines.forEach { m ->
            add(buildJsonObject {
                put("id", m.id)
                put("name", m.name)
                put("kind", m.kind)
                put("exerciseIds", JsonArray(m.exerciseIds.map { JsonPrimitive(it) }))
                put("exerciseNames", JsonArray(m.exerciseIds.map { JsonPrimitive(names[it] ?: it) }))
                m.weightSteps?.let { p ->
                    if (!compact) {
                        put("weightSteps", AppJson.encodeToJsonElement(WeightStepProfile.serializer(), p))
                        put("preview", JsonArray(p.previewValues(10).map { JsonPrimitive(it) }))
                    }
                }
                m.emptyWeightKg?.let { put("emptyWeightKg", it) }
                m.loadBasis?.let { put("loadBasis", it) }
                put("position", m.position)
                m.brand?.let { put("brand", it) }
                m.model?.let { put("model", it) }
                put("isoLateral", m.isoLateral)
                m.source?.let { put("source", it) }
                put("verified", m.verified)
                m.ratioOverride?.let { put("ratioOverride", it) }
                m.ratios?.takeIf { it.isNotEmpty() }?.let { rs ->
                    put("ratios", buildJsonArray { rs.forEach { r -> add(buildJsonObject { put("exerciseId", r.exerciseId); put("value", r.value); put("source", r.source); r.basisSessions?.let { n -> put("basisSessions", n) } }) } })
                }
                m.note?.let { put("note", it) }
            })
        }
    })
    put("isCurrent", current)
}

private fun locationText(loc: Location, current: Boolean, names: Map<String, String>, compact: Boolean = false): String {
    val head = buildString {
        append(loc.name)
        if (current) append(" (현재 장소)")
        loc.address?.let { append(" · $it") }
        append(" · 기구 ${loc.machines.size}개")
    }
    val lines = loc.machines.map { m ->
        val ex = m.exerciseIds.joinToString(", ") { names[it] ?: it }.ifEmpty { "연결 종목 없음" }
        val extra = (m.emptyWeightKg?.let { " · 빈 무게 ${fmtNum(it)}kg" } ?: "") + (m.loadBasis?.let { " · 표기 $it" } ?: "")
        val st = extra + ((if (compact) null else m.weightSteps)?.let { p -> " · " + p.previewValues(10).joinToString("/") { fmtNum(it) } + " ${(p.unit ?: "KG").lowercase()} …" } ?: "")
        "  - ${m.name} [${m.kind}] $ex$st"
    }
    val review = loc.reviewItems.map { "  ! ${it.code}: ${it.message}" + (it.suggestions?.let { s -> " (후보: " + s.joinToString(", ") { x -> x.name } + ")" } ?: "") }
    return (listOf(head) + lines + review).joinToString("\n")
}

private fun Transaction.currentLocationId(uid: UUID): UUID? =
    UserSettingsTable.selectAll().where { UserSettingsTable.userId eq uid }.singleOrNull()?.get(UserSettingsTable.currentLocationId)

private fun JsonElement.asStringList(path: String): List<String> {
    val arr = this as? JsonArray ?: validation("$path must be an array", path)
    return arr.mapIndexed { i, e ->
        val p = e as? JsonPrimitive
        if (p == null || !p.isString) validation("$path[$i] must be a string", "$path[$i]")
        p.content
    }
}

/** 보낸 기구 목록을 기존 기구 위에 반영한다: removeMachines 먼저, 그다음 upsert(id → 이름 순으로 찾아 보낸 필드만 병합) */
private fun mergeMachines(current: List<Machine>, remove: List<String>, upsert: JsonArray?): List<Machine> {
    var list = current
    remove.forEachIndexed { i, ref ->
        val key = ref.trim()
        val hit = list.firstOrNull { it.id == key } ?: list.firstOrNull { it.name.equals(key, ignoreCase = true) }
            ?: validation("machine to remove not found: '$ref'", "removeMachines[$i]")
        list = list.filter { it.id != hit.id }
    }
    upsert?.forEachIndexed { i, e ->
        val path = "machines[$i]"
        val o = e as? JsonObject ?: validation("$path must be an object", path)
        val givenId = (o["id"] as? JsonPrimitive)?.takeIf { it.isString }?.content?.trim()
        val givenName = (o["name"] as? JsonPrimitive)?.takeIf { it.isString }?.content?.trim()
        val hit = list.firstOrNull { givenId != null && it.id == givenId }
            ?: list.firstOrNull { givenName != null && it.name.equals(givenName, ignoreCase = true) }
        // 새 기구도 같은 병합 규칙(addExerciseIds 등)을 쓰도록 빈 기구 위에 얹는다
        val base = hit ?: Machine(id = givenId?.takeIf { it.isNotEmpty() } ?: com.fitlog.core.Ids.newId().toString(), name = "")
        val m = parseMachine(mergeMachineJson(base, o, path), path)
        list = if (hit == null) list + m else list.map { if (it.id == hit.id) m else it }
    }
    return list
}

/** 운동 장소·보유 기구 도구(contracts/v1.2/gym-equipment.md 5절) */
internal val LOCATION_TOOLS: List<Tool> = listOf(
    Tool(
        name = "list_locations", title = "운동 장소 목록",
        description = "사용자의 운동 장소(헬스장)와 보유 기구·기구별 중량 단계 미리보기를 읽습니다. currentLocationId 는 지금 처방 무게 계산에 쓰이는 장소입니다. / Lists the user's gyms with owned machines, linked exercise names and weight-step previews. currentLocationId is the gym used for prescription weights.",
        write = false,
        input = S.obj("compact" to S.bool("true 면 기구의 weightSteps·preview 를 생략(응답이 짧아짐). 기본 false")),
        output = S.obj(
            "currentLocationId" to S.str("현재 장소 id. 없으면 생략"),
            "locations" to S.arr(locationOutS),
            required = listOf("locations"),
        ),
        run = { ctx, a ->
            val compact = a.bool("compact") == true
            val (cur, locs, names) = dbQuery {
                val cur = currentLocationId(ctx.userId)
                val rows = GymLocations.selectAll().where { alive(ctx.userId) }
                    .orderBy(GymLocations.createdAt to SortOrder.ASC, GymLocations.id to SortOrder.ASC)
                    .map { loadLocation(ctx.userId, it[GymLocations.id]) }
                Triple(cur, rows, exerciseNames(rows.flatMap { l -> l.machines.flatMap { it.exerciseIds } }))
            }
            val liveCur = cur?.takeIf { c -> locs.any { it.id == c } }
            ToolOutput(
                if (locs.isEmpty()) "저장된 운동 장소가 없습니다." else locs.joinToString("\n") { locationText(it, it.id == liveCur, names, compact) },
                buildJsonObject {
                    liveCur?.let { put("currentLocationId", it.toString()) }
                    put("locations", buildJsonArray { locs.forEach { add(locationJson(it, it.id == liveCur, names, compact)) } })
                },
            )
        },
    ),
    Tool(
        name = "list_exercise_machines", title = "종목의 기구 목록",
        description = "한 종목을 이 장소에서 할 수 있는 기구들(중량 단계 미리보기·빈 무게·무게 표기·마지막으로 쓴 기구·그 기구로 한 마지막 기록)과 다른 장소의 연결 기구를 읽습니다. 운동을 기록하기 전에 어떤 기구가 있는지 확인하세요. 기구·브랜드·그립이 다른 것은 새 종목이 아니라 기본 종목 + 기구(log_session 의 machine)입니다. exerciseId 또는 exerciseName 중 하나는 필수, locationId 를 생략하면 현재 장소입니다. / Lists the machines at a gym that can be used for an exercise (step preview, empty weight, load basis, last used, last result on each) plus linked machines at other gyms. exerciseId or exerciseName required; locationId defaults to the current gym.",
        write = false,
        input = S.obj(
            "exerciseId" to idS, "exerciseName" to S.str("종목 이름(한글·영문, 공백·대소문자 무시 정확 일치 → 하나뿐인 부분 일치)"),
            "locationId" to S.str("장소 id. 생략=현재 장소", format = "uuid"),
        ),
        output = S.obj(
            "exercise" to S.obj("id" to idS, "name" to S.str(), required = listOf("id", "name")),
            "location" to S.obj("id" to idS, "name" to S.str(), desc = "기준 장소. 현재 장소도 없고 locationId 도 없으면 생략"),
            "machines" to S.arr(
                S.obj(
                    "id" to idS, "name" to S.str(), "kind" to S.str(enum = MACHINE_KINDS),
                    "preview" to S.arr(S.num(), "중량 단계 앞 10개(프로필 단위). 단계가 없으면 생략"),
                    "emptyWeightKg" to S.num(), "loadBasis" to S.str("TOTAL(빈 무게 포함 합계) | PER_SIDE(양쪽 원판 합계, 빈 무게 제외) | STACK(핀 숫자 그대로) | PER_ARM(한쪽 팔 무게)", enum = LOAD_BASES),
                    "isLastUsed" to S.bool("이 장소·종목에서 마지막으로 쓴 기구인지"),
                    "last" to S.obj("date" to S.str(format = "date"), "weightKg" to S.num(), "reps" to S.int(), desc = "이 기구로 한 가장 최근 세션의 가장 무거운 본세트. 기록이 없으면 생략"),
                    "ratio" to S.obj(
                        "value" to S.num("기준 기구 대비 비율(처방 무게에 곱함). 0.85 = 기준 기구보다 15% 가볍게 듦"),
                        "source" to S.str("MANUAL(사용자 지정 ratioOverride) | BASE(기준 기구) | AUTO(기록으로 계산) | UNKNOWN(기록 적음, 1.00) | NONE(기준 기구 없음)", enum = listOf("MANUAL", "BASE", "AUTO", "UNKNOWN", "NONE")),
                        "basisSessions" to S.int("AUTO 일 때 근거 세션 수"),
                        required = listOf("value", "source"),
                        desc = "이 종목을 이 기구로 할 때의 환산 비율. 바벨 종목은 생략",
                    ),
                    required = listOf("id", "name", "kind", "isLastUsed"),
                ),
                "이 장소에서 이 종목에 연결된 기구(position 순)",
            ),
            "baseMachine" to S.obj("id" to idS, "name" to S.str(), required = listOf("id", "name"), desc = "이 종목의 기준 기구(처방 비율의 기준). 없으면 생략"),
            "otherLocations" to S.arr(
                S.obj(
                    "locationId" to idS, "locationName" to S.str(),
                    "machines" to S.arr(S.obj("id" to idS, "name" to S.str(), required = listOf("id", "name"))),
                    required = listOf("locationId", "locationName", "machines"),
                ),
                "다른 장소에서 이 종목에 연결된 기구",
            ),
            required = listOf("exercise", "machines", "otherLocations"),
        ),
        run = { ctx, a ->
            val exId = if (a.has("exerciseId")) a.uuid("exerciseId") else null
            val exName = a.str("exerciseName", max = 100)
            if ((exId == null) == (exName == null)) validation("exactly one of exerciseId or exerciseName is required", "exerciseId")
            val locParam = if (a.has("locationId")) a.uuid("locationId") else null
            val data = dbQuery { exerciseMachines(ctx.userId, exId, exName, locParam) }
            ToolOutput(data.text, data.json)
        },
    ),
    Tool(
        name = "save_location", title = "운동 장소 저장",
        description = "사용자가 다니는 헬스장·보유 기구·기구별 무게 단계를 말하면 쓰세요. id 가 있으면 그 장소를 수정(보낸 필드만 바뀜), 없으면 새 장소(name 필수, 최대 10개). machines 는 upsert(id 또는 같은 이름의 기구는 보낸 필드만 수정, 없으면 추가), removeMachines 는 먼저 적용됩니다. 한 종목을 한 장소의 여러 기구에 연결할 수 있습니다. 기구의 exerciseIds 는 통째 교체이므로 연결 하나만 더하려면 addExerciseIds, 하나만 빼려면 removeExerciseIds 를 쓰세요. 빈 무게(emptyWeightKg)·무게 표기(loadBasis)도 기구에 저장합니다. 다른 장소(집·다른 지점)를 비슷하게 만들 때는 새 장소에 copyFromLocationId 로 기존 장소를 복제한 뒤 달라진 것만 고치세요(기구·원판·덤벨·장비 복사, 주소·좌표는 비움). 사용자가 계속 다닐 곳일 때만 makeCurrent=true 로 현재 장소로 지정하세요(이후 처방 무게가 이 장소의 기구 단계를 따름). 잠깐 들르는 곳이면 makeCurrent 를 쓰지 말고 log_session 의 location 만 쓰세요. 덤벨은 모르면 전부 나열하지 말고 dumbbellRange({fromKg,toKg,stepKg,extra?})로 범위를 넣으세요(이 도구로 넣은 dumbbells 목록은 기본 PARTIAL이라 범위 밖 무게는 기본 반올림). 원판의 pairs(장 수)는 모르면 생략하세요. 기구의 brand·model(제조사·모델)은 모르면 비우고, 좌우 독립 기구면 isoLateral=true 로 하세요. 이 도구로 만들거나 바꾼 기구는 사용자가 앱에서 확인하기 전까지 미확인입니다. 응답의 reviewItems(점검 목록)와 unlinked(종목이 연결 안 된 기구와 후보)를 사용자에게 알려 주고 확인한 연결은 addExerciseIds 로 저장하세요. 장비·기구를 다 모르면 equipmentStatus/machinesStatus 를 PARTIAL 로 두고, 사용자가 전부라고 확인하면 COMPLETE 로 저장하세요(PARTIAL 이면 목록에 없는 것은 미등록일 뿐 미보유로 단정하지 않음). 좌우 독립 기구는 loadBasis PER_ARM(한쪽 무게)으로 저장하세요. 헬스장을 검색해 저장할 땐 search_gyms 결과의 place 를 그대로 쓰세요. 장소 삭제는 request_deletion(entity gym_location). 주소·좌표는 사용자가 준 것만 넣고 지어내지 마세요. / Create or merge-update a gym with its machines and per-machine weight steps. machines upsert by id or case-insensitive name (only sent fields change; weightSteps null deletes steps); removeMachines applies first. One exercise may link to several machines at a gym; exerciseIds replaces all links, use addExerciseIds/removeExerciseIds to change one. Do not invent address or coordinates. If you do not know all equipment/machines set equipmentStatus/machinesStatus PARTIAL and COMPLETE only once the user confirms the list is everything. Prefer dumbbellRange over listing dumbbells (a dumbbells list sent here is PARTIAL: weights outside its min..max use default rounding); plates pairs may be omitted; leave machine brand/model empty if unknown and set isoLateral for independent-arm machines. Report reviewItems and unlinked (machines without exercises, with suggestions) to the user. copyFromLocationId clones another gym (machines, plates, dumbbells, equipment; address and coordinates are cleared) when creating a new one. Use makeCurrent only for a gym the user keeps going to; for a one-off visit pass location to log_session instead.",
        write = true,
        input = S.obj(
            "id" to S.str("수정할 장소 id. 없으면 새로 만듦", format = "uuid"),
            "name" to S.str("장소 이름 1~40자(새 장소는 필수)"),
            "isDefault" to S.bool("기본 장소로 지정"),
            "makeCurrent" to S.bool("true 면 현재 장소(설정 currentLocationId)로 지정. 잠깐 들르는 곳이면 쓰지 말고 log_session.location 만"),
            "copyFromLocationId" to S.str("새 장소를 만들 때만: 이 장소를 복제(기구·원판·덤벨·장비 복사, 주소·좌표는 비움). name 필수. id 와 함께 못 씀", format = "uuid"),
            "place" to S.obj(
                "address" to S.str("주소 1~200자"), "lat" to S.num(min = -90.0, max = 90.0), "lng" to S.num(min = -180.0, max = 180.0),
                "provider" to S.str("지도 제공자. search_gyms 결과로 저장할 땐 KAKAO 와 placeId 를 그대로 넣고, 직접 입력한 주소면 비워 두세요"), "placeId" to S.str("search_gyms 결과의 placeId 그대로"),
                desc = "주소·좌표. 생략=그대로, 있으면 통째로 교체, {} 면 위치 정보 삭제. lat·lng 는 함께",
            ),
            "barKg" to S.num("바 무게(0~100)", min = 0.0, max = 100.0),
            "plates" to S.arr(S.obj("kg" to S.num(), "pairs" to S.int("원판 장 수(한 쌍=양쪽 한 장씩). 모르면 생략(충분히 있음으로 계산)", min = 1, max = 50), required = listOf("kg")), "원판 [{kg,pairs?}]. pairs 는 생략 가능. 생략=그대로"),
            "platesStatus" to S.str("원판 목록 상태. 생략하면 이 도구로 넣은 목록은 PARTIAL(일부일 수 있음)", enum = LIST_STATUSES),
            "equipmentStatus" to S.str("장비 목록 상태 COMPLETE(전부) | PARTIAL(일부) | UNKNOWN. 생략하면 이 도구로 equipment 를 보낼 때 PARTIAL(안 보내면 그대로). 장비를 다 모르면 PARTIAL, 사용자가 전부라고 확인하면 COMPLETE", enum = LIST_STATUSES),
            "machinesStatus" to S.str("기구 목록 상태 COMPLETE(전부) | PARTIAL(일부) | UNKNOWN. 생략하면 기구를 upsert 할 때 COMPLETE 가 아니면 PARTIAL(COMPLETE 는 유지). 기구를 다 모르면 PARTIAL, 사용자가 전부라고 확인하면 COMPLETE", enum = LIST_STATUSES),
            "dumbbells" to S.arr(S.num(), "덤벨 무게 목록(kg). 생략=그대로. 덤벨 종목의 단계가 없으면 이 목록으로 처방 무게를 내림. 이 도구로 넣은 목록은 기본 PARTIAL: 목록의 최솟값~최댓값 안의 무게만 목록으로 내리고 밖은 기본 반올림. dumbbellRange 와 같이 못 씀"),
            "dumbbellRange" to S.obj(
                "fromKg" to S.num(min = 0.5, max = 200.0), "toKg" to S.num(min = 0.5, max = 200.0), "stepKg" to S.num("간격 0.5~10", min = 0.5, max = 10.0),
                "extra" to S.arr(S.num(), "범위 밖 추가 무게(예: 45)"),
                required = listOf("fromKg", "toKg", "stepKg"),
                desc = "덤벨을 범위로 입력(예: 2~40kg 2kg 간격 + 45). 서버가 목록으로 펼쳐 dumbbells 를 통째로 교체(최대 60개). 기본 상태 COMPLETE. dumbbells 와 같이 보내면 오류",
            ),
            "dumbbellsStatus" to S.str("덤벨 목록 상태 COMPLETE(전부) | PARTIAL(일부) | UNKNOWN. 생략하면 범위=COMPLETE, 목록=PARTIAL", enum = LIST_STATUSES),
            "equipment" to S.arr(
                S.str(enum = EQUIPMENT_CODES.toList()),
                "보유 장비 코드. 생략=그대로. BARBELL 바벨, RACK 랙(스쿼트·파워랙), BENCH 벤치, DUMBBELL 덤벨, CABLE 케이블 머신, MACHINE 일반 머신(레그프레스·체스트프레스 등), SMITH 스미스 머신, PULLUP_BAR 풀업 바, DIP_BAR 딥 바, KETTLEBELL 케틀벨, BAND 밴드, CARDIO 유산소 기구",
            ),
            "machines" to S.arr(machineS, "기구 upsert(최대 ${MAX_MACHINES}개)"),
            "removeMachines" to S.arr(S.str(), "삭제할 기구의 id 또는 이름(없으면 오류). machines 보다 먼저 적용"),
        ),
        output = S.obj(
            "location" to locationOutS,
            "unlinked" to S.arr(
                S.obj("machineId" to idS, "name" to S.str(), "suggestions" to S.arr(S.obj("exerciseId" to idS, "name" to S.str()), "연결해 볼 종목 후보(최대 3)"), required = listOf("machineId", "name")),
                "연결된 종목이 없는 기구와 후보. 사용자에게 확인해 addExerciseIds 로 연결하세요",
            ),
            "created" to S.bool("새 장소를 만들었으면 true"),
            "isCurrent" to S.bool(),
            "previousCurrentLocationId" to S.str("makeCurrent 로 현재 장소가 바뀌었을 때 이전 현재 장소 id(없었으면 생략). 잠깐 들른 곳이었다면 이 id 로 save_location makeCurrent 를 다시 불러 되돌리세요", format = "uuid"),
            "message" to S.str(),
            required = listOf("location", "created"),
        ),
        idempotent = true,
        run = { ctx, a ->
            val uid = ctx.userId
            val id = if (a.has("id")) a.uuid("id") else null
            val removeRaw = a.o["removeMachines"]?.takeIf { it !is JsonNull }?.asStringList("removeMachines").orEmpty()
            val machinesRaw = a.o["machines"]?.takeIf { it !is JsonNull }?.let { it as? JsonArray ?: validation("machines must be an array", "machines") }
            val placeRaw = a.o["place"]?.takeIf { it !is JsonNull }?.let { parsePlace(it) }
            val name = a.str("name", required = id == null, max = 80)
            val makeCurrent = a.bool("makeCurrent") == true
            val copyFrom = if (a.has("copyFromLocationId")) a.uuid("copyFromLocationId") else null
            if (copyFrom != null && id != null) validation("copyFromLocationId can only be used when creating a new location (omit id)", "copyFromLocationId")
            fun <T> opt(key: String, f: (JsonElement) -> T): T? = a.o[key]?.takeIf { it !is JsonNull }?.let(f)
            val plates = opt("plates") { e ->
                try { AppJson.decodeFromJsonElement(ListSerializer(Plate.serializer()), e) } catch (ex: SerializationException) { validation("plates is invalid", "plates") }
            }
            val dumbbellRange = opt("dumbbellRange") { it }
            if (dumbbellRange != null && a.o["dumbbells"]?.takeIf { it !is JsonNull } != null) validation("dumbbells and dumbbellRange cannot be sent together", "dumbbellRange")
            val dumbbellsStatus = a.str("dumbbellsStatus", max = 20)
            val platesStatus = a.str("platesStatus", max = 20)
            val equipmentStatusArg = a.str("equipmentStatus", max = 20)
            val machinesStatusArg = a.str("machinesStatus", max = 20)
            val dumbbells = opt("dumbbells") { e ->
                (e as? JsonArray ?: validation("dumbbells must be an array", "dumbbells")).mapIndexed { i, x ->
                    (x as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull ?: validation("dumbbells[$i] must be a number", "dumbbells[$i]")
                }
            }
            val equipment = opt("equipment") { it.asStringList("equipment") }
            val isDefault = a.bool("isDefault")
            val barKg = a.num("barKg")

            var previousCurrent: UUID? = null
            val (loc, created, isCurrent, names) = dbQuery {
                lockUser(uid)
                // 복제: 이름 필수, 기구·원판·덤벨·장비는 원본에서 복사하고 같이 보낸 필드는 그 위에 덮어쓴다
                val copied = copyFrom?.let { copyLocation(uid, it, name ?: validation("name is required", "name"), SRC_AI) }
                val existing = copied ?: id?.let { loadLocation(uid, it) }
                val input = LocationInput(
                    id = id,
                    name = name ?: existing!!.name,
                    isDefault = isDefault ?: existing?.isDefault ?: false,
                    barKg = barKg ?: existing?.barKg ?: 20.0,
                    plates = plates ?: existing?.plates ?: emptyList(),
                    dumbbells = if (dumbbellRange != null) emptyList() else dumbbells ?: existing?.dumbbells ?: emptyList(),
                    equipment = equipment ?: existing?.equipment ?: emptyList(),
                    dumbbellRange = dumbbellRange,
                    dumbbellsStatus = dumbbellsStatus,
                    platesStatus = platesStatus,
                    // 장비를 보내면 PARTIAL, 기구를 하나라도 upsert 하면 COMPLETE 가 아닐 때 PARTIAL(COMPLETE 유지). 안 보내면 그대로
                    equipmentStatus = equipmentStatusArg ?: if (equipment != null) "PARTIAL" else null,
                    machinesStatus = machinesStatusArg ?: if (!machinesRaw.isNullOrEmpty() && existing?.machinesStatus != "COMPLETE") "PARTIAL" else null,
                ).validated()
                val machines = if (machinesRaw != null || removeRaw.isNotEmpty() || existing == null) {
                    mergeMachines(existing?.machines.orEmpty(), removeRaw, machinesRaw)
                } else null
                val saved = if (existing != null) replaceLocation(uid, existing.id, input, placeRaw, machines, SRC_AI)
                else createLocation(uid, input, placeRaw, machines, SRC_AI)
                if (makeCurrent) {
                    ensureSettings(uid)
                    previousCurrent = currentLocationId(uid)?.takeIf { it != saved.id }
                    UserSettingsTable.update({ UserSettingsTable.userId eq uid }) {
                        it[currentLocationId] = saved.id
                        it[updatedAt] = Times.now()
                    }
                }
                // 기구 4단계: makeBase=true 인 기구는 연결된 종목들의 기준 기구로 지정한다
                val baseWanted = machinesRaw?.mapNotNull { e ->
                    val o = e as? JsonObject ?: return@mapNotNull null
                    if ((o["makeBase"] as? JsonPrimitive)?.booleanOrNull != true) return@mapNotNull null
                    val gid = (o["id"] as? JsonPrimitive)?.takeIf { it.isString }?.content?.trim()
                    val gname = (o["name"] as? JsonPrimitive)?.takeIf { it.isString }?.content?.trim()
                    saved.machines.firstOrNull { gid != null && it.id == gid } ?: saved.machines.firstOrNull { gname != null && it.name.equals(gname, ignoreCase = true) }
                }.orEmpty()
                if (baseWanted.isNotEmpty()) {
                    val book = ratioBook(uid, baseWanted.flatMap { it.exerciseIds })
                    val patch = LinkedHashMap<String, String?>()
                    baseWanted.forEach { m -> m.exerciseIds.forEach { ex -> if (book.ratio(ex, UUID.fromString(m.id)) != null) patch[ex] = m.id } }
                    if (patch.isNotEmpty()) patchBaseMachine(uid, patch)
                }
                val cur = currentLocationId(uid) == saved.id
                val fresh = loadLocation(uid, saved.id)
                LocSaved(fresh, existing == null || copied != null, cur, exerciseNames(fresh.machines.flatMap { it.exerciseIds }))
            }
            ToolOutput(
                (if (created) "운동 장소를 만들었습니다.\n" else "운동 장소를 저장했습니다.\n") + locationText(loc, isCurrent, names),
                buildJsonObject {
                    put("location", locationJson(loc, isCurrent, names))
                    put("unlinked", buildJsonArray {
                        loc.reviewItems.filter { it.code == "MACHINE_UNLINKED" }.forEach { r ->
                            add(buildJsonObject {
                                put("machineId", r.machineId ?: "")
                                put("name", loc.machines.firstOrNull { it.id == r.machineId }?.name ?: "")
                                put("suggestions", AppJson.encodeToJsonElement(ListSerializer(com.fitlog.location.ExerciseSuggestion.serializer()), r.suggestions.orEmpty()))
                            })
                        }
                    })
                    put("created", created)
                    put("isCurrent", isCurrent)
                    previousCurrent?.let { put("previousCurrentLocationId", it.toString()) }
                    put("message", if (isCurrent) "저장했습니다. 현재 장소이므로 처방 무게가 이 장소의 기구 단계를 따릅니다." else "저장했습니다. 현재 장소로 지정하려면 makeCurrent=true 로 다시 부르거나 앱에서 장소를 바꾸세요.")
                },
            )
        },
    ),
)

private val placeItemS = S.obj(
    "provider" to S.str("항상 KAKAO"), "placeId" to S.str(), "name" to S.str(), "address" to S.str("도로명 없으면 지번"),
    "phone" to S.str(), "lat" to S.num(), "lng" to S.num(), "distanceM" to S.int("near 가 있을 때 거리(m)"),
    "category" to S.str(), "placeUrl" to S.str(),
    required = listOf("provider", "placeId", "name", "address", "lat", "lng"),
)

private fun placeText(i: Int, p: com.fitlog.place.PlaceItem): String = buildString {
    append("${i + 1}. ${p.name} · ${p.address}")
    p.distanceM?.let { append(" · ${it}m") }
    p.phone?.let { append(" · $it") }
}

/** 카카오 장소 검색(contracts/v1.2/gym-map.md 3절). 결과는 저장하지 않고, 사용자가 고른 것만 save_location 으로 */
internal val PLACE_TOOLS: List<Tool> = listOf(
    Tool(
        name = "search_gyms", title = "헬스장 찾기",
        description = "사용자가 다니는 헬스장 이름·지역으로 찾을 때. 결과에서 사용자가 고른 것만 save_location 의 place(provider KAKAO, placeId, address, lat, lng)로 저장. 결과를 지어내지 말 것. / Search gyms by name or area (Kakao local search, Korea). Only save the one the user picks via save_location place (provider KAKAO, placeId, address, lat, lng). Never invent results.",
        write = false,
        input = S.obj(
            "query" to S.str("헬스장 이름·지역(0~50자). 비우면 near 주변 헬스장"),
            "near" to S.obj("lat" to S.num(min = -90.0, max = 90.0), "lng" to S.num(min = -180.0, max = 180.0), required = listOf("lat", "lng"), desc = "기준 좌표"),
            "radiusM" to S.int("near 기준 반경 m(1~20000, 기본 3000)", min = 1, max = 20000),
        ),
        output = S.obj(
            "items" to S.arr(placeItemS, "최대 15개"),
            "isEnd" to S.bool("마지막 페이지인지"),
            required = listOf("items"),
        ),
        run = { ctx, a ->
            val near = a.obj("near")
            val nearLat = near?.let { Args(it).num("lat", required = true) }
            val nearLng = near?.let { Args(it).num("lng", required = true) }
            val res = try {
                searchPlaces(ctx.config, a.str("query", max = 50), nearLat, nearLng, a.int("radiusM", 1, 20000), null)
            } catch (e: com.fitlog.core.ApiException) {
                if (e.code == com.fitlog.core.ErrorCode.PLACE_SEARCH_NOT_CONFIGURED) {
                    throw ToolBlocked(
                        "헬스장 검색이 이 서버에 설정되어 있지 않습니다(PLACE_SEARCH_NOT_CONFIGURED). 사용자에게 이름·주소를 직접 물어 save_location 에 넣으세요. / Gym search is not configured on this server.",
                        buildJsonObject { put("error", "PLACE_SEARCH_NOT_CONFIGURED") },
                        "PLACE_SEARCH_NOT_CONFIGURED",
                    )
                }
                if (e.code == com.fitlog.core.ErrorCode.PLACE_SEARCH_FAILED) {
                    throw ToolBlocked(
                        "장소 검색 서비스 호출에 실패했습니다(PLACE_SEARCH_FAILED). 잠시 뒤 다시 시도하세요. / Place search provider failed; retry later.",
                        buildJsonObject { put("error", "PLACE_SEARCH_FAILED") },
                        "PLACE_SEARCH_FAILED",
                    )
                }
                throw e
            }
            val items = res.items.take(15)
            ToolOutput(
                if (items.isEmpty()) "검색 결과가 없습니다." else items.mapIndexed { i, p -> placeText(i, p) }.joinToString("\n"),
                buildJsonObject {
                    put("items", AppJson.encodeToJsonElement(ListSerializer(com.fitlog.place.PlaceItem.serializer()), items))
                    put("isEnd", res.isEnd)
                },
            )
        },
    ),
)

private data class LocSaved<A, B, C, D>(val a: A, val b: B, val c: C, val d: D)

/** 비율 한 줄 설명 */
internal fun ratioText(value: Double, source: String, baseName: String?): String {
    val pct = "${Math.round(value * 100)}%"
    return when (source) {
        "BASE" -> "기준 기구"
        "MANUAL" -> "기준 대비 $pct(직접 지정)"
        "AUTO" -> "기준${baseName?.let { " $it" } ?: ""} 대비 $pct(기록으로 계산)"
        "UNKNOWN" -> "비율 모름(처음 쓰거나 기록 적음, 1.00 적용)"
        else -> "기준 기구 없음"
    }
}

private class ExerciseMachinesOut(val text: String, val json: JsonObject)

private fun squashName(s: String) = s.lowercase().filter { !it.isWhitespace() }

/** list_exercise_machines 본체 */
private fun Transaction.exerciseMachines(uid: UUID, exId: UUID?, exName: String?, locParam: UUID?): ExerciseMachinesOut {
    val visible = Exercises.selectAll().where { Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid)) }.toList()
    val ex = if (exId != null) {
        visible.firstOrNull { it[Exercises.id] == exId } ?: validation("unknown exercise (must be a built-in or your own exercise)", "exerciseId")
    } else {
        val q = squashName(exName!!)
        fun keys(r: org.jetbrains.exposed.sql.ResultRow) = listOfNotNull(r[Exercises.nameKo], r[Exercises.nameEn]).map(::squashName)
        val exact = visible.filter { r -> q in keys(r) }
        // 같은 이름이 내 종목과 기본 종목에 있으면 내 종목 우선(내 종목끼리 여럿이면 모호)
        val mine = exact.filter { it[Exercises.ownerId] != null }
        val pick = if (mine.size == 1) mine[0] else if (mine.isEmpty() && exact.size == 1) exact[0] else null
        pick ?: run {
            val partial = visible.filter { r -> keys(r).any { it.contains(q) } }
            val viaAlias = if (exact.isEmpty() && partial.isEmpty()) aliasLookup(uid, exName)?.let { aid -> visible.firstOrNull { it[Exercises.id] == aid } } else null
            if (viaAlias != null) viaAlias else if (exact.isEmpty() && partial.size == 1) partial[0] else validation(
                if (partial.isEmpty() && exact.isEmpty()) "no exercise named '$exName'"
                else "exercise name '$exName' is ambiguous: " + (exact + partial).distinct().take(5).joinToString(", ") { "${it[Exercises.nameKo]} (${it[Exercises.id]})" } + ". Use exerciseId",
                "exerciseName",
            )
        }
    }
    val exerciseId = ex[Exercises.id]
    val exercise = buildJsonObject { put("id", exerciseId.toString()); put("name", ex[Exercises.nameKo]) }
    val mc = machineContext(uid, locParam)
    val locs = GymLocations.selectAll().where { alive(uid) }.orderBy(GymLocations.createdAt to SortOrder.ASC, GymLocations.id to SortOrder.ASC).toList()
    val machines = mc?.byExercise?.get(exerciseId.toString()).orEmpty()
    val lastId = mc?.last?.get(exerciseId.toString())
    val tz = java.time.ZoneId.of(userTz(uid))
    // 기구별 가장 최근 세션의 가장 무거운 본세트
    val lastByMachine = HashMap<String, JsonObject>()
    if (machines.isNotEmpty()) {
        val ids = machines.map { UUID.fromString(it.id) }
        val rows = SessionExercises.join(WorkoutSessions, org.jetbrains.exposed.sql.JoinType.INNER, SessionExercises.sessionId, WorkoutSessions.id)
            .select(SessionExercises.id, SessionExercises.machineId, WorkoutSessions.startedAt)
            .where {
                (WorkoutSessions.userId eq uid) and WorkoutSessions.deletedAt.isNull() and SessionExercises.deletedAt.isNull() and
                    (SessionExercises.exerciseId eq exerciseId) and (SessionExercises.machineId inList ids)
            }
            .orderBy(WorkoutSessions.startedAt to SortOrder.DESC, SessionExercises.position to SortOrder.ASC).toList()
        for (mid in ids) {
            // 가장 최근 세션부터 보아 본세트가 있는 첫 세션의 가장 무거운 세트
            val sessions = rows.filter { it[SessionExercises.machineId] == mid }.groupBy { it[WorkoutSessions.startedAt] }
            for ((at, lines) in sessions) {
                val seIds = lines.map { it[SessionExercises.id] }
                val best = WorkoutSets.selectAll().where {
                    (WorkoutSets.sessionExerciseId inList seIds) and WorkoutSets.deletedAt.isNull() and (WorkoutSets.isWarmup eq false) and
                        WorkoutSets.weightKg.isNotNull() and WorkoutSets.reps.isNotNull()
                }.toList().maxWithOrNull(compareBy({ it[WorkoutSets.weightKg]!! }, { it[WorkoutSets.reps]!! })) ?: continue
                lastByMachine[mid.toString()] = buildJsonObject {
                    put("date", at.atZone(tz).toLocalDate().toString())
                    put("weightKg", best[WorkoutSets.weightKg]!!.toDouble())
                    put("reps", best[WorkoutSets.reps]!!)
                }
                break
            }
        }
    }
    val others = locs.filter { it[GymLocations.id] != mc?.locationId }.mapNotNull { l ->
        val ms = loadMachines(listOf(l[GymLocations.id]))[l[GymLocations.id]].orEmpty().filter { exerciseId.toString() in it.exerciseIds }
        if (ms.isEmpty()) null else Triple(l[GymLocations.id], l[GymLocations.name], ms)
    }
    // 기구 4단계: 이 종목의 기준 기구 대비 비율(바벨 종목은 없음)
    val book = ratioBook(uid, listOf(exerciseId.toString()), machines.map { UUID.fromString(it.id) })
    val ratios = machines.mapNotNull { m -> book.ratio(exerciseId.toString(), UUID.fromString(m.id))?.let { m.id to it } }.toMap()
    val baseRef = if (ratios.isEmpty()) null else book.baseMachineRef(exerciseId.toString())
    val json = buildJsonObject {
        put("exercise", exercise)
        mc?.let { put("location", buildJsonObject { put("id", it.locationId.toString()); put("name", it.locationName) }) }
        put("machines", buildJsonArray {
            machines.forEach { m ->
                add(buildJsonObject {
                    put("id", m.id); put("name", m.name); put("kind", m.kind)
                    m.weightSteps?.let { p -> put("preview", JsonArray(p.previewValues(10).map { JsonPrimitive(it) })) }
                    m.emptyWeightKg?.let { put("emptyWeightKg", it) }
                    m.loadBasis?.let { put("loadBasis", it) }
                    put("isLastUsed", m.id == lastId)
                    lastByMachine[m.id]?.let { put("last", it) }
                    ratios[m.id]?.let { r ->
                        put("ratio", buildJsonObject { put("value", r.value); put("source", r.source); r.basisSessions?.let { n -> put("basisSessions", n) } })
                    }
                })
            }
        })
        baseRef?.let { put("baseMachine", buildJsonObject { put("id", it.id); put("name", it.name) }) }
        put("otherLocations", buildJsonArray {
            others.forEach { (id, name, ms) ->
                add(buildJsonObject {
                    put("locationId", id.toString()); put("locationName", name)
                    put("machines", buildJsonArray { ms.forEach { m -> add(buildJsonObject { put("id", m.id); put("name", m.name) }) } })
                })
            }
        })
    }
    val head = ex[Exercises.nameKo] + (mc?.let { " @ ${it.locationName}" } ?: " (장소 없음)")
    val lines = machines.map { m ->
        val last = lastByMachine[m.id]?.let { l -> " · 최근 ${(l["date"] as JsonPrimitive).content} ${fmtNum((l["weightKg"] as JsonPrimitive).content.toDouble())}kg×${(l["reps"] as JsonPrimitive).content}" } ?: ""
        val extra = (m.emptyWeightKg?.let { " · 빈 무게 ${fmtNum(it)}kg" } ?: "") + (m.loadBasis?.let { " · 표기 $it" } ?: "")
        val st = m.weightSteps?.let { p -> " · " + p.previewValues(10).joinToString("/") { fmtNum(it) } + " …" } ?: ""
        val rt = ratios[m.id]?.let { r -> " · " + ratioText(r.value, r.source, baseRef?.name) } ?: ""
        "  - ${m.name} [${m.kind}]" + (if (m.id == lastId) " (마지막 사용)" else "") + extra + st + rt + last
    }
    val otherText = others.joinToString("\n") { (_, name, ms) -> "  · 다른 장소 $name: " + ms.joinToString(", ") { it.name } }
    val text = (listOf(head + if (machines.isEmpty()) ": 이 장소에 연결된 기구가 없습니다" else ": 기구 ${machines.size}개") + lines + listOfNotNull(otherText.ifEmpty { null }))
        .joinToString("\n")
    return ExerciseMachinesOut(text, json)
}
