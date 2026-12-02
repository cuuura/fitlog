package com.fitlog.exercise

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/*
 * 종목 합치기 장부(contracts/v1.2/gym-machine-stage5-merge.md 2절)용 JSON 경로 도구.
 * 장부의 col 은 "컬럼" 또는 "컬럼:/JSON/포인터"(RFC 6901). 문자열 치환이 아니라 파싱해서 해당 키만 바꾼다.
 */

internal fun pointerOf(vararg tokens: Any): String = tokens.joinToString("") { "/" + it.toString().replace("~", "~0").replace("/", "~1") }

internal fun parsePointer(p: String): List<String> =
    if (p.isEmpty()) emptyList() else p.removePrefix("/").split("/").map { it.replace("~1", "/").replace("~0", "~") }

/** null 과 JsonNull 은 같은 값(없음)으로 본다 */
internal fun JsonElement?.norm(): JsonElement? = if (this == null || this is JsonNull) null else this

internal fun JsonElement.getAt(path: List<String>): JsonElement? {
    var cur: JsonElement? = this
    for (t in path) {
        cur = when (cur) {
            is JsonObject -> cur[t]
            is JsonArray -> t.toIntOrNull()?.let { cur.getOrNull(it) }
            else -> null
        }
        if (cur == null) return null
    }
    return cur.norm()
}

/** path 위치를 value 로 바꾼 새 문서. value 가 null 이면 객체 키는 지운다. 중간 객체가 없으면 만든다 */
internal fun JsonElement.setAt(path: List<String>, value: JsonElement?): JsonElement {
    if (path.isEmpty()) return value ?: JsonNull
    val head = path[0]
    val rest = path.drop(1)
    return when (this) {
        is JsonArray -> {
            val i = head.toIntOrNull() ?: return this
            if (i !in indices) return this
            JsonArray(mapIndexed { idx, el -> if (idx == i) el.setAt(rest, value) else el })
        }
        is JsonObject -> {
            val child = this[head]
            if (rest.isEmpty()) {
                if (value == null) JsonObject(this - head) else JsonObject(this + (head to value))
            } else {
                val base = child?.takeIf { it !is JsonNull } ?: JsonObject(emptyMap())
                JsonObject(this + (head to base.setAt(rest, value)))
            }
        }
        else -> if (rest.isEmpty() && value != null) JsonObject(mapOf(head to value)) else this
    }
}

internal fun sameId(el: JsonElement?, id: String): Boolean =
    (el as? JsonPrimitive)?.takeIf { it.isString }?.content.equals(id, ignoreCase = true)
