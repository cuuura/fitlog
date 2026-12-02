package com.fitlog.trainer

import com.fitlog.session.arr
import com.fitlog.session.newId
import com.fitlog.session.obj
import com.fitlog.session.str
import com.fitlog.support.createUser
import com.fitlog.support.fitlogTest
import com.fitlog.support.jsonClient
import io.ktor.client.HttpClient
import io.ktor.http.HttpStatusCode
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.time.Instant
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals

/** contracts/v2.0/trainer.md 3.6: 시작 화면용 회원 기준 조회 */
class TrainerStartTest {
    private suspend fun HttpClient.oneRm(uid: UUID, kg: Int) {
        post("/v1/exercises/$SQUAT_ID/one-rm", uid, """{"id":"${newId()}","weightKg":$kg,"measuredAt":"${Instant.now()}"}""")
            .expect(HttpStatusCode.Created)
    }

    private suspend fun HttpClient.ownProgram(uid: UUID): String {
        val id = newId()
        post("/v1/programs", uid, """{"id":"$id","definition":${programDef("Trainer Own")}}""").expect(HttpStatusCode.Created)
        return id
    }

    private suspend fun HttpClient.templateId(uid: UUID): String =
        get("/v1/programs?source=TEMPLATE", uid).expect(HttpStatusCode.OK).arr().first().str("id")!!

    private fun Pair2.base() = "/v1/trainer/members/$member"

    private suspend fun Pair2.assignCopy(source: String): String =
        c.post("${base()}/programs", trainer, """{"sourceProgramId":"$source"}""").expect(HttpStatusCode.Created).obj().str("programId")!!

    @Test
    fun suggest_uses_member_one_rm_not_trainer_for_own_template_and_assigned_programs() = fitlogTest {
        val p = linkedPair()
        p.c.oneRm(p.trainer, 100)
        p.c.oneRm(p.member, 150)
        val own = p.c.ownProgram(p.trainer)
        val assigned = p.assignCopy(own)

        for (id in listOf(own, assigned)) {
            val items = p.c.get("${p.base()}/programs/$id/suggest", p.trainer).expect(HttpStatusCode.OK).arr()
            val squat = items.first { it.str("key") == "squat" }
            assertEquals(150.0, squat.jsonObject["oneRmKg"]!!.jsonPrimitive.doubleOrNull)
        }
        // 트레이너 본인 경로는 그대로 트레이너 1RM
        val mine = p.c.get("/v1/programs/$own/suggest", p.trainer).arr().first { it.str("key") == "squat" }
        assertEquals(100.0, mine.jsonObject["oneRmKg"]!!.jsonPrimitive.doubleOrNull)
        // 기본 템플릿도 읽는다
        p.c.get("${p.base()}/programs/${p.c.templateId(p.trainer)}/suggest", p.trainer).expect(HttpStatusCode.OK)
    }

    @Test
    fun program_get_allows_member_own_template_and_trainer_own_but_not_strangers() = fitlogTest {
        val p = linkedPair()
        val own = p.c.ownProgram(p.trainer)
        val assigned = p.assignCopy(own)
        val strangerProgram = p.c.ownProgram(createUser())

        p.c.get("${p.base()}/programs/$assigned", p.trainer).expect(HttpStatusCode.OK)
        p.c.get("${p.base()}/programs/$own", p.trainer).expect(HttpStatusCode.OK)
        p.c.get("${p.base()}/programs/${p.c.templateId(p.trainer)}", p.trainer).expect(HttpStatusCode.OK)
        p.c.get("${p.base()}/programs/$strangerProgram", p.trainer).expect(HttpStatusCode.NotFound)
        p.c.get("${p.base()}/programs/${newId()}", p.trainer).expect(HttpStatusCode.NotFound)
        // 회원 본인 경로는 트레이너 프로그램을 읽지 못한다(확장은 트레이너 경로 한정)
        p.c.get("/v1/programs/$own", p.member).expect(HttpStatusCode.NotFound)
    }

    @Test
    fun preview_and_validate_compute_for_member_without_saving() = fitlogTest {
        val p = linkedPair()
        val own = p.c.ownProgram(p.trainer)
        val body = """{"working":{"squat":100},"tz":"UTC","count":1}"""
        val r = p.c.post("${p.base()}/programs/$own/preview", p.trainer, body).expect(HttpStatusCode.OK).obj()
        assertEquals(1, r.getValue("workouts").jsonArray.size)
        p.c.post("${p.base()}/programs/${newId()}/preview", p.trainer, body).expect(HttpStatusCode.NotFound)
        // 미리보기는 아무 인스턴스도 만들지 않는다
        assertEquals(0, p.c.get("${p.base()}/program-instances", p.trainer).arr().size)

        p.c.post("${p.base()}/programs/validate", p.trainer, programDef("Draft")).expect(HttpStatusCode.OK)
        p.c.post("${p.base()}/programs/validate", p.trainer, """{"name":"x"}""").expect(HttpStatusCode.BadRequest)
        assertEquals(0, p.c.get("${p.base()}/programs", p.trainer).arr().size)
    }

    @Test
    fun instance_delegates_read_member_instance_only() = fitlogTest {
        val p = linkedPair()
        val assigned = p.c.post("${p.base()}/programs", p.trainer, """{"definition":${programDef()}}""").expect(HttpStatusCode.Created).obj().str("programId")!!
        val inst = newId()
        p.c.post(
            "${p.base()}/program-instances", p.trainer,
            """{"id":"$inst","programId":"$assigned","startDate":"2026-11-01","tz":"Asia/Seoul","working":{"squat":100}}""",
        ).expect(HttpStatusCode.Created)

        assertEquals(0, p.c.get("${p.base()}/program-instances/$inst/accessories", p.trainer).expect(HttpStatusCode.OK).arr().size)
        p.c.get("${p.base()}/program-instances/$inst/fatigue", p.trainer).expect(HttpStatusCode.OK)
        // 슬롯 종목이 아니면 검증 오류(회원 경로와 같은 규칙)
        p.c.get("${p.base()}/program-instances/$inst/slot-candidates?liftKey=squat", p.trainer).expect(HttpStatusCode.BadRequest)
        p.c.get("${p.base()}/recommendations/accessories?instanceId=$inst", p.trainer).expect(HttpStatusCode.OK)

        // 연결된 회원의 것이 아닌 인스턴스 id 는 404
        val other = createUser()
        val otherProgram = p.c.ownProgram(other)
        val otherInst = newId()
        p.c.post("/v1/program-instances", other, """{"id":"$otherInst","programId":"$otherProgram","startDate":"2026-11-01","tz":"UTC","working":{"squat":100}}""")
            .expect(HttpStatusCode.Created)
        p.c.get("${p.base()}/program-instances/$otherInst/accessories", p.trainer).expect(HttpStatusCode.NotFound)
        p.c.get("${p.base()}/program-instances/$otherInst/fatigue", p.trainer).expect(HttpStatusCode.NotFound)
    }

    @Test
    fun unlinked_member_is_404_and_non_trainer_is_403_on_every_start_delegate() = fitlogTest {
        startApplication()
        val c = jsonClient()
        val trainer = createUser()
        val stranger = createUser()
        c.enableTrainer(trainer)
        val own = c.ownProgram(trainer)
        val x = newId()
        val m = "/v1/trainer/members/$stranger"
        val gets = listOf(
            "$m/programs/$own", "$m/programs/$own/suggest", "$m/program-instances/$x/accessories",
            "$m/program-instances/$x/fatigue", "$m/program-instances/$x/slot-candidates?liftKey=a", "$m/recommendations/accessories",
        )
        for (g in gets) {
            c.get(g, trainer).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
            c.get(g, stranger).expect(HttpStatusCode.Forbidden, "TRAINER_DISABLED")
        }
        c.post("$m/programs/$own/preview", trainer, """{"working":{"squat":100}}""").expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
        c.post("$m/programs/validate", trainer, programDef()).expect(HttpStatusCode.NotFound, "MEMBER_NOT_FOUND")
    }
}
