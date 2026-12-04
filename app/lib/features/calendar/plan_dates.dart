// 프로그램 계획 회차에 날짜를 붙이는 순수 함수(기록 달력·웹 계획 공용 규칙, contracts/v1.2/instance-weekdays.md 5절).
import '../../core/api/program_dto.dart';
import 'calendar_logic.dart';

/// 날짜가 붙은 계획 회차 하나. [estimated]면 서버가 준 날짜가 아니라 앱이 요일·간격으로 어림한 날짜다.
class PlanDate {
  const PlanDate(this.plan, this.date, this.estimated);
  final PlannedWorkout plan;
  final DateTime date;
  final bool estimated;
}

const _weekdayCodes = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

/// MON~SUN(앞 세 글자)을 DateTime.weekday(1=월)로. 모르면 null.
int? weekdayNumber(String? code) {
  if (code == null || code.length < 3) return null;
  final k = _weekdayCodes.indexOf(code.substring(0, 3).toUpperCase());
  return k < 0 ? null : k + 1;
}

/// 회차의 요일: 서버가 계획에 실어 준 값 우선, 없으면 인스턴스 정의 사본의 days[dayIndex].weekday.
int? planWeekday(Instance i, PlannedWorkout w) {
  final direct = weekdayNumber(w.weekday);
  if (direct != null) return direct;
  final days = i.definition?['days'] as List?;
  if (days == null || w.dayIndex < 0 || w.dayIndex >= days.length) return null;
  final day = days[w.dayIndex];
  final v = day is Map ? day['weekday'] : null;
  return v is String ? weekdayNumber(v) : null;
}

/// 한 주에 하는 회차 수. 계획에서 같은 (사이클, 주, 단계)에 든 회차 수 중 가장 큰 값을 쓴다
/// (단계마다 날 키가 다른 프로그램은 정의의 날 수가 주당 횟수보다 많다). 계획으로 알 수 없으면 정의의 날 수, 그것도 없으면 3.
int sessionsPerWeek(Instance i, List<PlannedWorkout> plan) {
  final groups = <String, int>{};
  for (final w in plan) {
    final k = '${w.cycle}|${w.week}|${w.phaseKey ?? ''}';
    groups[k] = (groups[k] ?? 0) + 1;
  }
  var n = 0;
  for (final v in groups.values) {
    if (v > n) n = v;
  }
  // 계획이 한 주도 못 채우면(받은 회차가 적으면) 정의의 날 수로 본다
  if (groups.length < 2) {
    final days = (i.definition?['days'] as List?)?.length;
    if (days != null && (n == 0 || days < 8)) n = days > n ? days : n;
  }
  if (n == 0) n = 3;
  return n.clamp(1, 7);
}

/// 밀기(SHIFT) 프로그램의 회차 사이 평균 간격(일). 조회할 회차 수를 어림할 때 쓴다.
int planGapDays(Instance i, List<PlannedWorkout> plan) => (7 / sessionsPerWeek(i, plan)).floor().clamp(1, 7);

/// 계획 회차마다 날짜를 정한다. 서버가 준 예정일(날짜 고정·옮긴 날짜·미래 시작일)은 그대로 쓰고,
/// 날짜가 없으면(밀기) 서버가 준 예상일(expectedDate)을 쓴다(오늘보다 앞이면 오늘, 추정 표시).
/// 예상일도 없으면(구버전 서버) 직전 회차 다음 날부터 그 날의 요일을 찾는다. 요일이 없으면 한 주에 [sessionsPerWeek]번이 되도록
/// 고르게 띄운다(주 4회면 1·2·2·2일 간격). 매일 하는 것처럼 보이면 안 된다.
/// 추정 날짜는 [today]보다 앞서지 않는다.
List<PlanDate> datedPlan(Instance i, List<PlannedWorkout> plan, DateTime today) {
  final t = dateOnly(today);
  final perWeek = sessionsPerWeek(i, plan);
  final out = <PlanDate>[];
  DateTime? prev;
  var k = 0; // 요일 없이 어림한 회차 수
  for (final w in plan) {
    final fixed = w.scheduledDate;
    final DateTime date;
    if (fixed != null) {
      date = dateOnly(fixed);
      out.add(PlanDate(w, date, false));
    } else if (w.expectedDate != null) {
      final e = dateOnly(w.expectedDate!);
      date = e.isBefore(t) ? t : e;
      out.add(PlanDate(w, date, true));
    } else {
      final wd = planWeekday(i, w);
      if (wd != null) {
        var d = prev == null ? t : DateTime(prev.year, prev.month, prev.day + 1);
        if (d.isBefore(t)) d = t;
        while (d.weekday != wd) {
          d = DateTime(d.year, d.month, d.day + 1);
        }
        date = d;
      } else {
        // k번째 회차까지의 누적 일수 floor(k×7/주당 횟수)의 차이만큼 띄운다(최소 1일)
        final step = k == 0 ? 0 : (k * 7 ~/ perWeek) - ((k - 1) * 7 ~/ perWeek);
        final base = prev == null ? t : DateTime(prev.year, prev.month, prev.day + (k == 0 ? 1 : (step < 1 ? 1 : step)));
        date = base.isBefore(t) ? t : base;
        k++;
      }
      out.add(PlanDate(w, date, true));
    }
    prev = date;
  }
  return out;
}
