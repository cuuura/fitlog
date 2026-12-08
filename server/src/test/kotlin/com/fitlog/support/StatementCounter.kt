package com.fitlog.support

import org.jetbrains.exposed.sql.Transaction
import org.jetbrains.exposed.sql.statements.GlobalStatementInterceptor
import org.jetbrains.exposed.sql.statements.StatementContext
import org.jetbrains.exposed.sql.statements.expandArgs
import java.util.concurrent.CopyOnWriteArrayList

/** 테스트용 SQL 문장 수 세기(ServiceLoader 로 등록). [capture] 블록 안에서 실행된 모든 Exposed 문장을 모은다 */
class StatementCounter : GlobalStatementInterceptor {
    override fun beforeExecution(transaction: Transaction, context: StatementContext) {
        sink?.add(context.expandArgs(transaction).take(160))
    }

    companion object {
        @Volatile private var sink: CopyOnWriteArrayList<String>? = null

        suspend fun capture(block: suspend () -> Unit): List<String> {
            val list = CopyOnWriteArrayList<String>()
            sink = list
            try { block() } finally { sink = null }
            return list.toList()
        }
    }
}
