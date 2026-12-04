// 웹 계획 화면(이번 주·계획 달력)이 같이 쓰는 데이터 층.
// 진행 중 인스턴스와 계획(GET plan, 최대 84회차=12주), 예정 운동(로컬 DB), 끝난 세션(로컬 DB)을 합친다.
// 프로그램 회차 날짜 옮기기는 contracts/v1.5/plan-move.md(PUT·DELETE plan/{planSeq}/date).
import '../../calendar/plan_dates.dart' show weekdayNumber;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/dto.dart';
import '../../../core/api/program_dto.dart';
import '../../../core/clock.dart';
import '../../../data/providers.dart';
import '../../calendar/calendar_logic.dart';
import '../../scheduled/scheduled_logic.dart';

/// 서버가 한 번에 주는 계획 회차 수의 상한(GET plan count 1~84, v1.5). 하루 최대 1회 기준 12주.
const kWebPlanMaxCount = 84;

/// 웹 계획 달력이 볼 수 있는 가장 먼 날짜까지의 일수(12주).
const kWebPlanMaxDays = 84;

/// 이번 주 화면이 요청하는 기간(일). 오늘부터 이만큼 뒤까지의 회차를 받는다.
const kWebWeekHorizonDays = 14;

/// 계획을 아무리 짧게 받아도 최소 이만큼은 받는다(이전 동작과 같음).
const kWebPlanMinCount = 8;

/// 오늘부터 [horizonDays]일 뒤까지 덮으려면 받아야 하는 회차 수.
/// FIXED_DATE는 하루 최대 1회라 일수+1, SHIFT는 회차 사이 간격([shiftGapDays])만큼 성기게 잡힌다.
int webPlanCountFor(Instance i, int horizonDays) {
  final days = horizonDays.clamp(0, kWebPlanMaxDays);
  final n = i.skipPolicy == SkipPolicy.FIXED_DATE ? days + 1 : (days / shiftGapDays(i)).ceil() + 1;
  return n.clamp(kWebPlanMinCount, kWebPlanMaxCount);
}

enum WebPlanKind { scheduled, program }

/// 계획 줄의 세트 하나(무게·횟수 표시용).
class WebSetLine {
  const WebSetLine({this.weightKg, this.reps, this.repsMax, this.isAmrap = false, this.isWarmup = false, this.durationSec});
  final double? weightKg;
  final int? reps;
  final int? repsMax;
  final bool isAmrap;
  final bool isWarmup;
  final int? durationSec;
}

/// 계획의 종목 하나. 종목을 아직 고르지 않은 슬롯이면 [exerciseId]가 null이고 [fallbackName]을 쓴다.
class WebExerciseLine {
  const WebExerciseLine({this.exerciseId, required this.fallbackName, required this.accessory, required this.sets});
  final String? exerciseId;
  final String fallbackName;
  final bool accessory;
  final List<WebSetLine> sets;

  Iterable<WebSetLine> get workSets => sets.where((s) => !s.isWarmup);

  /// 가장 무거운 작업 세트(없으면 null).
  WebSetLine? get topSet {
    WebSetLine? best;
    for (final s in workSets) {
      if (best == null || (s.weightKg ?? 0) > (best.weightKg ?? 0)) best = s;
    }
    return best;
  }
}

/// 달력·주간 표에 올라가는 계획 한 건(프로그램 회차 또는 예정 운동).
class WebPlanEntry {
  const WebPlanEntry({
    required this.date,
    required this.kind,
    required this.id,
    required this.title,
    required this.dayName,
    required this.lines,
    this.estimated = false,
    this.planned,
    this.instance,
    this.scheduled,
  });

  final DateTime date;
  final WebPlanKind kind;

  /// 프로그램: "인스턴스id:planSeq", 예정: 예정 id.
  final String id;

  /// 프로그램 이름 또는 예정 운동 제목.
  final String title;

  /// 프로그램의 날 이름(예정 운동은 빈 문자열).
  final String dayName;
  final List<WebExerciseLine> lines;

  /// 날짜가 없는 프로그램(SHIFT)이라 오늘부터 순서대로 추정한 날짜인가.
  final bool estimated;
  final PlannedWorkout? planned;
  final Instance? instance;
  final ScheduledView? scheduled;

  bool get isProgram => kind == WebPlanKind.program;

  /// 사용자가 이 프로그램 회차의 날짜를 옮겼는가(plan-move.md).
  bool get moved => planned?.moved ?? false;

  ScheduledStatus? get status => scheduled?.status;

  /// "3주 2일" 같은 위치 표시에 쓰는 (주, 날) 번호. 예정 운동이면 null.
  ({int week, int day})? get position => planned == null ? null : (week: planned!.week, day: planned!.dayIndex + 1);

  /// 주요 종목: 보조운동이 아닌 종목 앞 두 개(없으면 모든 종목 앞 두 개).
  List<WebExerciseLine> get mainLines {
    final main = lines.where((l) => !l.accessory).toList();
    return (main.isEmpty ? lines : main).take(2).toList();
  }

  /// 첫 주요 종목의 가장 무거운 세트.
  ({WebExerciseLine line, WebSetLine set})? get topSet {
    for (final l in mainLines) {
      final s = l.topSet;
      if (s != null) return (line: l, set: s);
    }
    return null;
  }

  /// 디로드 주인가(단계 이름·키에 디로드/deload가 들어 있으면).
  bool get isDeload {
    final p = planned;
    if (p == null) return false;
    final t = '${p.phaseKey ?? ''} ${p.phaseName ?? ''}'.toLowerCase();
    return t.contains('deload') || t.contains('디로드');
  }
}

/// 진행 중 인스턴스와 앞으로의 계획.
class WebInstancePlan {
  const WebInstancePlan(this.instance, this.plan);
  final Instance instance;
  final List<PlannedWorkout> plan;
}

/// ACTIVE 인스턴스와 각자의 계획. 인자 = 오늘부터 몇 일 뒤까지 덮을지([webPlanCountFor]로 회차 수가 정해진다).
/// 한 인스턴스의 계획을 못 받으면 그것만 빈 계획으로 둔다.
final webInstancePlansProvider = FutureProvider.autoDispose.family<List<WebInstancePlan>, int>((ref, horizonDays) async {
  final repo = ref.watch(programRepositoryProvider);
  final all = await repo.listInstances(status: InstanceStatus.ACTIVE);
  final out = <WebInstancePlan>[];
  for (final i in all) {
    if (i.status != InstanceStatus.ACTIVE) continue;
    List<PlannedWorkout> plan;
    try {
      plan = await repo.plan(i.id, count: webPlanCountFor(i, horizonDays));
    } catch (_) {
      plan = const [];
    }
    out.add(WebInstancePlan(i, plan));
  }
  return out;
}, retry: (_, _) => null);

/// 계획 줄 목록(프로그램).
List<WebExerciseLine> linesOfPlanned(PlannedWorkout w) => [
  for (final e in w.exercises)
    WebExerciseLine(
      exerciseId: e.exerciseId,
      fallbackName: e.slot?.label ?? e.key,
      accessory: e.accessory,
      sets: [
        for (final s in e.sets)
          WebSetLine(
            weightKg: s.targetWeightKg,
            reps: s.targetDurationSec != null ? null : s.targetReps,
            repsMax: s.targetRepsMax,
            isAmrap: s.isAmrap,
            isWarmup: s.isWarmup,
            durationSec: s.targetDurationSec,
          ),
      ],
    ),
];

/// 계획 줄 목록(예정 운동).
List<WebExerciseLine> linesOfScheduled(ScheduledWorkout w) => [
  for (final it in w.items)
    WebExerciseLine(
      exerciseId: it.exerciseId,
      fallbackName: it.exerciseId,
      accessory: false,
      sets: [
        for (final s in it.sets)
          WebSetLine(
            weightKg: s.targetWeightKg,
            reps: s.targetDurationSec != null ? null : s.targetReps,
            repsMax: s.targetRepsMax,
            isWarmup: s.isWarmup,
            durationSec: s.targetDurationSec,
          ),
      ],
    ),
];

/// SHIFT 프로그램의 회차 사이 간격(일). 정의의 주당 날 수에서 구하고, 모르면 3일 프로그램으로 본다.
int shiftGapDays(Instance i) {
  final days = (i.definition?['days'] as List?)?.length ?? 3;
  final perWeek = days.clamp(1, 7);
  return (7 / perWeek).floor().clamp(1, 7);
}

/// 인스턴스 정의 사본의 days[dayIndex].weekday(MON~SUN, 앞 세 글자로 비교)를 DateTime.weekday(1=월)로. 없으면 null.
int? dayWeekday(Instance i, int dayIndex) {
  final days = i.definition?['days'] as List?;
  if (days == null || dayIndex < 0 || dayIndex >= days.length) return null;
  final day = days[dayIndex];
  final w = day is Map ? day['weekday'] : null;
  if (w is! String || w.length < 3) return null;
  const names = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  final k = names.indexOf(w.substring(0, 3).toUpperCase());
  return k < 0 ? null : k + 1;
}

/// 진행 중 프로그램의 계획을 날짜가 있는 항목으로 푼다.
/// FIXED_DATE는 서버가 준 예정일, 날짜가 없으면(SHIFT) 직전 항목 날짜(없으면 오늘)에서 [shiftGapDays]만큼 뒤로 추정하되 오늘보다 앞서지 않게 한다(estimated).
/// 사용자가 옮긴 회차는 SHIFT여도 서버가 날짜를 주므로 추정이 아니다(moved).
List<WebPlanEntry> programEntries(List<WebInstancePlan> plans, DateTime today) {
  final t = dateOnly(today);
  final out = <WebPlanEntry>[];
  for (final ip in plans) {
    final gap = shiftGapDays(ip.instance);
    DateTime? prev;
    for (final w in ip.plan) {
      final fixed = w.scheduledDate;
      final DateTime date;
      final bool estimated;
      if (fixed != null) {
        date = dateOnly(fixed);
        estimated = false;
      } else {
        // 날마다 요일이 정해져 있으면(정의 days[].weekday, 진행에서 바꾼 요일 포함) 직전 항목 다음 날부터 그 요일을 찾는다.
        final wd = weekdayNumber(w.weekday) ?? dayWeekday(ip.instance, w.dayIndex);
        if (wd != null) {
          var d = prev == null ? t : DateTime(prev.year, prev.month, prev.day + 1);
          if (d.isBefore(t)) d = t;
          while (d.weekday != wd) {
            d = DateTime(d.year, d.month, d.day + 1);
          }
          date = d;
        } else {
          final base = prev == null ? t : DateTime(prev.year, prev.month, prev.day + gap);
          date = base.isBefore(t) ? t : base;
        }
        estimated = true;
      }
      prev = date;
      out.add(
        WebPlanEntry(
          date: date,
          kind: WebPlanKind.program,
          id: '${ip.instance.id}:${w.planSeq}',
          title: ip.instance.name,
          dayName: w.dayName,
          lines: linesOfPlanned(w),
          estimated: estimated,
          planned: w,
          instance: ip.instance,
        ),
      );
    }
  }
  return out;
}

/// 예정 운동 보기들을 항목으로 바꾼다. 날짜를 못 읽는 것은 뺀다.
List<WebPlanEntry> scheduledEntries(Iterable<ScheduledView> views) {
  final out = <WebPlanEntry>[];
  for (final v in views) {
    final d = parsePlannedDate(v.workout.plannedDate);
    if (d == null) continue;
    out.add(
      WebPlanEntry(
        date: d,
        kind: WebPlanKind.scheduled,
        id: v.id,
        title: v.workout.title,
        dayName: '',
        lines: linesOfScheduled(v.workout),
        scheduled: v,
      ),
    );
  }
  return out;
}

/// 날짜별로 묶는다(키는 시간 없는 로컬 날짜). 같은 날은 예정 운동이 먼저.
Map<DateTime, List<WebPlanEntry>> entriesByDay(Iterable<WebPlanEntry> entries) {
  final out = <DateTime, List<WebPlanEntry>>{};
  for (final e in entries) {
    out.putIfAbsent(dateOnly(e.date), () => []).add(e);
  }
  for (final l in out.values) {
    l.sort((a, b) => a.kind.index.compareTo(b.kind.index));
  }
  return out;
}

/// 오늘(로컬 날짜).
final webTodayProvider = Provider.autoDispose<DateTime>((ref) => dateOnly(ref.watch(clockProvider)().toLocal()));

/// 끝난 세션 하나의 요약(주간 표의 완료 줄용). 세션 상세는 로컬 DB에서 읽는다.
class WebSessionInfo {
  const WebSessionInfo({
    this.verdict,
    this.instanceId,
    this.mainExerciseIds = const [],
    this.topWeightKg,
    this.topReps,
    this.topExerciseId,
  });

  /// 목표 횟수가 있는 끝낸 작업 세트가 모두 목표 이상이면 true, 하나라도 못 채우면 false, 목표가 없으면 null.
  final bool? verdict;
  final String? instanceId;

  /// 보조운동이 아닌 종목 앞 두 개(없으면 모든 종목 앞 두 개).
  final List<String> mainExerciseIds;
  final double? topWeightKg;
  final int? topReps;
  final String? topExerciseId;
}

final webSessionInfoProvider = FutureProvider.autoDispose.family<WebSessionInfo?, String>((ref, sessionId) async {
  final s = await ref.watch(sessionRepositoryProvider).watchSession(sessionId).first;
  if (s == null) return null;
  var judged = 0;
  var ok = true;
  double? topW;
  int? topR;
  String? topEx;
  for (final e in s.exercises) {
    for (final set in e.sets) {
      if (set.isWarmup || set.completedAt == null) continue;
      final target = set.targetReps;
      if (target != null && target > 0) {
        judged++;
        if ((set.reps ?? 0) < target) ok = false;
      }
      final w = set.weightKg;
      if (w != null && w > (topW ?? 0)) {
        topW = w;
        topR = set.reps;
        topEx = e.exerciseId;
      }
    }
  }
  final main = [for (final e in s.exercises) if (!e.accessory) e.exerciseId];
  return WebSessionInfo(
    verdict: judged == 0 ? null : ok,
    instanceId: s.programInstanceId,
    mainExerciseIds: (main.isEmpty ? [for (final e in s.exercises) e.exerciseId] : main).take(2).toList(),
    topWeightKg: topW,
    topReps: topR,
    topExerciseId: topEx,
  );
});
