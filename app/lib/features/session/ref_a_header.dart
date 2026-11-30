// 참고 앱 방식 B. 종목 카드 머리: 휴식 시간 · 오늘/지난번 볼륨 + 얇은 진행 막대.
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import 'current_set.dart' show formatRestSec;
import 'ref_a_logic.dart';
import 'session_format.dart';

class ExerciseCompareLine extends StatelessWidget {
  const ExerciseCompareLine({
    super.key,
    required this.seId,
    required this.sets,
    required this.lastSets,
    required this.unit,
  });

  final String seId;
  final List<WorkoutSet> sets;
  final List<WorkoutSet>? lastSets;
  final WeightUnit unit;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.fg2);
    final rest = exerciseRestSec(sets);
    final cmp = volumeCompare(sets, lastSets);
    if (rest == null && cmp == null) return const SizedBox.shrink();

    String? volText;
    Color? volColor;
    var showBar = false;
    if (cmp != null) {
      final today = formatVolume(cmp.todayKg, unit);
      final delta = cmp.deltaKg;
      if (cmp.allDone && delta != null) {
        final shown = formatVolume(delta.abs(), unit);
        final zero = shown == formatVolume(0, unit);
        if (zero) {
          volText = l.refADeltaSame;
        } else if (delta > 0) {
          volText = l.refADeltaUp(shown);
          volColor = colors.accent;
        } else {
          volText = l.refADeltaDown(shown);
        }
      } else if (cmp.lastKg != null) {
        volText = l.refAVolBoth(today, formatVolume(cmp.lastKg!, unit));
        showBar = true;
      } else {
        volText = l.refAVolToday(today);
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: Column(
        key: Key('compare-$seId'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            children: [
              if (rest != null)
                Text(l.refARest(formatRestSec(rest)), key: Key('compare-rest-$seId'), style: style),
              if (volText != null)
                Text(
                  volText,
                  key: Key('compare-vol-$seId'),
                  style: style?.copyWith(color: volColor ?? colors.fg2, fontWeight: volColor != null ? FontWeight.bold : null),
                ),
            ],
          ),
          if (showBar)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  key: Key('compare-bar-$seId'),
                  value: cmp!.ratio,
                  minHeight: 4,
                  color: colors.accent,
                  backgroundColor: colors.surface3,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
