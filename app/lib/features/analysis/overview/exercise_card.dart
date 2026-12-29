// 종목별 진척: 이전(첫 기록 또는 3주 전)과 최근의 최고 세트, 변화 칩.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/analysis_web_dto.dart';
import '../../../core/theme.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../analysis_widgets.dart';
import 'overview_common.dart';
import 'overview_text.dart';

/// 접었을 때 보이는 줄 수.
const _collapsed = 6;

class ExerciseCard extends ConsumerStatefulWidget {
  const ExerciseCard({super.key, required this.rows, this.detailPath});
  final List<ExerciseProgressRow> rows;
  final String? detailPath;

  @override
  ConsumerState<ExerciseCard> createState() => _ExerciseCardState();
}

class _ExerciseCardState extends ConsumerState<ExerciseCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final rows = widget.rows;
    final shown = _all ? rows : collapsedExercises(rows, limit: _collapsed);
    return OvCard(
      key: const Key('overview-exercises'),
      title: l.ovExTitle,
      small: l.ovExSmall,
      detailPath: widget.detailPath,
      detailKey: const Key('overview-more-exercises'),
      say: exerciseSay(l, rows),
      child: rows.isEmpty
          ? muted(context, l.ovExEmpty, size: 14, key: const Key('exercises-empty'))
          : LayoutBuilder(
              builder: (context, box) {
                // 좁거나 글자를 키우면 표 대신 두 줄로.
                final table = box.maxWidth >= 380 * MediaQuery.textScalerOf(context).scale(1);
                final head = TextStyle(fontSize: 12.5, color: c.fg2);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (table)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _Cells(
                          name: Text(l.ovExColName, style: head),
                          before: Text(l.ovExColBefore, style: head),
                          last: Text(l.ovExColLast, style: head),
                          change: Text(l.ovExColChange, style: head),
                        ),
                      ),
                    for (final e in shown) _row(context, e, table),
                    if (rows.length > _collapsed)
                      Align(
                        alignment: Alignment.center,
                        child: TextButton(
                          key: const Key('exercises-more'),
                          onPressed: () => setState(() => _all = !_all),
                          child: Text(_all ? l.ovExLess : l.ovExMore(rows.length - _collapsed)),
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }

  Widget _row(BuildContext context, ExerciseProgressRow e, bool table) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final unit = analysisUnit(ref, e.exerciseId);
    final (text, kind) = changeChip(l, e, unit);
    final chip = AnChip(
      text,
      tone: switch (kind) {
        ChipKind.good => Tone.good,
        ChipKind.caution => Tone.caution,
        ChipKind.bad => Tone.bad,
        ChipKind.neutral => Tone.neutral,
      },
    );
    final beforeText = bestSetText(l, e, e.baseline, unit);
    final lastText = bestSetText(l, e, e.last, unit);
    final before = Text(
      beforeText,
      style: numStyle(context, 15, beforeText, weight: FontWeight.w500).copyWith(color: c.fg2),
    );
    final last = Text(lastText, style: numStyle(context, 15, lastText, weight: FontWeight.w600));
    const name = TextStyle(fontSize: 14);
    return Container(
      key: Key('exercise-row-${e.exerciseId}'),
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: table
          ? _Cells(
              name: Text(e.nameKo, style: name),
              before: before,
              last: last,
              change: chip,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(e.nameKo, style: name),
                const SizedBox(height: 4),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (e.baseline != null) ...[before, Icon(Icons.arrow_forward, size: 14, color: c.fg2)],
                        last,
                      ],
                    ),
                    chip,
                  ],
                ),
              ],
            ),
    );
  }
}

class _Cells extends StatelessWidget {
  const _Cells({required this.name, required this.before, required this.last, required this.change});
  final Widget name, before, last, change;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(flex: 7, child: name),
      const SizedBox(width: 8),
      Expanded(flex: 4, child: before),
      Expanded(flex: 4, child: last),
      Expanded(
        flex: 5,
        child: Align(alignment: Alignment.centerRight, child: change),
      ),
    ],
  );
}
