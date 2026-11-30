// v1.2 2차: 내 프로그램 탭 아래 '끝난 프로그램' 접힌 구역. FINISHED 인스턴스의 결과 요약과 이어진 프로그램 링크·실패 안내.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart' show WeightUnit;
import '../../core/api/program_dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../exercise_picker/exercise_controller.dart';
import '../exercise_picker/exercise_labels.dart' show exerciseDisplayName;
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';

/// 결과 요약 한 줄 묶음: 기간·주 수·회차 수 / 종목별 시작 값 → 끝 값(서버 result, v1.2 W1).
/// 구버전 서버처럼 result 가 없으면 끝 시점의 TM·1RM(기준 값)만 보인다.
String finishedPeriodText(AppLocalizations l, Instance i) {
  String md(DateTime d) => '${d.month}.${d.day}';
  final end = i.finishedAt?.toLocal();
  final parts = <String>[
    if (end != null) '${md(i.startDate)} ~ ${md(end)}' else md(i.startDate),
    if (i.weeksDone > 0 || i.totalWeeks != null) l.instanceWeeksCount(i.totalWeeks ?? i.weeksDone),
    if (i.result != null)
      l.gapW1FinishedDone(i.result!.sessionsDone)
    else if ((i.state.seq ?? 0) > 0)
      l.progFinishedSessions(i.state.seq!),
  ];
  return parts.join(' · ');
}

/// 종목별 '스쿼트 TM 100 → 120kg (+20)' 줄. 이름은 [names](종목 id → 표시 이름)에서, 없으면 lift 키.
String? finishedLiftsText(AppLocalizations l, Instance i, Map<String, String> names) {
  final r = i.result;
  if (r == null || r.lifts.isEmpty) return null;
  String f(double v) => Units.format(v, WeightUnit.KG, withUnit: false);
  final lines = <String>[];
  for (final lift in r.lifts) {
    final name = names[lift.exerciseId] ?? lift.key;
    final kind = switch (lift.kind) {
      'WORKING' => l.gapW1KindWorking,
      'E1RM' => l.gapW1KindE1rm,
      _ => l.gapW1KindTm,
    };
    final s = lift.startKg;
    if (s == null) {
      lines.add(l.gapW1FinishedLiftEndOnly(name, kind, f(lift.endKg)));
    } else {
      final d = lift.endKg - s;
      final delta = d.abs() < 0.005 ? '' : ' (${d > 0 ? '+' : '-'}${f(d.abs())})';
      lines.add(l.gapW1FinishedLift(name, kind, f(s), f(lift.endKg), delta));
    }
  }
  return lines.join('\n');
}

String? finishedResultText(AppLocalizations l, Instance i) {
  String join(Map<String, double> m) =>
      m.entries.map((e) => '${e.key} ${Units.format(e.value, WeightUnit.KG, withUnit: false)}').join(' · ');
  final parts = <String>[
    if (i.state.tm.isNotEmpty) l.progFinishedTm(join(i.state.tm)),
    if (i.state.e1rm.isNotEmpty) l.progFinishedE1rm(join(i.state.e1rm)),
  ];
  return parts.isEmpty ? null : parts.join('\n');
}

class FinishedSection extends ConsumerStatefulWidget {
  const FinishedSection({super.key, required this.items});
  final List<Instance> items;

  @override
  ConsumerState<FinishedSection> createState() => _FinishedSectionState();
}

class _FinishedSectionState extends ConsumerState<FinishedSection> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      key: const Key('finished-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            key: const Key('finished-toggle'),
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(child: Text(l.progFinishedTitle(widget.items.length), style: text.titleSmall)),
                  Icon(_open ? Icons.expand_less : Icons.expand_more, color: c.fg2),
                ],
              ),
            ),
          ),
        ),
        if (_open)
          for (final i in widget.items) _FinishedTile(instance: i),
      ],
    );
  }
}

class _FinishedTile extends ConsumerWidget {
  const _FinishedTile({required this.instance});
  final Instance instance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final i = instance;
    final exercises = ref.watch(allExercisesProvider).value ?? const [];
    final names = {for (final e in exercises) e.id: exerciseDisplayName(context, e)};
    final result = finishedLiftsText(l, i, names) ?? finishedResultText(l, i);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: c.line),
        ),
        child: InkWell(
          key: Key('finished-${i.id}'),
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () => context.push(Routes.instanceDetail(i.id)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(i.name, style: text.titleSmall),
                const SizedBox(height: 2),
                Text(
                  finishedPeriodText(l, i),
                  key: Key('finished-period-${i.id}'),
                  style: text.bodySmall?.copyWith(color: c.fg2),
                ),
                if (result != null)
                  Text(result, key: Key('finished-result-${i.id}'), style: text.bodySmall?.copyWith(color: c.fg2)),
                if (i.nextInstanceId != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      key: Key('finished-next-${i.id}'),
                      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                      onPressed: () => context.push(Routes.instanceDetail(i.nextInstanceId!)),
                      child: Text(l.progFinishedNextLink),
                    ),
                  )
                else if (i.nextError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      l.progFinishedNextError(i.nextError!),
                      key: Key('finished-error-${i.id}'),
                      style: text.bodySmall?.copyWith(color: c.warn),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
