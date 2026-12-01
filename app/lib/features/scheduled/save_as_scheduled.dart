// '예정 운동으로 저장': 세션의 종목·세트·휴식을 새 예정 운동으로 복사한다(진행 중·끝난 세션 공통).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/clock.dart';
import '../../core/ids.dart';
import '../../core/routes.dart';
import '../../core/ui/form_sheet.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../calendar/calendar_logic.dart';
import '../session/ref_a_logic.dart' show exerciseRestSec;
import '../session/session_controller.dart';
import '../session/session_format.dart';
import 'scheduled_edit_page.dart' show kScheduledMaxItems, kScheduledMaxSets;

/// 세션 -> 예정 운동. 종목 순서·세트 순서 그대로, 종목 휴식은 [exerciseRestSec] 규칙.
/// 끝낸 세트는 기록 값, 아직 안 한 세트는 계획 값(없으면 입력돼 있는 값)을 쓴다. 무게는 kg.
ScheduledWorkout scheduledFromSession(
  Session s, {
  required Map<String, Exercise> exercises,
  required String id,
  required String title,
  required String plannedDate,
}) {
  final items = <ScheduledItem>[];
  for (final se in s.exercises) {
    if (items.length >= kScheduledMaxItems) break;
    final type = exercises[se.exerciseId]?.type ?? ExerciseType.BARBELL;
    final sets = <ScheduledSet>[];
    for (final w in se.sets) {
      if (sets.length >= kScheduledMaxSets) break;
      final done = w.isCompleted;
      double? weight() {
        final actual = type == ExerciseType.BODYWEIGHT ? w.addedWeightKg : w.weightKg;
        if (type == ExerciseType.BODYWEIGHT) return actual;
        return done ? (actual ?? w.targetWeightKg) : (w.targetWeightKg ?? actual);
      }

      int? reps = done ? (w.reps ?? w.targetReps) : (w.targetReps ?? w.reps);
      int? repsMax = w.targetRepsMax;
      // 기록 횟수로 바꿨으면 목표 범위는 의미가 없다. 범위는 계획 값을 쓸 때만 둔다.
      if (reps != w.targetReps || repsMax == null || reps == null || repsMax < reps) repsMax = null;
      sets.add(
        ScheduledSet(
          isWarmup: w.isWarmup,
          targetWeightKg: weight(),
          targetReps: reps,
          targetRepsMax: repsMax,
          targetRir: w.targetRir,
          targetRpe: w.targetRpe,
          targetDurationSec: w.targetDurationSec ?? w.durationSec,
        ),
      );
    }
    items.add(
      ScheduledItem(
        exerciseId: se.exerciseId,
        note: se.note,
        restSec: exerciseRestSec(se.sets) ?? se.sets.map((w) => w.restSec).whereType<int>().firstOrNull,
        sets: sets,
      ),
    );
  }
  return ScheduledWorkout(id: id, plannedDate: plannedDate, title: title, items: items);
}

class _SaveAsSheet extends StatefulWidget {
  const _SaveAsSheet({required this.defaultTitle, required this.initialDate, required this.onSave});
  final String defaultTitle;
  final DateTime initialDate;
  final Future<void> Function(String title, DateTime date) onSave;

  @override
  State<_SaveAsSheet> createState() => _SaveAsSheetState();
}

class _SaveAsSheetState extends State<_SaveAsSheet> {
  late final _title = TextEditingController(text: widget.defaultTitle);
  late DateTime _date = widget.initialDate;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(_date.year - 5),
      lastDate: DateTime(_date.year + 5),
    );
    if (d != null && mounted) setState(() => _date = dateOnly(d));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FormSheet<bool>(
      title: l.schedSaveAs,
      submitLabel: l.commonSave,
      enabled: _title.text.trim().isNotEmpty,
      onSubmit: () async {
        final t = _title.text.trim();
        if (t.isEmpty) return null;
        await widget.onSave(t, _date);
        return true;
      },
      children: [
        TextField(
          key: const Key('save-sched-title'),
          controller: _title,
          maxLength: 80,
          decoration: InputDecoration(labelText: l.schedFieldTitle),
          onChanged: (_) => setState(() {}),
        ),
        ListTile(
          key: const Key('save-sched-date'),
          contentPadding: EdgeInsets.zero,
          minTileHeight: 48,
          leading: const Icon(Icons.event_outlined),
          title: Text(l.schedSaveAsDate),
          subtitle: Text(dayKey(_date)),
          onTap: _pick,
        ),
      ],
    );
  }
}

/// 시트에서 제목·날짜(기본 내일)를 받아 새 예정 운동을 만들고, '열기' 스낵바를 띄운다.
/// 저장했으면 true. [defaultTitle]이 비면 날짜 기반 기본 제목을 쓴다.
Future<bool> saveSessionAsScheduled(
  BuildContext context,
  WidgetRef ref,
  Session session, {
  String? defaultTitle,
}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final repo = ref.read(scheduledWorkoutRepositoryProvider);
  final exercises = ref.read(exerciseMapProvider).value ?? const <String, Exercise>{};
  final today = dateOnly(ref.read(clockProvider)().toLocal());
  if (session.exercises.isEmpty) {
    messenger.showSnackBar(SnackBar(content: Text(l.schedSaveAsEmpty)));
    return false;
  }
  final title = (defaultTitle != null && defaultTitle.trim().isNotEmpty)
      ? defaultTitle.trim()
      : l.schedSaveAsDefaultTitle(formatDate(sessionLocalTime(session.startedAt, session.tz)));
  String? savedId;
  DateTime? savedDate;
  final ok = await showFormSheet<bool>(
    context,
    builder: (_) => _SaveAsSheet(
      defaultTitle: title,
      initialDate: DateTime(today.year, today.month, today.day + 1),
      onSave: (t, d) async {
        final w = scheduledFromSession(
          session,
          exercises: exercises,
          id: newId(),
          title: t,
          plannedDate: dayKey(d),
        );
        await repo.upsert(w);
        savedId = w.id;
        savedDate = d;
      },
    ),
  );
  if (ok != true || savedId == null) return false;
  final id = savedId!;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(l.schedSaveAsDone(dayKey(savedDate!))),
        action: SnackBarAction(label: l.schedSaveAsOpen, onPressed: () => router.push(Routes.scheduledEdit(id))),
      ),
    );
  return true;
}
