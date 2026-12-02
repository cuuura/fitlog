package com.fitlog.core

import org.jetbrains.exposed.sql.Sequence
import org.jetbrains.exposed.sql.Table
import org.jetbrains.exposed.sql.javatime.date
import org.jetbrains.exposed.sql.javatime.timestamp
import org.jetbrains.exposed.sql.nextLongVal

/*
 * V1__init.sql 과 1:1로 맞춘 Exposed 테이블 정의 (공용, 트랙 리드 소유).
 * 스키마는 Flyway가 만들고, 여기서는 SchemaUtils 를 쓰지 않는다.
 * 동기화 대상 테이블은 INSERT/UPDATE 때마다 serverSeq 에 ChangeSeq.next 를 넣는다.
 */

object ChangeSeq {
    private val seq = Sequence("change_seq")
    val next get() = seq.nextLongVal()
}

object AppUsers : Table("app_user") {
    val id = uuid("id")
    val googleSub = text("google_sub")
    val email = text("email")
    val displayName = text("display_name").nullable()
    val role = text("role")
    /** 비활성화 시각(V16). null 이면 활성 */
    val disabledAt = timestamp("disabled_at").nullable()
    /** V19: 트레이너 기능 켬 */
    val trainerEnabled = bool("trainer_enabled").default(false)
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    override val primaryKey = PrimaryKey(id)
}

/** 아이디·비밀번호 로그인 자격(V5). 사용자 삭제 시 FK 연쇄 삭제 */
object PasswordCredentials : Table("password_credential") {
    val userId = uuid("user_id")
    val username = text("username")
    val passwordHash = text("password_hash")
    val failedCount = integer("failed_count")
    val lockedUntil = timestamp("locked_until").nullable()
    /** 임시 비밀번호로 로그인한 상태(V16). 새 비밀번호를 정할 때까지 true */
    val mustChangePassword = bool("must_change_password").default(false)
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    override val primaryKey = PrimaryKey(userId)
}

object RefreshTokens : Table("refresh_token") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val tokenHash = text("token_hash")
    val expiresAt = timestamp("expires_at")
    val revokedAt = timestamp("revoked_at").nullable()
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}

object Consents : Table("consent") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val kind = text("kind")
    val version = text("version")
    val granted = bool("granted")
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}

object UserSettingsTable : Table("user_settings") {
    val userId = uuid("user_id")
    val weightUnit = text("weight_unit")
    val defaultRestSec = integer("default_rest_sec")
    val keepScreenOn = bool("keep_screen_on")
    val rpeInputEnabled = bool("rpe_input_enabled")
    val heightCm = decimal("height_cm", 5, 1).nullable()
    val sex = text("sex").nullable()
    val birthYear = integer("birth_year").nullable()
    val e1rmFormula = text("e1rm_formula").default("EPLEY")
    /** V11 (EXR-3): 현재 운동 장소. gym_location.id, 없으면 null */
    val currentLocationId = uuid("current_location_id").nullable()
    /** 종목별 표시 단위 {"<exerciseId>":"KG"|"LB"}. 없는 종목은 KG */
    val exerciseUnits = jsonbText("exercise_units").default("{}")
    /** V12 (FTG-2): 운동 전 컨디션 묻기 */
    val readinessCheckEnabled = bool("readiness_check_enabled").default(false)
    /** V18: 가장 작은 원판 단위(kg). null = 기본 2.5 */
    val minPlateStepKg = decimal("min_plate_step_kg", 4, 2).nullable()
    /** V21: 종목별 중량 단계 프로필 {"<exerciseId>":{...}} */
    val exerciseWeightSteps = jsonbText("exercise_weight_steps").default("{}")
    /** V24: {"<locationId>":{"<exerciseId>":"<machineId>"}} 장소·종목별 마지막으로 쓴 기구(2단계에서 채움) */
    val lastMachine = jsonbText("last_machine").default("{}")
    /** V26: 종목별 무게 의미 덮어쓰기 {"<exerciseId>":"PER_HAND"|"ASSISTED"|"NORMAL"} */
    val exerciseWeightMeanings = jsonbText("exercise_weight_meanings").default("{}")
    /** V28: 종목별 기준 기구 {"<exerciseId>":"<machineId>"} */
    val baseMachine = jsonbText("base_machine").default("{}")
    val updatedAt = timestamp("updated_at")
    override val primaryKey = PrimaryKey(userId)
}

object Exercises : Table("exercise") {
    val id = uuid("id")
    /** null = 기본 제공 종목 */
    val ownerId = uuid("owner_id").nullable()
    val nameKo = text("name_ko")
    val nameEn = text("name_en").nullable()
    val type = text("type")
    val primaryMuscle = text("primary_muscle")
    val secondaryMuscles = array<String>("secondary_muscles")
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    val serverSeq = long("server_seq")
    val importBatchId = uuid("import_batch_id").nullable()
    /** APP | AI_JSON | AI_MCP | IMPORT (V4) */
    val sourceCol = text("source").default("APP")
    /** V8: 3대에서 유추할 때의 기준 종목과 비율(둘 다 있거나 둘 다 없음) */
    val inferenceBaseExerciseId = uuid("inference_base_exercise_id").nullable()
    val inferenceRatio = decimal("inference_ratio", 4, 3).nullable()
    /** V11 (EXR-3): 필요한 기구 코드. 빈 배열 = 제한 없음 */
    val equipment = array<String>("equipment").default(emptyList())
    /** V26: 무게 의미 PER_HAND | ASSISTED, null = 보통. contracts/v1.2/precision-stage3.md 1절 */
    val weightMeaning = text("weight_meaning").nullable()
    /** V27: 합쳐졌으면 대상 종목 id (deleted_at 도 함께 설정됨) */
    val mergedIntoId = uuid("merged_into_id").nullable()
    override val primaryKey = PrimaryKey(id)
}

/** V27: 합친 종목의 옛 이름(대상 종목의 별칭) */
object ExerciseAliases : Table("exercise_alias") {
    val exerciseId = uuid("exercise_id")
    val userId = uuid("user_id")
    val name = text("name")
    val mergeId = uuid("merge_id").nullable()
    override val primaryKey = PrimaryKey(userId, exerciseId, name)
}

/** V27: 종목 합치기 한 건 */
object ExerciseMerges : Table("exercise_merge") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val fromExerciseId = uuid("from_exercise_id")
    val intoExerciseId = uuid("into_exercise_id")
    val machineId = uuid("machine_id").nullable()
    val sourceCol = text("source")
    val status = text("status")
    val counts = jsonbText("counts").default("{}")
    val connectionId = uuid("connection_id").nullable()
    val clientName = text("client_name").nullable()
    val reason = text("reason").nullable()
    val createdAt = timestamp("created_at")
    val decidedAt = timestamp("decided_at").nullable()
    val doneAt = timestamp("done_at").nullable()
    val undoneAt = timestamp("undone_at").nullable()
    val undoUntil = timestamp("undo_until").nullable()
    override val primaryKey = PrimaryKey(id)
}

/** V27: 합치기 장부(옮긴 행마다 한 줄) */
object ExerciseMergeItems : Table("exercise_merge_item") {
    val mergeId = uuid("merge_id")
    val seq = integer("seq")
    val entity = text("entity")
    val rowId = text("row_id")
    val col = text("col")
    val oldValue = jsonbText("old_value").nullable()
    val newValue = jsonbText("new_value").nullable()
    override val primaryKey = PrimaryKey(mergeId, seq)
}

object WorkoutSessions : Table("workout_session") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val startedAt = timestamp("started_at")
    val endedAt = timestamp("ended_at").nullable()
    val tz = text("tz")
    val note = text("note").nullable()
    val sourceCol = text("source")
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    val serverSeq = long("server_seq")
    val programInstanceId = uuid("program_instance_id").nullable()
    val planSeq = integer("plan_seq").nullable()
    val planDayKey = text("plan_day_key").nullable()
    val importBatchId = uuid("import_batch_id").nullable()
    /** V6 (LOG-13) */
    val scheduledWorkoutId = uuid("scheduled_workout_id").nullable()
    /** V12 (FTG-2): 운동 전 컨디션 1~5 */
    val readinessSleep = short("readiness_sleep").nullable()
    val readinessEnergy = short("readiness_energy").nullable()
    val readinessSoreness = short("readiness_soreness").nullable()
    /** V24: 소프트 참조(gym_location.id). 삭제돼도 남는다 */
    val locationId = uuid("location_id").nullable()
    override val primaryKey = PrimaryKey(id)
}

object SessionExercises : Table("session_exercise") {
    val id = uuid("id")
    val sessionId = uuid("session_id")
    val exerciseId = uuid("exercise_id")
    val position = integer("position")
    val note = text("note").nullable()
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    val serverSeq = long("server_seq")
    val liftKey = text("lift_key").nullable()
    val accessory = bool("accessory").default(false)
    /** V7 LOG-9: 같은 값끼리 슈퍼세트(세션 안에서만 의미) */
    val supersetGroup = text("superset_group").nullable()
    /** V24: 소프트 참조(gym_machine.id)와 표시용 이름 스냅샷 */
    val machineId = uuid("machine_id").nullable()
    val machineName = text("machine_name").nullable()
    /** V28: 저장 시점 기구 비율 스냅샷(엔진 역환산용). null = 환산 안 함 */
    val machineRatio = decimal("machine_ratio", 4, 2).nullable()
    override val primaryKey = PrimaryKey(id)
}

object WorkoutSets : Table("workout_set") {
    val id = uuid("id")
    val sessionExerciseId = uuid("session_exercise_id")
    val position = integer("position")
    val isWarmup = bool("is_warmup")
    val weightKg = decimal("weight_kg", 6, 2).nullable()
    val addedWeightKg = decimal("added_weight_kg", 6, 2).nullable()
    val reps = integer("reps").nullable()
    val durationSec = integer("duration_sec").nullable()
    val distanceM = decimal("distance_m", 8, 1).nullable()
    val bandLevel = text("band_level").nullable()
    val rpe = decimal("rpe", 3, 1).nullable()
    val rir = integer("rir").nullable()
    val restSec = integer("rest_sec").nullable()
    val note = text("note").nullable()
    val completedAt = timestamp("completed_at").nullable()
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    val serverSeq = long("server_seq")
    val plannedSetKey = text("planned_set_key").nullable()
    val targetReps = integer("target_reps").nullable()
    val targetWeightKg = decimal("target_weight_kg", 6, 2).nullable()
    val isAmrap = bool("is_amrap").default(false)
    /** V7 LOG-9: NORMAL·DROP·FAILURE */
    val setType = text("set_type").default("NORMAL")
    /** V6 (LOG-13) */
    val targetRepsMax = integer("target_reps_max").nullable()
    val targetRir = integer("target_rir").nullable()
    val targetRestSec = integer("target_rest_sec").nullable()
    /** V14: 목표 RPE·시간 세트 목표(초)·총 반복 목표 */
    val targetRpe = decimal("target_rpe", 3, 1).nullable()
    val targetDurationSec = integer("target_duration_sec").nullable()
    val targetDurationMaxSec = integer("target_duration_max_sec").nullable()
    val totalRepsMin = integer("total_reps_min").nullable()
    val totalRepsMax = integer("total_reps_max").nullable()
    override val primaryKey = PrimaryKey(id)
}

object BodyMeasurements : Table("body_measurement") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val measuredAt = timestamp("measured_at")
    /** V8: null 가능(체지방률·골격근량만 잴 수 있다). 셋 중 하나 이상 있어야 한다 */
    val weightKg = decimal("weight_kg", 5, 2).nullable()
    val bodyFatPct = decimal("body_fat_pct", 4, 1).nullable()
    val skeletalMuscleKg = decimal("skeletal_muscle_kg", 5, 2).nullable()
    val sourceCol = text("source")
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    val serverSeq = long("server_seq")
    val importBatchId = uuid("import_batch_id").nullable()
    /** V20(v2.0 체성분): 인바디 확장 항목 */
    val bodyFatMassKg = decimal("body_fat_mass_kg", 5, 2).nullable()
    val leanBodyMassKg = decimal("lean_body_mass_kg", 5, 2).nullable()
    val totalBodyWaterKg = decimal("total_body_water_kg", 5, 2).nullable()
    val proteinKg = decimal("protein_kg", 4, 2).nullable()
    val mineralKg = decimal("mineral_kg", 4, 2).nullable()
    val boneMassKg = decimal("bone_mass_kg", 4, 2).nullable()
    val visceralFatLevel = integer("visceral_fat_level").nullable()
    val bmrKcal = integer("bmr_kcal").nullable()
    val inbodyScore = integer("inbody_score").nullable()
    val externalKey = text("external_key").nullable()
    override val primaryKey = PrimaryKey(id)
}

// ---------------------------------------------------------------- v0.2 (V3__programs.sql)
// 기존 테이블에 추가된 컬럼(e1rm_formula, program_instance_id, lift_key, planned_set_key 등)은 위 객체에 추가했다.

object Programs : Table("program") {
    val id = uuid("id")
    val ownerId = uuid("owner_id").nullable()
    val templateKey = text("template_key").nullable()
    val name = text("name")
    /** program.schema.json (이름 참조는 id 로 풀린 상태). jsonb */
    val definition = jsonbText("definition")
    val sourceCol = text("source")
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    val importBatchId = uuid("import_batch_id").nullable()
    /** V19: 트레이너가 배정했으면 그 트레이너 id (트레이너 탈퇴 시 null) */
    val assignedBy = uuid("assigned_by").nullable()
    /** V22: 정의 버전(바뀔 때마다 +1). contracts/v1.2/program-history.md */
    val revision = integer("revision").default(1)
    override val primaryKey = PrimaryKey(id)
}

object ProgramInstances : Table("program_instance") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val programId = uuid("program_id")
    val definition = jsonbText("definition")
    val status = text("status")
    val skipPolicy = text("skip_policy")
    val startDate = date("start_date")
    val tz = text("tz")
    val initialState = jsonbText("initial_state")
    val state = jsonbText("state")
    val stateSeq = integer("state_seq")
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    val importBatchId = uuid("import_batch_id").nullable()
    /** V7: 이 회차 이하는 replay 하지 않는다(정의 교체 시점) */
    val baseSeq = integer("base_seq").default(0)
    /** V7: {"dayKey": [종목 인덱스 순열]} */
    val dayOrder = jsonbText("day_order").default("{}")
    /** V7: 교체 시점의 마지막 이벤트 날짜 */
    val baseDate = date("base_date").nullable()
    /** V22: 마지막으로 맞춘 원본 프로그램 revision. null = V22 이전 시작 */
    val definitionRevision = integer("definition_revision").nullable()
    /** V9: 프로그램이 끝난(FINISHED) 시각 */
    val finishedAt = timestamp("finished_at").nullable()
    /** V9: 이 인스턴스가 NEXT_PROGRAM 으로 이어진 것이면 앞 인스턴스 id(멱등 키) */
    val previousInstanceId = uuid("previous_instance_id").nullable()
    /** V9: NEXT_PROGRAM 으로 이어가지 못한 이유 */
    val nextError = text("next_error").nullable()
    /** V14: 인스턴스를 만들 때의 상태(정의 교체와 무관한 '시작 값') */
    val startState = jsonbText("start_state").nullable()
    /** V19: 트레이너가 배정했으면 그 트레이너 id */
    val assignedBy = uuid("assigned_by").nullable()
    override val primaryKey = PrimaryKey(id)
}

object ProgramSkips : Table("program_skip") {
    val id = uuid("id")
    val instanceId = uuid("instance_id")
    val planSeq = integer("plan_seq")
    val dayIndex = integer("day_index")
    val skippedOn = date("skipped_on")
    val auto = bool("auto")
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}

/** V17 (v1.5 plan-move): 회차 하나의 예정 날짜 덮어쓰기. (instance_id, plan_seq) 가 키 */
object ProgramPlanDates : Table("program_plan_date") {
    val instanceId = uuid("instance_id")
    val planSeq = integer("plan_seq")
    val date = date("date")
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    override val primaryKey = PrimaryKey(instanceId, planSeq)
}

/** V12 (FTG-3): 디로드 결정. (instance_id, plan_seq) 유니크 */
object DeloadDecisions : Table("deload_decision") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val instanceId = uuid("instance_id")
    val planSeq = integer("plan_seq")
    val accepted = bool("accepted")
    val percent = decimal("percent", 4, 3)
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}

object ProgramAccessories : Table("program_accessory") {
    val id = uuid("id")
    val instanceId = uuid("instance_id")
    val dayKey = text("day_key")
    val exerciseId = uuid("exercise_id")
    val position = integer("position")
    val sets = integer("sets")
    val reps = integer("reps")
    val weightKg = decimal("weight_kg", 6, 2).nullable()
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    override val primaryKey = PrimaryKey(id)
}

object ProgramAdjustments : Table("program_adjustment") {
    val id = uuid("id")
    val instanceId = uuid("instance_id")
    val afterSeq = integer("after_seq")
    val tm = jsonbText("tm")
    val working = jsonbText("working")
    /** V9 */
    val e1rm = jsonbText("e1rm").default("{}")
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}

object OneRmMeasurements : Table("one_rm_measurement") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val exerciseId = uuid("exercise_id")
    val weightKg = decimal("weight_kg", 6, 2)
    val measuredAt = timestamp("measured_at")
    val note = text("note").nullable()
    val createdAt = timestamp("created_at")
    val deletedAt = timestamp("deleted_at").nullable()
    /** V8: TESTED(실측) | CALCULATED(환산). 환산이면 reps·sourceWeightKg 필수 */
    val method = text("method").default("TESTED")
    val reps = integer("reps").nullable()
    val sourceWeightKg = decimal("source_weight_kg", 6, 2).nullable()
    val updatedAt = timestamp("updated_at")
    val serverSeq = long("server_seq")
    val importBatchId = uuid("import_batch_id").nullable()
    /** V24: 3단계에서 채운다 */
    val machineId = uuid("machine_id").nullable()
    override val primaryKey = PrimaryKey(id)
}

// ---------------------------------------------------------------- v0.3 (V4__ai.sql)

object ImportBatches : Table("import_batch") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val channel = text("channel")
    val clientName = text("client_name").nullable()
    val aiConnectionId = uuid("ai_connection_id").nullable()
    val note = text("note").nullable()
    val bundleHash = text("bundle_hash")
    val summary = jsonbText("summary")
    val createdAt = timestamp("created_at")
    val revertedAt = timestamp("reverted_at").nullable()
    override val primaryKey = PrimaryKey(id)
}

object ImportItems : Table("import_item") {
    val id = uuid("id")
    val batchId = uuid("batch_id")
    val entity = text("entity")
    val entityId = uuid("entity_id")
    val action = text("action")
    val label = text("label").nullable()
    override val primaryKey = PrimaryKey(id)
}

object OAuthClients : Table("oauth_client") {
    val id = uuid("id")
    val clientId = text("client_id")
    val clientName = text("client_name")
    val redirectUris = array<String>("redirect_uris")
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}

object AiConnections : Table("ai_connection") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val clientId = uuid("client_id")
    val scopes = array<String>("scopes")
    val createdAt = timestamp("created_at")
    val lastUsedAt = timestamp("last_used_at").nullable()
    val revokedAt = timestamp("revoked_at").nullable()
    override val primaryKey = PrimaryKey(id)
}

object OAuthAuthCodes : Table("oauth_auth_code") {
    val codeHash = text("code_hash")
    val connectionId = uuid("connection_id")
    val redirectUri = text("redirect_uri")
    val codeChallenge = text("code_challenge")
    val scopes = array<String>("scopes")
    val expiresAt = timestamp("expires_at")
    val usedAt = timestamp("used_at").nullable()
    override val primaryKey = PrimaryKey(codeHash)
}

object OAuthTokens : Table("oauth_token") {
    val id = uuid("id")
    val connectionId = uuid("connection_id")
    val kind = text("kind")
    val tokenHash = text("token_hash")
    val familyId = uuid("family_id")
    val expiresAt = timestamp("expires_at")
    val revokedAt = timestamp("revoked_at").nullable()
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}

object AiToolCalls : Table("ai_tool_call") {
    val id = long("id").autoIncrement()
    val connectionId = uuid("connection_id")
    val tool = text("tool")
    val resultCode = text("result_code")
    val durationMs = integer("duration_ms")
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}

object DeletionRequests : Table("deletion_request") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val connectionId = uuid("connection_id").nullable()
    val clientName = text("client_name").nullable()
    val entity = text("entity")
    val entityId = uuid("entity_id")
    val label = text("label").nullable()
    val reason = text("reason").nullable()
    val status = text("status")
    val note = text("note").nullable()
    val createdAt = timestamp("created_at")
    val expiresAt = timestamp("expires_at")
    val decidedAt = timestamp("decided_at").nullable()
    override val primaryKey = PrimaryKey(id)
}

// ---------------------------------------------------------------- v1.0 (V6__scheduled_workout.sql, contracts/v1.0/scheduled-workout.md)
object ScheduledWorkouts : Table("scheduled_workout") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val plannedDate = date("planned_date")
    val title = text("title")
    val note = text("note").nullable()
    /** ScheduledItem[] (exerciseId 로 풀린 상태). jsonb */
    val items = jsonbText("items")
    val skippedAt = timestamp("skipped_at").nullable()
    val sourceCol = text("source")
    val importBatchId = uuid("import_batch_id").nullable()
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    val serverSeq = long("server_seq")
    override val primaryKey = PrimaryKey(id)
}

// ---------------------------------------------------------------- v1.1 (V11__analysis_equipment.sql, contracts/v1.1/analysis.md)
object GymLocations : Table("gym_location") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val name = text("name")
    val isDefault = bool("is_default")
    val barKg = decimal("bar_kg", 5, 2)
    /** [{"kg":20,"pairs":2}]. jsonb */
    val plates = jsonbText("plates")
    /** [2,4,6]. jsonb */
    val dumbbells = jsonbText("dumbbells")
    val equipment = array<String>("equipment")
    /** v1.2 (V23, gym-equipment.md) 주소·좌표·지도 제공자. 모두 선택 */
    val address = text("address").nullable()
    val lat = decimal("lat", 9, 6).nullable()
    val lng = decimal("lng", 9, 6).nullable()
    val placeProvider = text("place_provider").nullable()
    val placeId = text("place_id").nullable()
    /** V29: 덤벨·원판 목록이 전부인지 COMPLETE | PARTIAL | UNKNOWN */
    val dumbbellsStatus = text("dumbbells_status").default("UNKNOWN")
    val platesStatus = text("plates_status").default("UNKNOWN")
    /** V30: 장비·기구 목록 상태 COMPLETE | PARTIAL | UNKNOWN */
    val equipmentStatus = text("equipment_status").default("UNKNOWN")
    val machinesStatus = text("machines_status").default("UNKNOWN")
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    override val primaryKey = PrimaryKey(id)
}

/** V24 (gym-machine-stage1.md 1절): 장소 안 기구 */
object GymMachines : Table("gym_machine") {
    val id = uuid("id")
    val userId = uuid("user_id")
    val locationId = uuid("location_id")
    val name = text("name")
    val kind = text("kind").default("OTHER")
    /** WeightStepProfile JSON. null = 없음 */
    val weightSteps = jsonbText("weight_steps").nullable()
    val emptyWeightKg = decimal("empty_weight_kg", 6, 2).nullable()
    val loadBasis = text("load_basis").nullable()
    val note = text("note").nullable()
    val position = integer("position").default(0)
    /** V28: 기준 기구 대비 사용자 지정 비율 0.30~3.00. null = 자동 */
    val ratioOverride = decimal("ratio_override", 4, 2).nullable()
    /** V29 (gym-registration-fixes.md) */
    val brand = text("brand").nullable()
    val model = text("model").nullable()
    val isoLateral = bool("iso_lateral").default(false)
    /** USER | AI | IMPORT, null = 모름 */
    val sourceCol = text("source").nullable()
    val verifiedAt = timestamp("verified_at").nullable()
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    override val primaryKey = PrimaryKey(id)
}

object GymMachineExercises : Table("gym_machine_exercise") {
    val machineId = uuid("machine_id")
    val exerciseId = uuid("exercise_id")
    override val primaryKey = PrimaryKey(machineId, exerciseId)
}

// ---------------------------------------------------------------- v2.0 (V19__trainer.sql, contracts/v2.0/trainer.md)
object TrainerInvites : Table("trainer_invite") {
    val id = uuid("id")
    val trainerId = uuid("trainer_id")
    val code = text("code")
    val note = text("note").nullable()
    val maxUses = integer("max_uses")
    val usedCount = integer("used_count")
    val expiresAt = timestamp("expires_at")
    val revokedAt = timestamp("revoked_at").nullable()
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}

object TrainerLinks : Table("trainer_link") {
    val id = uuid("id")
    val trainerId = uuid("trainer_id")
    val memberId = uuid("member_id")
    val inviteId = uuid("invite_id").nullable()
    /** ACTIVE | ENDED */
    val status = text("status")
    val shareBody = bool("share_body")
    val memberLabel = text("member_label").nullable()
    val createdAt = timestamp("created_at")
    val endedAt = timestamp("ended_at").nullable()
    val endedBy = uuid("ended_by").nullable()
    override val primaryKey = PrimaryKey(id)
}

object TrainerFeedbacks : Table("trainer_feedback") {
    val id = uuid("id")
    val memberId = uuid("member_id")
    val authorId = uuid("author_id")
    /** SESSION | SESSION_EXERCISE | SET | PROGRAM_INSTANCE */
    val targetType = text("target_type")
    val targetId = uuid("target_id")
    val sessionId = uuid("session_id").nullable()
    val parentId = uuid("parent_id").nullable()
    val body = text("body")
    val createdAt = timestamp("created_at")
    val updatedAt = timestamp("updated_at")
    val deletedAt = timestamp("deleted_at").nullable()
    override val primaryKey = PrimaryKey(id)
}

object TrainerFeedbackReads : Table("trainer_feedback_read") {
    val feedbackId = uuid("feedback_id")
    val userId = uuid("user_id")
    val readAt = timestamp("read_at")
    override val primaryKey = PrimaryKey(feedbackId, userId)
}

/** V22: 프로그램 정의 스냅샷(contracts/v1.2/program-history.md 1절) */
object ProgramRevisions : Table("program_revision") {
    val id = uuid("id")
    val programId = uuid("program_id")
    val userId = uuid("user_id")
    val revision = integer("revision")
    val name = text("name")
    val definition = jsonbText("definition")
    /** USER | AI | TRAINER | SYSTEM */
    val actor = text("actor")
    val actorLabel = text("actor_label").nullable()
    val reason = text("reason").nullable()
    val restoredFrom = integer("restored_from").nullable()
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}

/** V22: 진행 중 인스턴스 변경 이력(contracts/v1.2/program-history.md 3절) */
object ProgramInstanceChanges : Table("program_instance_change") {
    val id = uuid("id")
    val instanceId = uuid("instance_id")
    val userId = uuid("user_id")
    /** START | DEFINITION | SWAP | ADJUST | STATUS | REVERT */
    val kind = text("kind")
    val actor = text("actor")
    val actorLabel = text("actor_label").nullable()
    val reason = text("reason").nullable()
    val before = jsonbText("before").nullable()
    val after = jsonbText("after").nullable()
    val revertedBy = uuid("reverted_by").nullable()
    val createdAt = timestamp("created_at")
    override val primaryKey = PrimaryKey(id)
}
