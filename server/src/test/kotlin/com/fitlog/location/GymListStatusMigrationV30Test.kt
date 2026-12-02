package com.fitlog.location

import com.fitlog.support.TestEnv
import org.flywaydb.core.Flyway
import org.flywaydb.core.api.MigrationVersion
import java.sql.Connection
import java.sql.DriverManager
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals

/** V30: 장비·기구가 있던 기존 장소는 COMPLETE 로 이전(contracts/v1.2/gym-registration-fixes2.md 2-1절). 삭제된 기구는 세지 않는다 */
class GymListStatusMigrationV30Test {
    private val schema = "mig_v30"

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
    fun existing_equipment_and_machines_become_complete_and_empty_ones_unknown() {
        DriverManager.getConnection(TestEnv.config.db.url, TestEnv.config.db.user, TestEnv.config.db.password).use {
            it.createStatement().use { st -> st.execute("DROP SCHEMA IF EXISTS $schema CASCADE") }
        }
        flyway("29").migrate()
        val u = UUID.randomUUID()
        val both = UUID.randomUUID()
        val machineOnlyDeleted = UUID.randomUUID()
        val empty = UUID.randomUUID()
        conn().use { c ->
            c.createStatement().use { st ->
                st.execute("INSERT INTO app_user(id, google_sub, email) VALUES ('$u', 'sub-$u', 'm30@test.local')")
                st.execute("""INSERT INTO gym_location(id, user_id, name, equipment) VALUES ('$both', '$u', 'A', ARRAY['BARBELL'])""")
                st.execute("""INSERT INTO gym_location(id, user_id, name) VALUES ('$machineOnlyDeleted', '$u', 'B')""")
                st.execute("""INSERT INTO gym_location(id, user_id, name) VALUES ('$empty', '$u', 'C')""")
                st.execute("""INSERT INTO gym_machine(id, user_id, location_id, name) VALUES ('${UUID.randomUUID()}', '$u', '$both', '기구')""")
                st.execute("""INSERT INTO gym_machine(id, user_id, location_id, name, deleted_at) VALUES ('${UUID.randomUUID()}', '$u', '$machineOnlyDeleted', '지운 기구', now())""")
            }
        }
        flyway(null).migrate()
        conn().use { c ->
            fun status(id: UUID): Pair<String, String> = c.createStatement().use { st ->
                st.executeQuery("SELECT equipment_status, machines_status FROM gym_location WHERE id = '$id'").use { rs -> rs.next(); rs.getString(1) to rs.getString(2) }
            }
            assertEquals("COMPLETE" to "COMPLETE", status(both))
            assertEquals("UNKNOWN" to "UNKNOWN", status(machineOnlyDeleted))
            assertEquals("UNKNOWN" to "UNKNOWN", status(empty))
        }
    }
}
