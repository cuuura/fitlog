// 종목–기구 연동 4단계(contracts/v1.2/gym-machine-stage4-ratio.md 4절): 기구별 환산 비율 처방의 앱 쪽 순수 로직.
// - 시작 때의 계획에서 baseWeightKg·machine.ratio·machineNote 를 모아 두는 [PlanRatioInfo](메모리 + 기기 저장소).
// - 기구 변경 때 새 무게 = baseWeightKg × 새 기구 비율 → 새 기구 단계로 내림.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/api/dto.dart' show WeightStepProfile;
import '../../core/weight_steps.dart';
import '../../l10n/gen/app_localizations.dart';
import 'machine_logic.dart';

/// 비율 허용 범위(서버 ratio_override 와 같다).
const double ratioMin = 0.30;
const double ratioMax = 3.00;

/// 비율을 0.01 단위로 맞추고 범위 안으로 자른다.
double clampRatio(double v) => (v.clamp(ratioMin, ratioMax) * 100).round() / 100;

/// 프로그램 회차 시작 때의 계획에서 모은 기구 비율 정보(세션 하나).
class PlanRatioInfo {
  const PlanRatioInfo({
    this.baseWeights = const {},
    this.notes = const {},
    this.selected = const {},
    this.optionRatios = const {},
  });

  /// plannedSetKey → 기준 기구 무게(kg).
  final Map<String, double> baseWeights;

  /// lift 키 → machineNote("FIRST_USE").
  final Map<String, String> notes;

  /// lift 키 → 계획이 고른 기구 id 와 그 비율.
  final Map<String, ({String machineId, MachineRatio ratio})> selected;

  /// lift 키 → 기구 id → 비율(machineOptions).
  final Map<String, Map<String, MachineRatio>> optionRatios;

  bool get isEmpty => baseWeights.isEmpty && notes.isEmpty && selected.isEmpty && optionRatios.isEmpty;

  factory PlanRatioInfo.fromPlan(PlannedWorkout plan) {
    final base = <String, double>{};
    final notes = <String, String>{};
    final selected = <String, ({String machineId, MachineRatio ratio})>{};
    final options = <String, Map<String, MachineRatio>>{};
    for (final e in plan.exercises) {
      for (final s in e.sets) {
        if (s.baseWeightKg != null) base[s.plannedSetKey] = s.baseWeightKg!;
      }
      if (e.machineNote != null) notes[e.key] = e.machineNote!;
      final m = e.machine;
      if (m?.ratio != null) selected[e.key] = (machineId: m!.id, ratio: m.ratio!);
      final opts = {
        for (final o in e.machineOptions)
          if (o.ratio != null) o.id: o.ratio!,
      };
      if (opts.isNotEmpty) options[e.key] = opts;
    }
    return PlanRatioInfo(baseWeights: base, notes: notes, selected: selected, optionRatios: options);
  }

  /// lift 키에서 기구 [machineId]의 계획 시점 비율. 없으면 null.
  MachineRatio? ratioOf(String? liftKey, String machineId) {
    if (liftKey == null) return null;
    final fromOption = optionRatios[liftKey]?[machineId];
    if (fromOption != null) return fromOption;
    final sel = selected[liftKey];
    return sel != null && sel.machineId == machineId ? sel.ratio : null;
  }

  Map<String, Object?> toJson() => {
    if (baseWeights.isNotEmpty) 'b': baseWeights,
    if (notes.isNotEmpty) 'n': notes,
    if (selected.isNotEmpty)
      's': {
        for (final e in selected.entries) e.key: {'id': e.value.machineId, 'r': e.value.ratio.toJson()},
      },
    if (optionRatios.isNotEmpty)
      'o': {
        for (final e in optionRatios.entries) e.key: {for (final r in e.value.entries) r.key: r.value.toJson()},
      },
  };

  static PlanRatioInfo fromJson(Map<String, Object?> j) {
    Map<String, Object?> m(Object? v) => v is Map ? v.cast<String, Object?>() : const {};
    return PlanRatioInfo(
      baseWeights: {
        for (final e in m(j['b']).entries)
          if (e.value is num) e.key: (e.value as num).toDouble(),
      },
      notes: {
        for (final e in m(j['n']).entries)
          if (e.value is String) e.key: e.value as String,
      },
      selected: {
        for (final e in m(j['s']).entries)
          if (MachineRatio.tryFromJson(m(e.value)['r']) case final r? when m(e.value)['id'] is String)
            e.key: (machineId: m(e.value)['id'] as String, ratio: r),
      },
      optionRatios: {
        for (final e in m(j['o']).entries)
          e.key: {
            for (final r in m(e.value).entries)
              r.key: ?MachineRatio.tryFromJson(r.value),
          },
      },
    );
  }
}

/// 세션 id → [PlanRatioInfo]. 시작 때의 계획에서 채우는 메모리 캐시이고, 앱을 껐다 켜면 [PlanRatioStore]에서 다시 읽는다.
final planRatioInfoProvider = Provider<Map<String, PlanRatioInfo>>((ref) => {});

/// 한 세션의 계획 비율 정보(없으면 null). 메모리에 없으면 기기 저장소에서 읽는다.
final sessionRatioInfoProvider = FutureProvider.family<PlanRatioInfo?, String>((ref, sessionId) async {
  final cache = ref.read(planRatioInfoProvider);
  final mem = cache[sessionId];
  if (mem != null) return mem;
  final loaded = await PlanRatioStore.load(sessionId);
  if (loaded != null) cache[sessionId] = loaded;
  return loaded;
});

/// 세션 시작 때의 [PlanRatioInfo]를 기기 저장소(SharedPreferences)에 둔다. 최근 [keep]개 세션만 남긴다.
class PlanRatioStore {
  const PlanRatioStore._();
  static const prefsKey = 'plan_ratio_v1';
  static const keep = 20;

  static Future<Map<String, Object?>> _readAll() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(prefsKey);
      if (raw == null) return {};
      final d = jsonDecode(raw);
      return d is Map ? d.cast<String, Object?>() : {};
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(String sessionId, PlanRatioInfo info) async {
    if (info.isEmpty) return;
    try {
      final all = await _readAll();
      all.remove(sessionId);
      all[sessionId] = info.toJson();
      while (all.length > keep) {
        all.remove(all.keys.first);
      }
      final p = await SharedPreferences.getInstance();
      await p.setString(prefsKey, jsonEncode(all));
    } catch (_) {}
  }

  static Future<PlanRatioInfo?> load(String sessionId) async {
    final m = (await _readAll())[sessionId];
    if (m is! Map) return null;
    try {
      return PlanRatioInfo.fromJson(m.cast<String, Object?>());
    } catch (_) {
      return null;
    }
  }
}

/// 기구 [machineId]의 종목 [exerciseId] 비율. 장소 캐시(서버가 계산한 값, 비율을 고치면 곧바로 반영) → 계획 시점 값 순.
/// 둘 다 없으면 null(옛 서버·바벨·기구 없음).
MachineRatio? resolveMachineRatio({
  required String? machineId,
  required String exerciseId,
  required List<GymLocation> locations,
  PlanRatioInfo? plan,
  String? liftKey,
}) {
  if (machineId == null) return null;
  final found = locateMachine(locations, machineId)?.machine.ratioFor(exerciseId);
  return found ?? plan?.ratioOf(liftKey, machineId);
}

/// 기구 고르기 행의 짧은 비율 글: "기준 대비 85%" · "직접 85%" · "기준 기구" · "비율 모름". 비율이 없거나 NONE 이면 null.
String? machineRatioShort(AppLocalizations l, MachineRatio? r) {
  if (r == null || r.isNone) return null;
  if (r.isBase) return l.machRatioBase;
  if (r.isUnknown) return l.machRatioUnknown;
  return r.isManual ? l.machRatioManual(r.percent) : l.machRatioVs(r.percent);
}

/// 장소 상세 기구 카드의 연결 종목 한 줄: "랫풀다운 · 기준 대비 85% (자동, 기록 4회)". 비율이 없거나 NONE 이면 null.
String? machineRatioLine(AppLocalizations l, String name, MachineRatio? r) {
  if (r == null || r.isNone) return null;
  if (r.isBase) return l.machRatioLineBase(name);
  if (r.isUnknown) return l.machRatioLineUnknown(name);
  if (r.isManual) return l.machRatioLineManual(name, r.percent);
  final n = r.basisSessions;
  return n == null ? l.machRatioLineAutoNoCount(name, r.percent) : l.machRatioLineAuto(name, r.percent, n);
}

/// 기구 변경 새 무게: [baseKg] × [ratio] 를 새 기구 단계([profile])로 내림. 단계가 없으면 0.5kg 단위로 내린다.
double ratioWeightKg(double baseKg, double ratio, WeightStepProfile? profile) {
  final raw = baseKg * ratio;
  if (profile != null) {
    final floored = floorToStepKg(profile, raw);
    if (floored != null) return floored;
  }
  return ((raw / 0.5) + 1e-9).floorToDouble() * 0.5;
}
