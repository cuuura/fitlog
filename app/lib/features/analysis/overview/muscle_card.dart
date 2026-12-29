// 부위별 이번 주 세트: 한 일(민 채움) + 남은 계획(빗금), 세로선은 주간 목표.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/api/analysis_web_dto.dart';
import '../../../core/theme.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../analysis_widgets.dart';
import 'overview_common.dart';
import 'overview_text.dart';

class MuscleCard extends StatelessWidget {
  const MuscleCard({super.key, required this.rows, this.detailPath, this.fill = false});
  final List<MuscleSets> rows;
  final String? detailPath;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final known = [
      for (final m in rows)
        if (ovMuscle(l, m.muscle).isNotEmpty) m,
    ];
    final shown = displayMuscles(known);
    final top = shown.fold(15.0, (a, m) => math.max(a, math.max(m.done + m.planned, m.target) * 1.08));
    return OvCard(
      key: const Key('overview-muscles'),
      title: l.ovMuscleTitle,
      small: l.ovMuscleSmall,
      detailPath: detailPath,
      detailKey: const Key('overview-more-muscles'),
      say: muscleSay(l, known),
      fill: fill,
      child: Column(
        children: [
          for (final m in shown)
            OvTip(
              message: l.ovMuscleTip(ovMuscle(l, m.muscle), fmtNum(m.done), fmtNum(m.planned), fmtNum(m.target)),
              child: Padding(
                key: Key('muscle-row-${m.muscle}'),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 62 * scale,
                      child: Text(ovMuscle(l, m.muscle), style: const TextStyle(fontSize: 13.5)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Bar(done: m.done / top, planned: m.planned / top, target: m.target / top),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 56 * scale,
                      child: Text(
                        '${fmtNum(m.done + m.planned)} / ${fmtNum(m.target)}',
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        softWrap: false,
                        style: AppNum.style(context, 14, color: c.fg),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.done, required this.planned, required this.target});
  final double done, planned, target;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      height: 20,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final d = w * done.clamp(0.0, 1.0);
          final gap = d > 0 && planned > 0 ? 2.0 : 0.0;
          final p = math.max(0.0, math.min(w * planned, w - d - gap));
          return Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 4,
                height: 12,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: c.surface3, borderRadius: BorderRadius.circular(4)),
                ),
              ),
              if (d > 0)
                Positioned(
                  left: 0,
                  width: d,
                  top: 4,
                  height: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
              if (p > 0)
                Positioned(
                  left: d + gap,
                  top: 4,
                  child: Hatched(width: p, height: 12),
                ),
              if (target > 0)
                Positioned(
                  left: (w * target.clamp(0.0, 1.0) - 1).clamp(0.0, w - 2),
                  width: 2,
                  top: 0,
                  bottom: 0,
                  child: ColoredBox(color: c.fg),
                ),
            ],
          );
        },
      ),
    );
  }
}
