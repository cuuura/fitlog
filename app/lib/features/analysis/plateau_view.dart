// 정체 구간 상세(목업 a1): 종목별 표(스파크라인·e1RM·주당 변화·판정) + 가장 안 좋은 종목의 원인 후보 + 바로 적용.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../records/exercise_records_page.dart' show exerciseRecordsProvider;
import '../records/machine_filter.dart';
import 'analysis_repository.dart';
import 'analysis_text.dart';
import 'analysis_widgets.dart';

Tone plateauTone(PlateauStatus s) => switch (s) {
  PlateauStatus.rising => Tone.good,
  PlateauStatus.stalled => Tone.caution,
  PlateauStatus.falling => Tone.bad,
  PlateauStatus.unknown => Tone.neutral,
};

class PlateauView extends ConsumerWidget {
  const PlateauView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(analysisPlateauProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnHead(title: l.analysisPlateauTitle, sub: l.analysisPlateauSub),
        const SizedBox(height: 16),
        AnAsync<PlateauResult>(
          value: async,
          onRetry: () => ref.invalidate(analysisPlateauProvider),
          isEmpty: (d) => d.exercises.isEmpty,
          emptyText: l.analysisPlateauEmpty,
          builder: (context, d) {
            // 서버가 FALLING → STALLED → RISING 순으로 정렬해 주므로 첫 비-상승 종목이 가장 급한 종목이다.
            final worst = d.exercises.where((e) => e.status != PlateauStatus.rising).firstOrNull;
            return AnColumns(
              flex: const [3, 2],
              children: [
                AnCard(
                  padding: 8,
                  child: Column(
                    children: [
                      const _HeaderRow(),
                      for (final e in d.exercises) _ExerciseRow(e: e),
                    ],
                  ),
                ),
                AnStack(
                  children: [
                    if (worst != null) _CausesCard(e: worst),
                    if (worst != null) const _ApplyCard(),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

const _cols = [3, 3, 2, 3, 3];

class _HeaderRow extends StatelessWidget {
  const _HeaderRow();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final style = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.of(context).fg2);
    Widget cell(int i, String t, {bool right = false}) =>
        Expanded(flex: _cols[i], child: Text(t, textAlign: right ? TextAlign.right : TextAlign.left, style: style));
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Row(
        children: [
          cell(0, l.analysisColExercise),
          cell(1, l.analysisColRecentWeeks),
          cell(2, 'e1RM', right: true),
          cell(3, l.analysisColSlope, right: true),
          const SizedBox(width: 12),
          cell(4, l.analysisColVerdict),
        ],
      ),
    );
  }
}

class _ExerciseRow extends ConsumerWidget {
  const _ExerciseRow({required this.e});
  final PlateauExercise e;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final unit = analysisUnit(ref, e.exerciseId);
    final cur = e.currentE1rmKg;
    final slope = e.slopeKgPerWeek;
    final tone = plateauTone(e.status);
    return Container(
      key: Key('plateau-row-${e.exerciseId}'),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
      child: Row(
        children: [
          Expanded(
            flex: _cols[0],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.nameKo, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (e.wideReps)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: muted(context, l.ovWideReps, size: 12, key: Key('plateau-wide-${e.exerciseId}')),
                  ),
                // 근거 기록에 기구가 둘 이상 섞였으면 한 줄(3단계).
                if (groupsFromRecords(ref.watch(exerciseRecordsProvider(e.exerciseId)).value?.machines ?? const []).length >= 2)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: MachineMixedNote(noteKey: Key('plateau-mixed-${e.exerciseId}')),
                  ),
              ],
            ),
          ),
          Expanded(
            flex: _cols[1],
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Sparkline(
                values: [for (final w in e.series) w.e1rmKg],
                color: toneColor(c, tone == Tone.neutral ? Tone.good : tone),
                height: 28,
                strokeWidth: 2,
              ),
            ),
          ),
          Expanded(
            flex: _cols[2],
            child: Text(
              cur == null ? '–' : fmtKg(cur, unit, withUnit: false),
              textAlign: TextAlign.right,
              style: AppNum.style(context, 16),
            ),
          ),
          Expanded(
            flex: _cols[3],
            child: Text(
              slope == null ? '–' : '${fmtSigned(Units.toDisplay(slope.abs(), unit) * (slope < 0 ? -1 : 1), digits: 2)} ${Units.unitName(unit)}',
              textAlign: TextAlign.right,
              style: AppNum.style(context, 15),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: _cols[4],
            child: Align(alignment: Alignment.centerLeft, child: AnChip(plateauStatusText(l, e), tone: tone)),
          ),
        ],
      ),
    );
  }
}

class _CausesCard extends StatelessWidget {
  const _CausesCard({required this.e});
  final PlateauExercise e;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final causes = e.causes;
    String arrow(double? a, double? b, {int digits = 1}) =>
        (a == null || b == null) ? '–' : '${fmtNum(a, digits: digits)}→${fmtNum(b, digits: digits)}';
    Widget stat(String label, double? from, double? to, double? max, {int digits = 1}) => MiniBar(
      label: label,
      labelWidth: 70,
      fraction: (to == null || max == null || max == 0) ? 0 : to / max,
      color: c.accent,
      value: arrow(from, to, digits: digits),
    );
    return AnCard(
      key: const Key('plateau-causes'),
      title: l.analysisCausesTitle(e.nameKo),
      child: causes == null
          ? muted(context, l.analysisCausesNone)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                muted(context, l.analysisCausesSub),
                const SizedBox(height: 6),
                stat(l.analysisCauseRpe, causes.previous.avgRpe, causes.recent.avgRpe, 10),
                stat(
                  l.analysisCauseWeeklySets,
                  causes.previous.weeklySets,
                  causes.recent.weeklySets,
                  [causes.previous.weeklySets ?? 0, causes.recent.weeklySets ?? 0].reduce((a, b) => a > b ? a : b),
                ),
                stat(
                  l.analysisCauseFrequency,
                  causes.previous.sessionsPerWeek,
                  causes.recent.sessionsPerWeek,
                  [causes.previous.sessionsPerWeek ?? 0, causes.recent.sessionsPerWeek ?? 0, 3.0].reduce((a, b) => a > b ? a : b),
                ),
                const SizedBox(height: 8),
                for (final code in causes.codes.where((c) => c != PlateauCause.unknown))
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('· ${causeText(l, code)}', style: const TextStyle(fontSize: 13.5, height: 1.4)),
                  ),
              ],
            ),
    );
  }
}

/// 바로 적용: 새 편집 화면을 만들지 않고 기존 화면(프로그램 편집기·진행 중 프로그램)으로만 보낸다.
class _ApplyCard extends ConsumerWidget {
  const _ApplyCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final id = ref.watch(analysisActiveInstanceIdProvider).value;
    if (id == null) return const SizedBox.shrink();
    return AnCard(
      title: l.analysisApplyTitle,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton(
            key: const Key('plateau-apply-editor'),
            onPressed: () => context.push(Routes.programEditorFor(instanceId: id)),
            child: Text(l.analysisApplyEditor),
          ),
          OutlinedButton(
            key: const Key('plateau-apply-instance'),
            onPressed: () => context.push(Routes.instanceDetail(id)),
            child: Text(l.analysisApplyInstance),
          ),
        ],
      ),
    );
  }
}
