// 프로그램 흐름: 주별 세트 수. 한 일은 민 채움, 남은 계획은 빗금, 가벼운 주는 침대 표시.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/api/analysis_web_dto.dart';
import '../../../core/theme.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../analysis_widgets.dart' show muted;
import 'overview_common.dart';
import 'overview_text.dart';

class FlowCard extends StatelessWidget {
  const FlowCard({super.key, required this.flow, required this.hasProgram, this.detailPath, this.fill = false});
  final OverviewFlow flow;
  final bool hasProgram;
  final String? detailPath;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final weeks = flow.weeks;
    final empty = weeks.every((w) => w.done + w.planned == 0);
    return OvCard(
      key: const Key('overview-flow'),
      title: hasProgram ? l.ovFlowTitle : l.ovFlowTitleRecent,
      small: l.ovFlowSmall,
      detailPath: detailPath,
      detailKey: const Key('overview-more-flow'),
      // 그릴 것이 없으면 끝 줄 대신 짧은 안내만.
      say: empty ? null : flowSay(l, flow, hasProgram: hasProgram),
      fill: fill,
      grow: true,
      child: empty
          ? muted(context, l.ovFlowEmpty, size: 14, key: const Key('flow-empty'))
          : LayoutBuilder(
              builder: (context, box) => Column(
                mainAxisSize: box.hasBoundedHeight ? MainAxisSize.max : MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (box.hasBoundedHeight) Expanded(child: _Bars(weeks: weeks)) else _Bars(weeks: weeks),
                  if (weeks.any((w) => w.light))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Icon(Icons.hotel_outlined, size: 14, color: c.fg2),
                          const SizedBox(width: 4),
                          Text(l.ovFlowLight, style: TextStyle(fontSize: 12.5, color: c.fg2)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _Bars extends StatelessWidget {
  const _Bars({required this.weeks});
  final List<FlowWeek> weeks;

  String _date(FlowWeek w) {
    final d = DateTime.tryParse(w.weekStart);
    return d == null ? '' : '${d.month}/${d.day}';
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final top = weeks.fold(1, (a, w) => math.max(a, w.done + w.planned));
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, box) {
        // 높이가 정해져 있으면 축 글자를 뺀 나머지를 막대가 채운다.
        final labelHeight = 13 * scale * 1.6;
        final height = box.hasBoundedHeight ? math.max(150.0, box.maxHeight - labelHeight - 5 - 16) : 150.0;
        final column = box.maxWidth / weeks.length;
        // 칸이 좁으면 라벨을 건너뛰어 적는다. 이번 주는 항상 적는다.
        // 주차 번호가 하나라도 있으면 번호로(번호 없는 주는 비워 둔다), 하나도 없으면 날짜로.
        final numbered = weeks.any((w) => w.weekNo != null);
        final step = math.max(1, ((numbered ? 18 : 34) * scale / column).ceil());
        final current = weeks.indexWhere((w) => w.current);
        bool labelled(int i) {
          if (i == current) return true;
          if (current >= 0 && (i - current).abs() < step) return false;
          return current >= 0 ? (i - current) % step == 0 : i % step == 0;
        }

        String axis(FlowWeek w) {
          final n = w.weekNo;
          if (!numbered) return _date(w);
          if (n == null) return w.current ? l.ovChartNow : '';
          return w.current ? l.ovFlowWeekNo(n) : '$n';
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: height + 16,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, w) in weeks.indexed)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: math.min(2.5, column * 0.12)),
                        child: OvTip(
                          message:
                              l.ovFlowTip(
                                w.weekNo != null ? l.ovFlowTipWeek(w.weekNo!) : l.ovFlowTipDate(_date(w)),
                                w.done,
                                w.planned,
                              ) +
                              (w.light ? ' · ${l.ovFlowLight}' : ''),
                          child: Column(
                            key: Key('flow-week-$i'),
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // 빈 주도 눌러 볼 수 있게 투명한 채움.
                              const Expanded(child: ColoredBox(color: Colors.transparent)),
                              if (w.light)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Icon(Icons.hotel_outlined, size: math.min(13, column * 0.8), color: c.fg2),
                                ),
                              if (w.planned > 0) Hatched(height: height * w.planned / top),
                              if (w.planned > 0 && w.done > 0) const SizedBox(height: 2),
                              if (w.done > 0)
                                Container(
                                  height: height * w.done / top,
                                  decoration: BoxDecoration(
                                    color: c.accent,
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: c.line),
            const SizedBox(height: 4),
            SizedBox(
              height: labelHeight,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final (i, w) in weeks.indexed)
                    if (labelled(i))
                      Positioned(
                        // 양 끝에서도 막대 한가운데에(글자가 짧아 카드 여백 안에 들어간다).
                        left: column * (i + 0.5) - 24 * scale,
                        width: 48 * scale,
                        child: Text(
                          axis(w),
                          key: Key('flow-label-$i'),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: w.current ? FontWeight.w700 : FontWeight.w400,
                            color: w.current ? c.fg : c.fg2,
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
