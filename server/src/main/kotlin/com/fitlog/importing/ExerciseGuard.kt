package com.fitlog.importing

import java.util.UUID

/**
 * contracts/v1.2/gym-machine-stage2.md 3-3절: MCP(AI) 경로의 새 종목 생성 가드.
 * "기구·브랜드·그립이 다른 것"은 새 종목이 아니라 기본 종목 + 기구다. 새 종목 이름이 기존 종목 이름을 품고 앞뒤에 낱말이 붙었거나
 * 알려진 브랜드·기구 낱말이 있으면 만들지 않고 EXERCISE_LOOKS_LIKE_MACHINE 충돌로 되묻는다.
 *
 * 보수적으로 맞춘다: (1) 새 이름이 보이는 기존 종목 이름과 같으면(공백·대소문자 무시) 가드 대상이 아니다
 * ('스미스 머신 스쿼트' 같은 기본 종목은 그대로 쓰임). (2) 제안할 기존 종목(이름이 새 이름 안에 들어 있는 것)이 없으면 가드하지 않는다.
 * (3) 기존 종목 이름이 너무 짧으면(한글 3자·영문 포함 4자 미만, 브랜드 낱말이 있으면 2자·3자) 우연히 들어 있는 것으로 보고 무시한다.
 */
internal object ExerciseGuard {
    /** 한글 브랜드·기구 낱말(공백 무시 부분 일치). 서버 상수 — 바꾸려면 배포 */
    val KO_WORDS = listOf("해머", "사이벡스", "라이프피트니스", "테크노짐", "매트릭스", "프리코", "너틸러스", "머신", "스미스")

    /** 영문 브랜드·기구 낱말(공백 무시 부분 일치, 소문자). 'life fitness' 는 'lifefitness' */
    val EN_WORDS = listOf("hammer", "cybex", "lifefitness", "technogym", "matrix", "precor", "nautilus", "machine", "smith")

    /** 짧아서 낱말 단위로만 맞추는 영문 낱말 */
    val EN_TOKENS = listOf("mag")

    class Row(val id: UUID, val ownerId: UUID?, val nameKo: String, val nameEn: String?)

    class Hit(val exerciseId: UUID, val exerciseName: String, val machineName: String)

    private fun norm(s: String) = s.lowercase().filter { it.isLetterOrDigit() }

    private fun hasBrand(name: String): Boolean {
        val n = norm(name)
        if (KO_WORDS.any { n.contains(it) } || EN_WORDS.any { n.contains(it) }) return true
        val tokens = name.lowercase().split(Regex("[^a-z0-9가-힣]+")).filter { it.isNotEmpty() }
        return EN_TOKENS.any { it in tokens }
    }

    private fun hasLatin(s: String) = s.any { it in 'a'..'z' }

    fun check(nameKo: String, nameEn: String?, visible: List<Row>): Hit? {
        for (name in listOfNotNull(nameKo, nameEn)) {
            val nn = norm(name)
            if (nn.isEmpty()) continue
            if (visible.any { r -> norm(r.nameKo) == nn || (r.nameEn != null && norm(r.nameEn) == nn) }) return null
        }
        for (name in listOfNotNull(nameKo, nameEn)) {
            val nn = norm(name)
            if (nn.isEmpty()) continue
            val brand = hasBrand(name)
            val hits = visible.flatMap { r ->
                listOfNotNull(r.nameKo, r.nameEn).mapNotNull { key ->
                    val k = norm(key)
                    val min = (if (hasLatin(k)) 4 else 3) - (if (brand) 1 else 0)
                    if (k.length >= min && k != nn && nn.contains(k)) Triple(r, key, k.length) else null
                }
            }
            val best = hits.sortedWith(
                compareByDescending<Triple<Row, String, Int>> { it.third }.thenBy { it.first.ownerId != null }.thenBy { it.first.id },
            ).firstOrNull() ?: continue
            return Hit(best.first.id, best.first.nameKo, name.trim().take(40))
        }
        return null
    }
}
