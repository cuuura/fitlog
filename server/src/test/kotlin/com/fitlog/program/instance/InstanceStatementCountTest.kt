package com.fitlog.program.instance

import com.fitlog.session.insertExercise
import com.fitlog.session.newId
import com.fitlog.session.putSession
import com.fitlog.support.StatementCounter
import com.fitlog.support.auth
import com.fitlog.support.createUser
import com.fitlog.support.jsonClient
import io.ktor.client.request.get
import io.ktor.http.HttpStatusCode
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * 운영 DB 왕복이 요청당 76ms 라 읽기 엔드포인트의 SQL 문장 수에 상한을 둔다(회귀 방지).
 * 진행 3개(SHIFT 2 + FIXED_DATE 1), 세션 약 30개, 보조운동이 있는 사용자 기준.
 */
class InstanceStatementCountTest {
    private suspend fun io.ktor.client.HttpClient.count(label: String, path: String, uid: java.util.UUID): List<String> {
        val stmts = StatementCounter.capture {
            assertEquals(HttpStatusCode.OK, get(path) { auth(uid) }.status)
        }
        println("STMT-COUNT $label = ${stmts.size}")
        if (System.getenv("STMT_DUMP") != null) stmts.forEach { println("   SQL $it") }
        return stmts
    }

    private class Fixture(val uid: java.util.UUID, val ids: List<String>)

    /** 진행 [policies] 마다 보조운동 1개와 완료 세션 10개(A·B 번갈아, 세트 포함)를 만든다 */
    private suspend fun io.ktor.client.HttpClient.fixture(policies: List<String>): Fixture {
        val uid = createUser()
        val squat = insertExercise(null, "BARBELL")
        val bench = insertExercise(uid, "DUMBBELL")
        val curl = insertExercise(uid, "DUMBBELL")
        val programId = insertProgram(uid, testDefinition(squat, bench))
        val ids = policies.map { newId() }
        for ((n, id) in ids.withIndex()) {
            startInstance(uid, id, programId, skipPolicy = policies[n])
            putAccessories(uid, id, """[{"id":"${newId()}","dayKey":"A","exerciseId":"$curl","position":0,"sets":3,"reps":10,"weightKg":15}]""")
            for (seq in 1..10) {
                val a = seq % 2 == 1
                val sid = newId()
                val day = (seq + n).toString().padStart(2, '0')
                val body = linkedSessionJson(
                    sid, id, seq, if (a) squat else bench, liftKey = if (a) "squat" else "bench", dayKey = if (a) "A" else "B",
                    startedAt = "2026-11-${day}T01:00:00Z", sets = 2,
                )
                assertEquals(HttpStatusCode.OK, putSession(uid, sid, body).status)
            }
        }
        return Fixture(uid, ids)
    }

    @Test
    fun shift_instances_read_endpoints_stay_within_statement_budget() = fakeTest {
        startApplication()
        val c = jsonClient()
        withToday("2026-11-20T03:00:00Z") {
            val f = c.fixture(listOf("SHIFT", "SHIFT", "SHIFT"))
            val list = c.count("list3", "/v1/program-instances?status=ACTIVE", f.uid)
            val f1 = c.fixture(listOf("SHIFT"))
            val list1 = c.count("list1", "/v1/program-instances?status=ACTIVE", f1.uid)
            val plan3 = c.count("plan3", "/v1/program-instances/${f.ids[0]}/plan?count=3", f.uid)
            val plan84 = c.count("plan84", "/v1/program-instances/${f.ids[0]}/plan?count=84", f.uid)
            val one = c.count("getOne", "/v1/program-instances/${f.ids[0]}", f.uid)
            val sched = c.count("scheduled", "/v1/scheduled-workouts", f.uid)
            assertTrue(list1.size <= list.size)
            assertTrue(list.none { it.contains("pg_advisory_xact_lock") } && plan84.none { it.contains("pg_advisory_xact_lock") }, "SHIFT 읽기는 잠그지 않는다")
            assertTrue(list.size <= 13, "list: ${list.size}")
            assertTrue(plan3.size <= 14, "plan3: ${plan3.size}")
            assertTrue(plan84.size <= 14, "plan84: ${plan84.size}")
            assertTrue(one.size <= 15, "getOne: ${one.size}")
            assertTrue(sched.size <= 8, "scheduled: ${sched.size}")
        }
    }

    /** FIXED_DATE 는 조회가 replay 로 쓰기 때문에 잠그고(pg_advisory_xact_lock) 문장 수도 더 든다 */
    @Test
    fun fixed_date_reads_lock_and_stay_within_budget() = fakeTest {
        startApplication()
        val c = jsonClient()
        withToday("2026-11-20T03:00:00Z") {
            val f = c.fixture(listOf("FIXED_DATE", "SHIFT"))
            val list = c.count("listFixed", "/v1/program-instances?status=ACTIVE", f.uid)
            val plan = c.count("plan84_fixed", "/v1/program-instances/${f.ids[0]}/plan?count=84", f.uid)
            assertTrue(list.any { it.contains("pg_advisory_xact_lock") } && plan.any { it.contains("pg_advisory_xact_lock") }, "FIXED_DATE 는 잠근다")
            assertTrue(list.size <= 38, "list fixed: ${list.size}")
            assertTrue(plan.size <= 28, "plan fixed: ${plan.size}")
        }
    }
}
