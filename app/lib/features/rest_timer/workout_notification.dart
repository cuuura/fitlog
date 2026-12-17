// 운동 중 고정 알림: 세션이 진행 중이면 끝날 때까지 알림 하나를 유지한다.
// - 세트 진행 중: "종목 · 3세트" + 목표, 현재 세트 경과 시간(시스템이 센다)
// - 휴식 중: 휴식 타이머 알림(남은 시간)이 같은 자리를 쓴다(rest_timer_notifier.dart)
// - 세션이 끝나거나 취소되면 모두 지운다
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/clock.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../session/current_set.dart';
import '../session/session_controller.dart';
import '../../core/settings/settings_controller.dart' show exerciseUnitProvider;
import '../session/session_format.dart';
import '../session/set_row.dart' show nextPerSideText;
import 'rest_timer_controller.dart';
import 'rest_timer_notifier.dart';

/// 현재 세트가 시작된 시각: 마지막 휴식 끝·마지막 세트 완료 중 늦은 쪽, 없으면 세션 시작.
DateTime workingSince(RestTimerState rest, Session s) {
  DateTime? lastDone;
  for (final e in s.exercises) {
    for (final w in e.sets) {
      final c = w.completedAt;
      if (c != null && (lastDone == null || c.isAfter(lastDone))) lastDone = c;
    }
  }
  return rest.setStartedAt(sessionStartedAt: s.startedAt, lastSetCompletedAt: lastDone) ?? s.startedAt;
}

class WorkoutNotificationLifecycle extends ConsumerStatefulWidget {
  const WorkoutNotificationLifecycle({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<WorkoutNotificationLifecycle> createState() => _State();
}

class _State extends ConsumerState<WorkoutNotificationLifecycle> {
  bool _queued = false;
  bool _hadSession = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // 알림을 밀어서 지웠더라도 앱으로 돌아오면 다시 띄운다.
    _lifecycle = AppLifecycleListener(onResume: () => _sync(force: true));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _queue() {
    if (_queued) return;
    _queued = true;
    scheduleMicrotask(() {
      _queued = false;
      if (mounted) _sync();
    });
  }

  String? _lastKey;

  void _sync({bool force = false}) {
    final async = ref.read(activeSessionProvider);
    if (!async.hasValue) return;
    final session = async.value;
    final notifier = ref.read(workoutNotifierProvider);
    if (session == null) {
      if (_hadSession) {
        _hadSession = false;
        _lastKey = null;
        _guard(notifier.clearWorkout);
      }
      return;
    }
    _hadSession = true;
    final rest = ref.read(restTimerProvider);
    final now = ref.read(clockProvider)();
    if (rest.running && rest.remaining(now) > Duration.zero) {
      _lastKey = null; // 휴식 알림이 자리를 쓰는 중
      return;
    }
    final l = AppLocalizations.of(context);
    final cur = currentSetOf(session);
    String title = l.workoutNotifTitle;
    String? body = l.workoutNotifAllDone;
    if (cur != null) {
      final ex = ref.read(exerciseMapProvider).value?[cur.se.exerciseId];
      final type = ex?.type ?? ExerciseType.BARBELL;
      final name = ex == null ? null : exerciseDisplayName(context, ex);
      final label = setLongLabel(l, cur.se, cur.set);
      title = name == null ? '${l.workoutNotifTitle} · $label' : '$name · $label';
      body = formatSetBrief(
        cur.set,
        type,
        ref.read(exerciseUnitProvider(cur.se.exerciseId)),
        perSide: nextPerSideText(ref, l, cur, type),
      );
    }
    final since = workingSince(rest, session);
    final key = '${since.millisecondsSinceEpoch}|$title|$body';
    if (!force && key == _lastKey) return;
    _lastKey = key;
    _guard(() async {
      if (force) await notifier.clearWorkingCache();
      await notifier.showWorking(since: since, title: title, body: body);
    });
  }

  void _guard(Future<void> Function() f) {
    unawaited(Future.sync(f).catchError((Object _) {}));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activeSessionProvider, (_, _) => _queue());
    ref.listen(restTimerProvider, (_, _) => _queue());
    ref.listen(exerciseMapProvider, (_, _) => _queue());
    return widget.child;
  }
}
