// 회차 미리보기 화면용 조회: 인스턴스 화면 데이터(앞 5회차)에 없는 먼 회차(달력에서 고른 날)도 찾아 준다.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'program_common.dart' show LiftRef;
import 'programs_providers.dart';

const _kPlanMaxCount = 84;

/// [seq]번 회차를 담은 [InstanceView]. 앞 회차 목록에 있으면 그대로, 없으면 필요한 만큼 계획을 더 받아 그 회차만 담는다.
/// 못 찾으면 원래 view를 돌려준다(화면이 "다음 회차 없음"을 보인다).
final plannedSessionViewProvider =
    FutureProvider.autoDispose.family<InstanceView, ({String id, int seq})>((ref, k) async {
  final view = await ref.watch(instanceViewProvider(k.id).future);
  if (view.plan.any((w) => w.planSeq == k.seq)) return view;
  final first = view.plan.isEmpty ? (view.instance.state.seq ?? 0) + 1 : view.plan.first.planSeq;
  final count = k.seq - first + 1;
  if (count < 1 || count > _kPlanMaxCount) return view;
  final plan = await ref.read(programRepositoryProvider).plan(k.id, count: count);
  final w = plan.where((p) => p.planSeq == k.seq).firstOrNull;
  if (w == null) return view;
  final exRepo = ref.read(exerciseRepositoryProvider);
  final names = Map<String, LiftRef>.of(view.exerciseNames);
  for (final e in w.exercises) {
    final id = e.exerciseId;
    if (id != null && !names.containsKey(id)) names[id] = LiftRef(await exRepo.byId(id), id);
  }
  return InstanceView(
    instance: view.instance,
    program: view.program,
    lifts: view.lifts,
    plan: [w],
    accessories: view.accessories,
    exerciseNames: names,
  );
});
