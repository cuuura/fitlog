package com.fitlog.program.history

/**
 * 프로그램·인스턴스 변경 주체(contracts/v1.2/program-history.md 0절). 쓰기 함수에 인자로 넘긴다(전역 상태 없음).
 * kind: USER | AI | TRAINER | SYSTEM. label: AI 클라이언트 이름·트레이너 표시 이름. reason: override 사유·restore 등(200자)
 */
data class ChangeActor(val kind: Kind, val label: String? = null, val reason: String? = null) {
    enum class Kind { USER, AI, TRAINER, SYSTEM }

    fun withReason(r: String?): ChangeActor = if (r == null) this else copy(reason = r.take(200))

    companion object {
        val USER = ChangeActor(Kind.USER)
        val SYSTEM = ChangeActor(Kind.SYSTEM)
        fun ai(clientName: String?, reason: String? = null) = ChangeActor(Kind.AI, clientName?.take(60), reason?.take(200))
        fun trainer(label: String?) = ChangeActor(Kind.TRAINER, label?.take(60))
    }
}
