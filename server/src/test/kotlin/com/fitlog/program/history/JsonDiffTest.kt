package com.fitlog.program.history

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class JsonDiffTest {
    private fun j(s: String) = Json.parseToJsonElement(s)

    @Test
    fun identical_documents_have_no_changes() {
        val r = JsonDiff.diff(j("""{"a":[1,{"b":2}],"c":"x"}"""), j("""{"c":"x","a":[1,{"b":2}]}"""))
        assertTrue(r.changes.isEmpty())
        assertFalse(r.truncated)
    }

    @Test
    fun reports_leaf_paths_with_before_and_after() {
        val r = JsonDiff.diff(j("""{"name":"A","days":[{"sets":[{"reps":5},{"reps":3}]}]}"""), j("""{"name":"B","days":[{"sets":[{"reps":5},{"reps":8}]}]}"""))
        assertEquals(listOf("/name", "/days/0/sets/1/reps"), r.changes.map { it.path })
        assertEquals(JsonPrimitive("A"), r.changes[0].before)
        assertEquals(JsonPrimitive("B"), r.changes[0].after)
        assertEquals(JsonPrimitive(3), r.changes[1].before)
        assertEquals(JsonPrimitive(8), r.changes[1].after)
    }

    @Test
    fun added_and_removed_keys_and_array_items_are_single_nodes() {
        val r = JsonDiff.diff(j("""{"a":1,"list":[1,2,3]}"""), j("""{"b":{"x":1},"list":[1,2]}"""))
        val byPath = r.changes.associateBy { it.path }
        assertEquals(setOf("/a", "/b", "/list/2"), byPath.keys)
        assertNull(byPath["/a"]!!.after)
        assertEquals(JsonPrimitive(1), byPath["/a"]!!.before)
        assertNull(byPath["/b"]!!.before)
        assertEquals(j("""{"x":1}"""), byPath["/b"]!!.after)
        assertNull(byPath["/list/2"]!!.after)
    }

    @Test
    fun type_change_and_root_change_are_one_node() {
        val r = JsonDiff.diff(j("""{"a":{"x":1}}"""), j("""{"a":[1]}"""))
        assertEquals(listOf("/a"), r.changes.map { it.path })
        val root = JsonDiff.diff(j("1"), j("2"))
        assertEquals(listOf(""), root.changes.map { it.path })
    }

    @Test
    fun json_pointer_escapes_slash_and_tilde() {
        val r = JsonDiff.diff(j("""{"a/b":{"c~d":1}}"""), j("""{"a/b":{"c~d":2}}"""))
        assertEquals(listOf("/a~1b/c~0d"), r.changes.map { it.path })
    }

    @Test
    fun truncates_after_max_changes() {
        val zeros60 = j((0 until 60).joinToString(",", "[", "]") { "0" })
        val ones60 = j((0 until 60).joinToString(",", "[", "]") { "1" })
        val r = JsonDiff.diff(zeros60, ones60)
        assertEquals(50, r.changes.size)
        assertTrue(r.truncated)
        val exact = JsonDiff.diff(j((0 until 50).joinToString(",", "[", "]") { "0" }), j((0 until 50).joinToString(",", "[", "]") { "1" }))
        assertEquals(50, exact.changes.size)
        assertFalse(exact.truncated)
    }
}
