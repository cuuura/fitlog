package com.fitlog.program.history

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/**
 * contracts/v1.2/program-history.md 1-2절. 두 JSON 의 달라진 잎(leaf) 경로를 JSON Pointer 로 돌려주는 순수 함수.
 * 객체는 키로, 배열은 인덱스로 비교한다. 한쪽에만 있는 키·인덱스는 그 노드 하나로 보고한다(before 또는 after 가 null).
 * 타입이 다르면(객체/배열/값) 그 노드 하나로 보고한다.
 */
object JsonDiff {
    const val DEFAULT_MAX = 50

    data class Result(val changes: List<DefinitionChange>, val truncated: Boolean)

    fun diff(before: JsonElement?, after: JsonElement?, max: Int = DEFAULT_MAX): Result {
        val all = ArrayList<DefinitionChange>()
        walk("", before, after, all, max + 1)
        return if (all.size > max) Result(all.take(max), true) else Result(all, false)
    }

    private fun esc(key: String) = key.replace("~", "~0").replace("/", "~1")

    /** [limit] 개를 모았으면 더 걷지 않는다(잘림 판정용으로 limit = max + 1) */
    private fun walk(path: String, a: JsonElement?, b: JsonElement?, out: MutableList<DefinitionChange>, limit: Int) {
        if (out.size >= limit || a == b) return
        when {
            a is JsonObject && b is JsonObject -> {
                for (k in a.keys + b.keys.filter { it !in a }) walk("$path/${esc(k)}", a[k], b[k], out, limit)
            }
            a is JsonArray && b is JsonArray -> {
                for (i in 0 until maxOf(a.size, b.size)) walk("$path/$i", a.getOrNull(i), b.getOrNull(i), out, limit)
            }
            else -> out += DefinitionChange(path, a, b)
        }
    }
}
