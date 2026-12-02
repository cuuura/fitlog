// 종목 합치기(contracts/v1.2/gym-machine-stage5-merge.md 6절) 공용 로직.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/dto.dart';
import '../../core/api/merge_dto.dart';
import '../../core/api/analysis_dto.dart' show GymLocation;
import '../../core/auth/auth_controller.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';

/// 합칠 수 있는 내 종목(기본 제공이 아니고 합쳐지지 않은 것).
bool isMergeSource(Exercise e) => !e.builtIn && e.mergedIntoId == null;

/// 합치기 요약 문구("운동 기록 23회 · 69세트, 1RM 2건, 진행 중 프로그램 1개"). 0인 항목은 뺀다.
String mergeCountsText(AppLocalizations l, MergeCounts c) {
  final parts = [
    if (c.sessions > 0 || c.sets > 0) l.mergeCountSessions(c.sessions, c.sets),
    if (c.oneRms > 0) l.mergeCountOneRms(c.oneRms),
    if (c.programs > 0) l.mergeCountPrograms(c.programs),
    if (c.scheduled > 0) l.mergeCountScheduled(c.scheduled),
    if (c.machines > 0) l.mergeCountMachines(c.machines),
  ];
  return parts.isEmpty ? l.mergeCountsNone : parts.join(', ');
}

/// 홈 안내에 쓰는 기구·브랜드 낱말(소문자). 내 종목 이름에 들어 있으면 "기구별로 따로 만든 종목"일 가능성이 크다.
const machineBrandWords = [
  'mag',
  '매그',
  'hammer',
  '해머',
  'technogym',
  '테크노짐',
  'life fitness',
  '라이프피트니스',
  'freemotion',
  '프리모션',
  'panatta',
  '파나타',
  'neptune',
  '넵튠',
  'atlantis',
  '아틀란티스',
  '머신',
  'machine',
];

/// 등록한 기구가 있고 이름에 기구·브랜드 낱말(또는 등록한 기구 이름)이 든 내 종목 하나. 없으면 null.
Exercise? mergeHintCandidate(List<Exercise> exercises, List<GymLocation> locations) {
  final machineNames = {
    for (final loc in locations)
      for (final m in loc.machines)
        if (m.name.trim().length >= 2) m.name.trim().toLowerCase(),
  };
  if (machineNames.isEmpty) return null;
  final words = [...machineBrandWords, ...machineNames];
  for (final e in exercises) {
    if (!isMergeSource(e)) continue;
    final n = e.nameKo.toLowerCase();
    final en = (e.nameEn ?? '').toLowerCase();
    if (words.any((w) => n.contains(w) || (en.isNotEmpty && en.contains(w)))) return e;
  }
  return null;
}

const mergeHintDismissedKey = 'merge_hint_dismissed';

/// 홈 안내를 닫았는지(기기에 저장). 읽기 실패는 "안 닫음".
final mergeHintDismissedProvider = FutureProvider<bool>((ref) async {
  try {
    return (await SharedPreferences.getInstance()).getBool(mergeHintDismissedKey) ?? false;
  } catch (_) {
    return false;
  }
});

Future<void> dismissMergeHint() async {
  try {
    await (await SharedPreferences.getInstance()).setBool(mergeHintDismissedKey, true);
  } catch (_) {}
}

/// 승인 대기 중인 AI 합치기 요청 수. 로그인 상태에서만 묻고, 오류면 0.
final pendingMergeRequestsProvider = FutureProvider<int>((ref) async {
  if (ref.watch(authControllerProvider) != AuthStatus.signedIn) return 0;
  try {
    final list = await ref.watch(exerciseMergeRepositoryProvider).list(status: MergeStatus.PENDING);
    return list.where((m) => m.status == MergeStatus.PENDING).length;
  } catch (_) {
    return 0;
  }
});
