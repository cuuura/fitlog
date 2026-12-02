package com.fitlog.location

import com.fitlog.core.ExerciseAliases
import com.fitlog.core.Exercises
import com.fitlog.exercise.resolveMergedId
import kotlinx.serialization.Serializable
import org.jetbrains.exposed.sql.SqlExpressionBuilder.eq
import org.jetbrains.exposed.sql.SqlExpressionBuilder.isNull
import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.and
import org.jetbrains.exposed.sql.or
import org.jetbrains.exposed.sql.selectAll
import java.util.UUID

/** 기구에 연결해 볼 만한 종목 후보 */
@Serializable
data class ExerciseSuggestion(val exerciseId: String, val name: String)

internal class ExEntry(val id: String, val nameKo: String, val keys: List<String>, val enKey: String?)

/**
 * 기구 이름에서 종목 후보 찾기(contracts/v1.2/gym-registration-fixes.md 4절). 보이는 종목(기본 제공 + 내 종목)만, 최대 [MAX_SUGGESTIONS].
 * 순서: 종목 이름·별칭(exercise_alias) 포함 일치 → 영문 이름 일치 → 낱말 사전(서버 상수). 한 번 만들어 여러 기구에 쓴다.
 */
class MachineMatcher internal constructor(private val entries: List<ExEntry>) {
    fun suggest(name: String, brand: String? = null, model: String? = null): List<ExerciseSuggestion> {
        val stripped = stripWords(name, listOfNotNull(brand, model))
        val key = norm(stripped)
        if (key.length < 2) return emptyList()
        val out = LinkedHashMap<String, ExEntry>()
        fun add(list: List<ExEntry>) { for (e in list) { if (out.size >= MAX_SUGGESTIONS) return; out.putIfAbsent(e.id, e) } }

        // 1) 종목 이름·별칭 포함 일치(기구 이름이 종목 이름을 담거나, 종목 이름이 기구 이름을 담음). 이름이 짧은(=더 가까운) 종목 먼저
        add(entries.filter { e -> e.keys.any { k -> k.length >= 2 && (key.contains(k) || (key.length >= 3 && k.contains(key))) } }
            .sortedBy { it.nameKo.length })
        // 2) 영문 이름 일치
        add(entries.filter { e -> e.enKey != null && e.enKey.length >= 4 && (key.contains(e.enKey) || (key.length >= 4 && e.enKey.contains(key))) }
            .sortedBy { it.nameKo.length })
        // 3) 낱말 사전
        val spaced = stripped.lowercase().replace(Regex("[^a-z0-9가-힣]+"), " ").trim()
        for ((words, targets) in KEYWORDS) {
            if (out.size >= MAX_SUGGESTIONS) break
            if (words.none { w -> matchesWord(spaced, w) }) continue
            for (t in targets) {
                val tk = norm(t)
                add(entries.filter { e -> e.keys.any { it.contains(tk) } }.sortedBy { it.nameKo.length })
            }
        }
        return out.values.map { ExerciseSuggestion(it.id, it.nameKo) }
    }

    companion object {
        const val MAX_SUGGESTIONS = 3

        /** 영문 낱말 사전: 기구 이름에 이 낱말(단어 경계)이 있으면 이 종목 이름(한글, 이름에 포함되면 일치)을 후보로. 구체적인 것이 앞 */
        val KEYWORDS: List<Pair<List<String>, List<String>>> = listOf(
            listOf("low row", "seated row", "seated cable row", "iso row", "mid row", "횡 로우") to listOf("시티드 로우"),
            listOf("lat pulldown", "lat pull down", "pulldown", "pull down", "lat pull") to listOf("랫 풀다운"),
            listOf("chest press", "bench press machine") to listOf("체스트 프레스"),
            listOf("incline press") to listOf("인클라인 체스트 프레스", "인클라인"),
            listOf("shoulder press", "overhead press machine") to listOf("숄더 프레스"),
            listOf("leg press") to listOf("레그 프레스"),
            listOf("leg extension") to listOf("레그 익스텐션"),
            listOf("leg curl", "lying curl", "seated curl") to listOf("레그 컬"),
            listOf("pec deck", "pec fly", "chest fly", "butterfly", "fly") to listOf("펙덱 플라이", "플라이"),
            listOf("rear delt", "reverse fly", "reverse pec") to listOf("리버스 펙덱", "리어 델트"),
            listOf("hack squat") to listOf("핵 스쿼트"),
            listOf("smith") to listOf("스미스"),
            listOf("hip thrust") to listOf("힙 쓰러스트"),
            listOf("hip abduction", "abductor") to listOf("힙 어브덕션"),
            listOf("hip adduction", "adductor") to listOf("힙 어덕션"),
            listOf("calf raise", "calf") to listOf("카프 레이즈"),
            listOf("dip") to listOf("딥스", "딥"),
            listOf("bicep curl", "biceps curl", "arm curl", "preacher") to listOf("바이셉 컬", "컬"),
            listOf("tricep", "triceps extension") to listOf("트라이셉"),
            listOf("assisted pull", "assist") to listOf("어시스트"),
            listOf("pullover") to listOf("풀오버"),
            listOf("row") to listOf("로우"),
        )

        private fun matchesWord(spaced: String, w: String): Boolean {
            val ws = w.lowercase()
            return " $spaced ".contains(" $ws ") || (ws.length >= 2 && ws.any { it in '가'..'힣' } && spaced.contains(ws))
        }

        /** 소문자·공백과 기호 제거(한글·영문·숫자만) */
        internal fun norm(s: String): String = s.lowercase().filter { it.isLetterOrDigit() }

        /** 기구 이름에서 제조사·모델 낱말을 뺀다(없으면 그대로) */
        internal fun stripWords(name: String, words: List<String>): String {
            var r = name
            for (w in words) {
                val t = w.trim()
                if (t.isNotEmpty()) r = r.replace(Regex(Regex.escape(t), RegexOption.IGNORE_CASE), " ")
            }
            return r.trim().ifEmpty { name }
        }
    }
}

/** 보이는 종목(기본 제공 + 내 종목, 삭제·합쳐진 것 제외)과 내 별칭으로 만든 후보 찾기 도구 */
fun Transaction.machineMatcher(uid: UUID): MachineMatcher {
    val rows = Exercises.selectAll().where {
        Exercises.deletedAt.isNull() and (Exercises.ownerId.isNull() or (Exercises.ownerId eq uid))
    }.toList()
    val aliases = HashMap<String, MutableList<String>>()
    ExerciseAliases.selectAll().where { ExerciseAliases.userId eq uid }.forEach { a ->
        val target = resolveMergedId(a[ExerciseAliases.exerciseId]).toString()
        aliases.getOrPut(target) { mutableListOf() } += a[ExerciseAliases.name]
    }
    val entries = rows.map { r ->
        val id = r[Exercises.id].toString()
        val ko = r[Exercises.nameKo]
        ExEntry(
            id = id, nameKo = ko,
            keys = (listOf(ko) + aliases[id].orEmpty()).map { MachineMatcher.norm(it) }.filter { it.isNotEmpty() },
            enKey = r[Exercises.nameEn]?.let { MachineMatcher.norm(it) }?.takeIf { it.isNotEmpty() },
        )
    }
    return MachineMatcher(entries)
}
