package com.fitlog.trainer

import com.fitlog.core.Exercises
import com.fitlog.core.ProgramInstances
import com.fitlog.core.Programs
import com.fitlog.session.arr
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.str
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import io.ktor.http.HttpStatusCode
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.selectAll
import org.jetbrains.exposed.sql.transactions.transaction
import java.time.LocalDate
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TrainerProgramTest {
    private suspend fun Pair2.assign(def: String = programDef()): String =
        c.post("/v1/trainer/members/$member/programs", trainer, """{"definition":$def}""").expect(HttpStatusCode.Created).obj().s("programId")

    private suspend fun Pair2.start(programId: String, who: UUID = trainer, date: String = "2026-11-01"): String {
        val id = newId()
        c.post(
            "/v1/trainer/members/$member/program-instances", who,
            """{"id":"$id","programId":"$programId","startDate":"$date","tz":"Asia/Seoul","working":{"squat":100}}""",
        ).expect(HttpStatusCode.Created)
        return id
    }

    @Test
    fun assigned_program_is_member_owned_with_assigned_by_and_member_sees_it() = fitlogTest {
        val p = linkedPair()
        val programId = p.assign()
        val row = transaction { Programs.selectAll().where { Programs.id eq UUID.fromString(programId) }.single() }
        assertEquals(p.member, row[Programs.ownerId])
        assertEquals(p.trainer, row[Programs.assignedBy])

        // 회원의 프로그램 목록·단건에 assignedBy
        val mine = p.c.get("/v1/programs?source=MINE", p.member).expect(HttpStatusCode.OK).arr()
        val found = mine.first { it.str("id") == programId }
        assertEquals(p.trainer.toString(), found.o("assignedBy").s("id"))
        assertTrue(found.o("assignedBy").s("displayName").isNotEmpty())
        assertEquals(p.trainer.toString(), p.c.get("/v1/programs/$programId", p.member).obj().o("assignedBy").s("id"))
        // 트레이너 본인 목록에는 나타나지 않는다(회원 소유)
        assertTrue(p.c.get("/v1/programs?source=MINE", p.trainer).arr().none { it.str("id") == programId })

        // 인스턴스: 회원 응답에 assignedBy, DB 에 assigned_by
        val inst = p.start(programId)
        val one = p.c.get("/v1/program-instances/$inst", p.member).expect(HttpStatusCode.OK).obj()
        assertEquals(p.trainer.toString(), one.o("assignedBy").s("id"))
        assertEquals(p.trainer.toString(), p.c.get("/v1/program-instances", p.member).arr()[0].o("assignedBy").s("id"))
        // 회원은 배정 프로그램도 자기 것처럼 진행·종료할 수 있다
        p.c.patch("/v1/program-instances/$inst", p.member, """{"status":"PAUSED"}""").expect(HttpStatusCode.OK)
        p.c.patch("/v1/program-instances/$inst", p.member, """{"status":"ACTIVE"}""").expect(HttpStatusCode.OK)
        val plan = p.c.get("/v1/program-instances/$inst/plan?count=1", p.member).expect(HttpStatusCode.OK).arr()
        assertEquals(1, plan.size)
        // 회원 자신의 프로그램은 assignedBy 가 없다
        val own = p.c.post("/v1/programs", p.member, """{"id":"${newId()}","definition":${programDef("own")}}""").expect(HttpStatusCode.Created).obj()
        assertNull(own["assignedBy"])
    }

    @Test
    fun assignment_validates_definition_and_body_shape() = fitlogTest {
        val p = linkedPair()
        p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"definition":{"schemaVersion":1,"name":"","lifts":{},"days":[]}}""")
            .expect(HttpStatusCode.BadRequest)
        p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, "{}").expect(HttpStatusCode.BadRequest)
        p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"definition":${programDef()},"sourceProgramId":"${newId()}"}""")
            .expect(HttpStatusCode.BadRequest)
        p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"sourceProgramId":"${newId()}"}""").expect(HttpStatusCode.NotFound)
        // 모르는 종목
        p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"definition":${programDef(exercise = """{"name":"없는종목zzz"}""")}}""")
            .expect(HttpStatusCode.BadRequest)
    }

    @Test
    fun source_program_copies_template_or_trainers_own_but_not_others() = fitlogTest {
        val p = linkedPair()
        val stronglifts = "019b76da-5000-7000-8000-000000000001"
        val copied = p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"sourceProgramId":"$stronglifts"}""")
            .expect(HttpStatusCode.Created).obj().s("programId")
        assertNotEquals(stronglifts, copied)
        val prog = p.c.get("/v1/programs/$copied", p.member).expect(HttpStatusCode.OK).obj()
        assertEquals(p.trainer.toString(), prog.o("assignedBy").s("id"))

        // 트레이너 본인 프로그램 복사
        val ownId = newId()
        p.c.post("/v1/programs", p.trainer, """{"id":"$ownId","definition":${programDef("트레이너 것")}}""").expect(HttpStatusCode.Created)
        val c2 = p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"sourceProgramId":"$ownId"}""")
            .expect(HttpStatusCode.Created).obj().s("programId")
        assertEquals("트레이너 것", p.c.get("/v1/programs/$c2", p.member).obj().s("name"))

        // 회원 프로그램·다른 사람 프로그램은 복사 원본이 될 수 없다
        val memberOwn = newId()
        p.c.post("/v1/programs", p.member, """{"id":"$memberOwn","definition":${programDef("회원 것")}}""").expect(HttpStatusCode.Created)
        p.c.post("/v1/trainer/members/${p.member}/programs", p.trainer, """{"sourceProgramId":"$memberOwn"}""").expect(HttpStatusCode.NotFound)
    }

    @Test
    fun trainer_personal_exercise_is_cloned_into_member_account_once() = fitlogTest {
        val p = linkedPair()
        val name = "트레이너전용종목-" + UUID.randomUUID().toString().take(8)
        val trainerEx = insertOwnExercise(p.trainer, name, "DUMBBELL")
        val def = programDef("clone", """{"id":"$trainerEx"}""")

        val first = p.assign(def)
        val memberEx = transaction {
            Exercises.selectAll().where { (Exercises.ownerId eq p.member) and (Exercises.nameKo eq name) }.toList()
        }
        assertEquals(1, memberEx.size)
        assertEquals("DUMBBELL", memberEx[0][Exercises.type])
        assertNotEquals(trainerEx, memberEx[0][Exercises.id])
        // 저장된 정의의 종목 id 는 회원 종목으로 바뀌어 있다
        val stored = p.c.get("/v1/programs/$first", p.member).obj().o("definition").o("lifts").o("squat").o("exercise").s("id")
        assertEquals(memberEx[0][Exercises.id].toString(), stored)

        // 같은 이름 종목이 이미 있으면 새로 만들지 않고 그것을 쓴다
        p.assign(def)
        // 이름으로 참조해도 같다
        p.assign(programDef("by name", """{"name":"$name"}"""))
        val after = transaction { Exercises.selectAll().where { (Exercises.ownerId eq p.member) and (Exercises.nameKo eq name) }.count() }
        assertEquals(1L, after)
        // 트레이너 종목은 그대로 트레이너 소유
        val still = transaction { Exercises.selectAll().where { Exercises.id eq trainerEx }.single()[Exercises.ownerId] }
        assertEquals(p.trainer, still)
        // 회원의 동기화 pull 에 새 종목이 내려간다
        val pull = p.c.get("/v1/sync/pull?since=0", p.member).expect(HttpStatusCode.OK).obj()
        assertTrue(pull.a("changes").any { it.str("id") == memberEx[0][Exercises.id].toString() })
    }

    @Test
    fun only_the_assigning_trainer_can_edit_programs() = fitlogTest {
        val p = linkedPair()
        val programId = p.assign()
        // 수정 성공
        val ok = p.c.put("/v1/trainer/members/${p.member}/programs/$programId", p.trainer, """{"definition":${programDef("Renamed")}}""")
            .expect(HttpStatusCode.OK).obj()
        assertEquals(programId, ok.s("programId"))
        assertEquals("Renamed", p.c.get("/v1/programs/$programId", p.member).obj().s("name"))
        // 잘못된 정의는 400, 저장 안 됨
        p.c.put("/v1/trainer/members/${p.member}/programs/$programId", p.trainer, """{"definition":{"name":"x"}}""").expect(HttpStatusCode.BadRequest)

        // 회원이 직접 만든 프로그램은 403
        val own = newId()
        p.c.post("/v1/programs", p.member, """{"id":"$own","definition":${programDef("own")}}""").expect(HttpStatusCode.Created)
        p.c.put("/v1/trainer/members/${p.member}/programs/$own", p.trainer, """{"definition":${programDef("hack")}}""")
            .expect(HttpStatusCode.Forbidden, "NOT_ASSIGNED_BY_YOU")
        assertEquals("own", p.c.get("/v1/programs/$own", p.member).obj().s("name"))

        // 다른 트레이너가 같은 회원에게 배정한 것도 403
        val t2 = createUser()
        p.c.enableTrainer(t2)
        p.c.connect(t2, p.member)
        p.c.put("/v1/trainer/members/${p.member}/programs/$programId", t2, """{"definition":${programDef("t2")}}""")
            .expect(HttpStatusCode.Forbidden, "NOT_ASSIGNED_BY_YOU")
        val t2Program = p.c.post("/v1/trainer/members/${p.member}/programs", t2, """{"definition":${programDef("by t2")}}""")
            .expect(HttpStatusCode.Created).obj().s("programId")
        p.c.put("/v1/trainer/members/${p.member}/programs/$t2Program", p.trainer, """{"definition":${programDef("t1")}}""")
            .expect(HttpStatusCode.Forbidden, "NOT_ASSIGNED_BY_YOU")
        // 없는 프로그램 404
        p.c.put("/v1/trainer/members/${p.member}/programs/${newId()}", p.trainer, """{"definition":${programDef()}}""").expect(HttpStatusCode.NotFound)
        // 회원 목록: assignedByMe 구분
        val list = p.c.get("/v1/trainer/members/${p.member}/programs", p.trainer).arr().associate { it.str("id")!! to it.str("assignedByMe") }
        assertEquals("true", list[programId])
        assertEquals("false", list[own])
        assertEquals("false", list[t2Program])
    }

    @Test
    fun instance_start_and_edit_are_restricted_to_assigned_by_you() = fitlogTest {
        val p = linkedPair()
        val programId = p.assign()
        val inst = p.start(programId)

        // 조정(TM/작업 무게), 일시중지, 정의 교체, 날짜 옮기기, 종료
        p.c.patch("/v1/trainer/members/${p.member}/program-instances/$inst", p.trainer, """{"adjust":{"working":{"squat":110}}}""")
            .expect(HttpStatusCode.OK)
        val state = p.c.get("/v1/program-instances/$inst", p.member).obj().o("state").o("working")
        assertEquals("110.0", state.s("squat"))
        p.c.put("/v1/trainer/members/${p.member}/program-instances/$inst/definition", p.trainer, """{"definition":${programDef("Instance Renamed")}}""")
            .expect(HttpStatusCode.OK)
        assertEquals("Instance Renamed", p.c.get("/v1/program-instances/$inst", p.member).obj().s("name"))
        val date = LocalDate.now().plusDays(5).toString()
        p.c.put("/v1/trainer/members/${p.member}/program-instances/$inst/plan/1/date", p.trainer, """{"date":"$date"}""").expect(HttpStatusCode.OK)
        p.c.put("/v1/trainer/members/${p.member}/program-instances/$inst/plan/dates", p.trainer, """{"moves":[{"planSeq":1,"date":"$date"}]}""").expect(HttpStatusCode.OK)
        p.c.del("/v1/trainer/members/${p.member}/program-instances/$inst/plan/1/date", p.trainer).expect(HttpStatusCode.NoContent)
        p.c.del("/v1/trainer/members/${p.member}/program-instances/$inst/plan/dates", p.trainer).expect(HttpStatusCode.NoContent)
        p.c.put("/v1/trainer/members/${p.member}/program-instances/$inst/day-order", p.trainer, """{"dayKey":"A","order":[0]}""").expect(HttpStatusCode.OK)
        p.c.patch("/v1/trainer/members/${p.member}/program-instances/$inst", p.trainer, """{"status":"FINISHED"}""").expect(HttpStatusCode.OK)
        assertEquals("FINISHED", p.c.get("/v1/program-instances/$inst", p.member).obj().s("status"))

        // 회원이 직접 시작한 인스턴스는 트레이너가 못 고친다
        val memberProgram = newId()
        p.c.post("/v1/programs", p.member, """{"id":"$memberProgram","definition":${programDef("own")}}""").expect(HttpStatusCode.Created)
        val own = newId()
        p.c.post(
            "/v1/program-instances", p.member,
            """{"id":"$own","programId":"$memberProgram","startDate":"2026-11-01","tz":"Asia/Seoul","working":{"squat":100}}""",
        ).expect(HttpStatusCode.Created)
        val base = "/v1/trainer/members/${p.member}/program-instances/$own"
        p.c.patch(base, p.trainer, """{"status":"PAUSED"}""").expect(HttpStatusCode.Forbidden, "NOT_ASSIGNED_BY_YOU")
        p.c.put("$base/definition", p.trainer, """{"definition":${programDef("x")}}""").expect(HttpStatusCode.Forbidden, "NOT_ASSIGNED_BY_YOU")
        p.c.put("$base/plan/1/date", p.trainer, """{"date":"${LocalDate.now().plusDays(3)}"}""").expect(HttpStatusCode.Forbidden, "NOT_ASSIGNED_BY_YOU")
        p.c.put("$base/day-order", p.trainer, """{"dayKey":"A","order":[0]}""").expect(HttpStatusCode.Forbidden, "NOT_ASSIGNED_BY_YOU")
        assertEquals("ACTIVE", p.c.get("/v1/program-instances/$own", p.member).obj().s("status"))
        // 회원 프로그램으로 트레이너가 인스턴스를 만들 수도 없다
        p.c.post(
            "/v1/trainer/members/${p.member}/program-instances", p.trainer,
            """{"id":"${newId()}","programId":"$memberProgram","startDate":"2026-11-01","tz":"Asia/Seoul","working":{"squat":100}}""",
        ).expect(HttpStatusCode.Forbidden, "NOT_ASSIGNED_BY_YOU")
    }

    @Test
    fun other_trainers_instance_and_unknown_instance_are_rejected() = fitlogTest {
        val p = linkedPair()
        val t2 = createUser()
        p.c.enableTrainer(t2)
        p.c.connect(t2, p.member)
        val program2 = p.c.post("/v1/trainer/members/${p.member}/programs", t2, """{"definition":${programDef("t2")}}""").obj().s("programId")
        val inst2 = p.start(program2, who = t2)
        p.c.patch("/v1/trainer/members/${p.member}/program-instances/$inst2", p.trainer, """{"status":"PAUSED"}""")
            .expect(HttpStatusCode.Forbidden, "NOT_ASSIGNED_BY_YOU")
        // 첫 트레이너는 두 번째 트레이너가 배정한 프로그램으로 시작할 수 없다
        p.c.post(
            "/v1/trainer/members/${p.member}/program-instances", p.trainer,
            """{"id":"${newId()}","programId":"$program2","startDate":"2026-11-01","tz":"Asia/Seoul","working":{"squat":100}}""",
        ).expect(HttpStatusCode.Forbidden, "NOT_ASSIGNED_BY_YOU")
        p.c.patch("/v1/trainer/members/${p.member}/program-instances/${newId()}", p.trainer, """{"status":"PAUSED"}""").expect(HttpStatusCode.NotFound)
        val row = transaction { ProgramInstances.selectAll().where { ProgramInstances.id eq UUID.fromString(inst2) }.single() }
        assertEquals(t2, row[ProgramInstances.assignedBy])
    }

    @Test
    fun trainer_can_start_a_template_for_the_member() = fitlogTest {
        val p = linkedPair()
        val stronglifts = "019b76da-5000-7000-8000-000000000001"
        val id = newId()
        val res = p.c.post(
            "/v1/trainer/members/${p.member}/program-instances", p.trainer,
            """{"id":"$id","programId":"$stronglifts","startDate":"2026-11-01","tz":"Asia/Seoul",
                "working":{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}}""",
        ).expect(HttpStatusCode.Created).obj()
        assertEquals(p.trainer.toString(), res.o("assignedBy").s("id"))
        // 멱등: 같은 id 재전송은 같은 결과
        p.c.post(
            "/v1/trainer/members/${p.member}/program-instances", p.trainer,
            """{"id":"$id","programId":"$stronglifts","startDate":"2026-11-01","tz":"Asia/Seoul",
                "working":{"squat":100,"bench":60,"row":50,"ohp":40,"deadlift":120}}""",
        ).expect(HttpStatusCode.Created)
        assertEquals(1, p.c.get("/v1/program-instances", p.member).arr().size)
        // 트레이너 본인 목록에는 없다
        assertEquals(0, p.c.get("/v1/program-instances", p.trainer).arr().size)
        assertEquals(res["name"], p.c.get("/v1/program-instances/$id", p.member).obj()["name"])
    }
}
