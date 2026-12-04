// 기록 탭 달력에 올릴 프로그램 예정 회차(서버가 준 날짜 + 밀기 회차의 예상 날짜). 진행 중 프로그램마다 계획을 한 번 받아 범위로 자른다.
// 실패·로딩 중에는 빈 결과라서 달력은 기존 표시만으로 그대로 동작한다.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/program_dto.dart';
import '../../core/clock.dart';
import '../../data/providers.dart';
import '../../domain/repositories.dart' show InstancePlan;
import '../session/session_controller.dart' show planItemsProvider;
import 'calendar_logic.dart';
import 'plan_dates.dart';

/// 서버가 한 번에 주는 계획 회차 수의 상한(GET plan count 1~84).
const kCalendarPlanMaxCount = 84;

/// 요청 회차 수는 이 값들로만 올림해 달/주를 넘겨도 같은 응답을 재사용한다.
const kCalendarPlanBuckets = [42, 84];

/// 날짜가 있는 프로그램 예정 회차 하나.
class DatedPlan {
  const DatedPlan(this.instance, this.plan, {this.estimated = false});
  final Instance instance;
  final PlannedWorkout plan;

  /// 서버가 준 날짜가 아니라 요일·간격으로 어림한 날짜인가(밀기 방식).
  final bool estimated;
}

/// 오늘부터 [daysAhead]일 뒤까지 덮는 데 필요한 회차 수를 버킷으로 올림한 값.
int calendarPlanCount(Instance i, int daysAhead) {
  final d = daysAhead < 0 ? 0 : daysAhead;
  final need = i.skipPolicy == SkipPolicy.FIXED_DATE ? d + 1 : (d / planGapDays(i, const [])).ceil() + 1;
  for (final b in kCalendarPlanBuckets) {
    if (need <= b) return b;
  }
  return kCalendarPlanMaxCount;
}

/// (인스턴스, 회차 수)별 계획. 성공한 것만 캐시에 남기고(실패는 다음 구독 때 다시 시도),
/// 인스턴스의 진행(seq)·상태·다음 회차 날짜가 바뀌면(계획 캐시 갱신) 다시 받는다.
final instanceDatedPlanProvider = FutureProvider.autoDispose
    .family<List<PlannedWorkout>, ({String id, int count})>((ref, k) async {
  ref.watch(planItemsProvider.select((a) => [
        for (final p in a.value ?? const <InstancePlan>[])
          if (p.instance.id == k.id)
            '${p.instance.status}|${p.instance.state.seq}|${p.next?.planSeq}|${p.next?.scheduledDate}',
      ].join(',')));
  final plan = await ref.read(programRepositoryProvider).plan(k.id, count: k.count);
  ref.keepAlive();
  return plan;
});

/// [first]~[last] 안의, 오늘 이후 날짜가 있는 프로그램 예정 회차(날짜별). 로딩·오류는 빈 칸으로 본다.
final plannedProgramSessionsProvider = Provider.autoDispose
    .family<Map<DateTime, List<DatedPlan>>, ({DateTime first, DateTime last})>((ref, r) {
  final today = dateOnly(ref.watch(clockProvider)().toLocal());
  final out = <DateTime, List<DatedPlan>>{};
  if (r.last.isBefore(today)) return out;
  final days = r.last.difference(today).inDays;
  for (final p in ref.watch(planItemsProvider).value ?? const <InstancePlan>[]) {
    if (p.instance.status != InstanceStatus.ACTIVE) continue;
    final plan = ref
            .watch(instanceDatedPlanProvider((id: p.instance.id, count: calendarPlanCount(p.instance, days))))
            .value ??
        const <PlannedWorkout>[];
    for (final e in datedPlan(p.instance, plan, today)) {
      final d = e.date;
      if (d.isBefore(today) || d.isBefore(r.first) || d.isAfter(r.last)) continue;
      out.putIfAbsent(d, () => []).add(DatedPlan(p.instance, e.plan, estimated: e.estimated));
    }
  }
  for (final l in out.values) {
    l.sort((a, b) => a.plan.planSeq.compareTo(b.plan.planSeq));
  }
  return out;
});
