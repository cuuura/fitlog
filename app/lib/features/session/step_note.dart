// 운동 카드의 "계산 57kg → 50kg · 짐박스 강남 · 라잉 레그컬" 한 줄: 중량 단계(기구·덤벨)로 처방 무게가 내려간 세트의 출처 표시.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';

/// 계획 세트 하나의 단계 적용 기록.
class PlanStepNote {
  const PlanStepNote({required this.rawKg, required this.targetKg, required this.label});
  final double rawKg;
  final double targetKg;
  final String label;
}

/// 세션 id → plannedSetKey → 단계 기록. 시작 때의 계획에서 채우는 메모리 캐시(앱을 껐다 켜면 사라진다).
final planStepNotesProvider = Provider<Map<String, Map<String, PlanStepNote>>>((ref) => {});

/// 계획에서 단계 출처가 있는 세트(rawWeightKg·targetWeightKg·stepLabel 모두 있음)만 모은다.
Map<String, PlanStepNote> stepNotesOf(PlannedWorkout plan) => {
  for (final e in plan.exercises)
    for (final s in e.sets)
      if (s.stepLabel != null && s.rawWeightKg != null && s.targetWeightKg != null)
        s.plannedSetKey: PlanStepNote(rawKg: s.rawWeightKg!, targetKg: s.targetWeightKg!, label: s.stepLabel!),
};

/// 이 종목의 표시할 기록: 아직 안 끝낸 첫 세트의 것, 없으면 첫 기록.
PlanStepNote? stepNoteFor(SessionExercise se, Map<String, PlanStepNote>? notes) {
  if (notes == null || notes.isEmpty) return null;
  PlanStepNote? first;
  for (final w in se.sets) {
    final n = w.plannedSetKey == null ? null : notes[w.plannedSetKey];
    if (n == null) continue;
    first ??= n;
    if (w.completedAt == null) return n;
  }
  return first;
}

/// "계산 57kg → 50kg · 짐박스 강남 · 라잉 레그컬". [machineChosen]이면(카드에 기구 칩이 있으면) 장소·기구 이름은
/// 칩과 겹치므로 빼고 "계산 57kg → 50kg"만 남긴다(종목–기구 연동 2단계).
String stepNoteLine(AppLocalizations l, PlanStepNote n, WeightUnit unit, {bool machineChosen = false}) =>
    machineChosen
        ? l.sessionStepLineShort(Units.format(n.rawKg, unit), Units.format(n.targetKg, unit))
        : l.sessionStepLine(Units.format(n.rawKg, unit), Units.format(n.targetKg, unit), n.label);
