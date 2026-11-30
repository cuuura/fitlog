// 이번 주 화면의 순수 로직: 요일별 줄 만들기.
import '../../../core/api/dto.dart';
import '../../calendar/calendar_logic.dart';
import '../plan/web_plan_data.dart';

enum WebDayStatus { today, planned, done, skipped }

/// 한 요일 안의 한 줄: 계획 항목 또는 계획 없이 끝낸 세션.
class WebWeekItem {
  const WebWeekItem({this.entry, this.session, required this.status});
  final WebPlanEntry? entry;
  final SessionSummary? session;
  final WebDayStatus status;

  /// 끝난 줄이면 그 세션 id(예정 운동으로 끝냈거나 계획 없는 세션).
  String? get sessionId => session?.id ?? entry?.scheduled?.sessionId;
}

class WebWeekDay {
  const WebWeekDay(this.date, this.items);
  final DateTime date;
  final List<WebWeekItem> items;
  bool get isRest => items.isEmpty;
}

/// [days](월~일)마다 줄을 만든다. 쉬는 날은 items가 빈 날.
/// - 예정 운동: 끝남(DONE)=완료, 건너뜀=건너뜀, 오늘이거나 진행 중=오늘, 그 밖은 예정.
/// - 프로그램 회차: 오늘이면 오늘, 아니면 예정. (이미 끝낸 회차는 계획에서 빠지므로 아래 세션 줄로 나온다.)
/// - 끝난 세션: 예정 운동에 연결되지 않은 것만 따로 완료 줄로 둔다(연결된 것은 그 예정 줄이 완료로 보인다).
List<WebWeekDay> buildWeekDays({
  required List<DateTime> days,
  required DateTime today,
  required Iterable<WebPlanEntry> entries,
  required Map<DateTime, List<SessionSummary>> sessions,
}) {
  final t = dateOnly(today);
  final byDay = entriesByDay(entries);
  final out = <WebWeekDay>[];
  for (final d0 in days) {
    final d = dateOnly(d0);
    final items = <WebWeekItem>[];
    final linked = <String>{};
    for (final e in byDay[d] ?? const <WebPlanEntry>[]) {
      final WebDayStatus status;
      if (e.scheduled != null) {
        final sid = e.scheduled!.sessionId;
        if (sid != null) linked.add(sid);
        status = switch (e.scheduled!.status) {
          ScheduledStatus.DONE => WebDayStatus.done,
          ScheduledStatus.SKIPPED => WebDayStatus.skipped,
          ScheduledStatus.IN_PROGRESS => WebDayStatus.today,
          ScheduledStatus.PLANNED => d == t ? WebDayStatus.today : WebDayStatus.planned,
        };
      } else {
        status = d == t ? WebDayStatus.today : WebDayStatus.planned;
      }
      items.add(WebWeekItem(entry: e, status: status));
    }
    // 연결된 세션이 다른 날짜의 예정(앞당겨 시작)이어도 같은 세션을 두 번 세지 않도록 모든 날의 연결을 본다.
    for (final s in sessions[d] ?? const <SessionSummary>[]) {
      if (linked.contains(s.id) || _linkedAnywhere(byDay, s.id)) continue;
      items.add(WebWeekItem(session: s, status: WebDayStatus.done));
    }
    out.add(WebWeekDay(d, items));
  }
  return out;
}

bool _linkedAnywhere(Map<DateTime, List<WebPlanEntry>> byDay, String sessionId) {
  for (final l in byDay.values) {
    for (final e in l) {
      if (e.scheduled?.sessionId == sessionId) return true;
    }
  }
  return false;
}

/// 표 제목의 "N회 예정 · M회 완료" 값: 건너뜀은 센 적 없이 빼고, 완료 포함 전체를 예정 수로 본다.
({int planned, int done}) weekCounts(List<WebWeekDay> days) {
  var planned = 0;
  var done = 0;
  for (final d in days) {
    for (final i in d.items) {
      if (i.status == WebDayStatus.skipped) continue;
      planned++;
      if (i.status == WebDayStatus.done) done++;
    }
  }
  return (planned: planned, done: done);
}
