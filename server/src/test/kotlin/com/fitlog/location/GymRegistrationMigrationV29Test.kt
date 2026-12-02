package com.fitlog.location

import com.fitlog.support.TestEnv
import org.flywaydb.core.Flyway
import org.flywaydb.core.api.MigrationVersion
import java.sql.Connection
import java.sql.DriverManager
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** V29: 덤벨·원판 목록이 있던 기존 장소는 COMPLETE 로 이전(contracts/v1.2/gym-registration-fixes.md 1절) */
class GymRegistrationMigrationV29Test {
    private val schema = "mig_v29"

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
    fun existing_lists_become_complete_and_empty_ones_unknown() {
        DriverManager.getConnection(TestEnv.config.db.url, TestEnv.config.db.user, TestEnv.config.db.password).use {
            it.createStatement().use { st -> st.execute("DROP SCHEMA IF EXISTS $schema CASCADE") }
        }
        flyway("28").migrate()
        val u = UUID.randomUUID()
        val both = UUID.randomUUID()
        val dbOnly = UUID.randomUUID()
        val empty = UUID.randomUUID()
        val m = UUID.randomUUID()
        conn().use { c ->
            c.createStatement().use { st ->
                st.execute("INSERT INTO app_user(id, google_sub, email) VALUES ('$u', 'sub-$u', 'm29@test.local')")
                st.execute("""INSERT INTO gym_location(id, user_id, name, plates, dumbbells) VALUES ('$both', '$u', 'A', '[{"kg":20,"pairs":2}]', '[10,12]')""")
                st.execute("""INSERT INTO gym_location(id, user_id, name, dumbbells) VALUES ('$dbOnly', '$u', 'B', '[5]')""")
                st.execute("""INSERT INTO gym_location(id, user_id, name) VALUES ('$empty', '$u', 'C')""")
                st.execute("""INSERT INTO gym_machine(id, user_id, location_id, name) VALUES ('$m', '$u', '$both', '기구')""")
            }
        }
        flyway(null).migrate()
        conn().use { c ->
            fun status(id: UUID): Pair<String, String> = c.createStatement().use { st ->
                st.executeQuery("SELECT dumbbells_status, plates_status FROM gym_location WHERE id = '$id'").use { rs -> rs.next(); rs.getString(1) to rs.getString(2) }
            }
            assertEquals("COMPLETE" to "COMPLETE", status(both))
            assertEquals("COMPLETE" to "UNKNOWN", status(dbOnly))
            assertEquals("UNKNOWN" to "UNKNOWN", status(empty))
            c.createStatement().use { st ->
                st.executeQuery("SELECT iso_lateral, source, verified_at, brand, model FROM gym_machine WHERE id = '$m'").use { rs ->
                    rs.next()
                    assertEquals(false, rs.getBoolean(1))
                    assertNull(rs.getString(2))
                    assertNull(rs.getTimestamp(3))
                    assertNull(rs.getString(4))
                    assertNull(rs.getString(5))
                }
            }
        }
    }
}
