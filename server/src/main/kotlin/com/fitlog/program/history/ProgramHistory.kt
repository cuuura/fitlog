package com.fitlog.program.history

import com.fitlog.engine.ProgramCalculator
import org.jetbrains.exposed.sql.Transaction
import java.util.UUID

// STUB: 다른 갈래가 구현, 병합 시 교체

internal fun Transaction.listProgramRevisions(uid: UUID, programId: UUID, limit: Int): List<ProgramRevisionView> =
    TODO("program side")

internal fun Transaction.getProgramRevision(uid: UUID, programId: UUID, revision: Int): ProgramRevisionView =
    TODO("program side")

internal fun Transaction.restoreProgramRevision(
    engine: ProgramCalculator, uid: UUID, programId: UUID, revision: Int, apply: ApplyTarget?, expectedRevision: Int?, actor: ChangeActor,
    onApplied: (Transaction.(UUID, com.fitlog.program.instance.Instance) -> Unit)? = null,
): ProgramUpdateResult = TODO("program side")

class RevisionConflict(val currentRevision: Int, val expectedRevision: Int) : RuntimeException("revision conflict")
