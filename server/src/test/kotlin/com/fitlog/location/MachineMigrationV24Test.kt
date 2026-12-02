package com.fitlog.location

import com.fitlog.support.TestEnv
import org.flywaydb.core.Flyway
import org.flywaydb.core.api.MigrationVersion
import java.sql.Connection
import java.sql.DriverManager
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * V24: gym_location.machines jsonb -> gym_machine / gym_machine_exercise.
 * 같은 DB 의 별도 스키마(mig_v24)에서 V23 까지 올리고, V23 모양 데이터를 넣은 뒤 V24 를 적용해 확인한다.
 */
class MachineMigrationV24Test {
    private val schema = "mig_v24"

    private fun conn(): Connection {
        val db = TestEnv.config.db
        return DriverManager.getConnection(db.url, db.user, db.password).also {
            it.createStatement().use { st -> st.execute("SET search_path TO $schema") }
        }
    }

    private fun flyway(target: String?) = Flyway.configure()
        .dataSource(TestEnv.config.db.url, TestEnv.config.db.user, TestEnv.config.db.password)
        .schemas(schema).defaultSchema(schema).createSchemas(true)
        .locations("classpath:db/migration")
        .also { if (target != null) it.target(MigrationVersion.fromVersion(target)) }
        .load()

    @Test
    fun v23_jsonb_machines_become_rows_with_same_ids_order_steps_and_links() {
        DriverManager.getConnection(TestEnv.config.db.url, TestEnv.config.db.user, TestEnv.config.db.password).use {
            it.createStatement().use { st -> st.execute("DROP SCHEMA IF EXISTS $schema CASCADE") }
        }
        flyway("23").migrate()

        val u = UUID.randomUUID()
        val l1 = UUID.randomUUID(); val l2 = UUID.randomUUID()
        val mA = UUID.randomUUID(); val mB = UUID.randomUUID(); val mC = UUID.randomUUID()
        val mDupOfA = mA // 옛 jsonb 는 장소 사이 id 중복을 막지 않았다
        val steps = """{"unit":"KG","mode":"SEGMENTS","segments":[{"from":15,"to":50,"step":5},{"from":60,"to":170,"step":10}]}"""
        conn().use { c ->
            val ex = ArrayList<String>()
            c.createStatement().use { st ->
                st.executeQuery("SELECT id FROM exercise WHERE owner_id IS NULL ORDER BY id LIMIT 3").use { rs -> while (rs.next()) ex += rs.getString(1) }
            }
            assertEquals(3, ex.size)
            c.createStatement().use { st ->
                st.execute("INSERT INTO app_user(id, google_sub, email) VALUES ('$u', 'sub-$u', 'm24@test.local')")
                st.execute("INSERT INTO gym_location(id, user_id, name, created_at, machines) VALUES ('$l1', '$u', '본점', now() - interval '2 day', '[]')")
                st.execute("INSERT INTO gym_location(id, user_id, name, created_at, deleted_at, machines) VALUES ('$l2', '$u', '옛 지점', now() - interval '1 day', '2026-11-01T00:00:00Z', '[]')")
            }
            val machines1 = """[
                {"id":"$mA","name":"라잉 레그컬","kind":"PIN","exerciseIds":["${ex[0]}","${ex[1]}"],"weightSteps":$steps,"note":"3번 줄"},
                {"id":"$mB","name":"케이블","kind":"CABLE","exerciseIds":["${ex[1]}"]},
                {"id":"$mC","name":"스미스","kind":"SMITH","exerciseIds":[]}
            ]"""
            val machines2 = """[{"id":"$mDupOfA","name":"옛 기구","exerciseIds":["${ex[2]}"]}]"""
            c.prepareStatement("UPDATE gym_location SET machines = ?::jsonb WHERE id = ?::uuid").use { ps ->
                ps.setString(1, machines1); ps.setString(2, l1.toString()); ps.executeUpdate()
                ps.setString(1, machines2); ps.setString(2, l2.toString()); ps.executeUpdate()
            }
            // user_settings 는 V24 적용 뒤 last_machine 기본값 확인용
            c.createStatement().use { st ->
                st.execute("INSERT INTO user_settings(user_id) VALUES ('$u')")
            }
        }

        flyway(null).migrate()

        conn().use { c ->
            // machines 컬럼은 사라진다
            c.createStatement().use { st ->
                st.executeQuery("SELECT count(*) FROM information_schema.columns WHERE table_schema = '$schema' AND table_name = 'gym_location' AND column_name = 'machines'")
                    .use { rs -> rs.next(); assertEquals(0, rs.getInt(1)) }
            }
            data class Row(val id: String, val loc: String, val name: String, val kind: String, val pos: Int, val steps: String?, val note: String?, val deleted: Boolean)
            val rows = ArrayList<Row>()
            c.createStatement().use { st ->
                st.executeQuery("SELECT id, location_id, name, kind, position, weight_steps::text, note, deleted_at IS NOT NULL FROM gym_machine WHERE user_id = '$u' ORDER BY location_id = '$l2', position").use { rs ->
                    while (rs.next()) rows += Row(rs.getString(1), rs.getString(2), rs.getString(3), rs.getString(4), rs.getInt(5), rs.getString(6), rs.getString(7), rs.getBoolean(8))
                }
            }
            assertEquals(4, rows.size)
            // 같은 id·순서(position 0,1,2)·종류·메모
            assertEquals(listOf(mA.toString(), mB.toString(), mC.toString()), rows.take(3).map { it.id })
            assertEquals(listOf(0, 1, 2), rows.take(3).map { it.pos })
            assertEquals(listOf("라잉 레그컬", "케이블", "스미스"), rows.take(3).map { it.name })
            assertEquals(listOf("PIN", "CABLE", "SMITH"), rows.take(3).map { it.kind })
            assertEquals("3번 줄", rows[0].note)
            assertNull(rows[1].note)
            // 단계 프로필이 그대로(jsonb 비교)
            assertNotNull(rows[0].steps)
            c.prepareStatement("SELECT weight_steps = ?::jsonb FROM gym_machine WHERE id = ?::uuid").use { ps ->
                ps.setString(1, steps); ps.setString(2, mA.toString())
                ps.executeQuery().use { rs -> rs.next(); assertTrue(rs.getBoolean(1)) }
            }
            assertNull(rows[1].steps)
            assertEquals(listOf(false, false, false), rows.take(3).map { it.deleted })
            // 삭제된 장소의 기구는 같이 삭제 상태, 다른 장소와 겹친 id 는 새 id 를 받는다
            assertTrue(rows[3].deleted)
            assertEquals(l2.toString(), rows[3].loc)
            assertNotEquals(mA.toString(), rows[3].id)
            // 연결(다대다): 한 종목이 여러 기구에 걸릴 수 있다
            val links = HashMap<String, Int>()
            c.createStatement().use { st ->
                st.executeQuery("SELECT machine_id, count(*) FROM gym_machine_exercise GROUP BY machine_id").use { rs -> while (rs.next()) links[rs.getString(1)] = rs.getInt(2) }
            }
            assertEquals(2, links[mA.toString()])
            assertEquals(1, links[mB.toString()])
            assertNull(links[mC.toString()])
            assertEquals(1, links[rows[3].id])
            // 새 칸·기본값
            c.createStatement().use { st ->
                st.executeQuery("SELECT last_machine::text FROM user_settings WHERE user_id = '$u'").use { rs -> rs.next(); assertEquals("{}", rs.getString(1)) }
                for ((t, col) in listOf("workout_session" to "location_id", "session_exercise" to "machine_id", "session_exercise" to "machine_name", "one_rm_measurement" to "machine_id")) {
                    st.executeQuery("SELECT count(*) FROM information_schema.columns WHERE table_schema = '$schema' AND table_name = '$t' AND column_name = '$col'")
                        .use { rs -> rs.next(); assertEquals(1, rs.getInt(1), "$t.$col") }
                }
            }
            assertFalse(rows.isEmpty())
        }
        DriverManager.getConnection(TestEnv.config.db.url, TestEnv.config.db.user, TestEnv.config.db.password).use {
            it.createStatement().use { st -> st.execute("DROP SCHEMA IF EXISTS $schema CASCADE") }
        }
    }
}
