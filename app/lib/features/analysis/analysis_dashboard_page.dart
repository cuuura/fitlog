// 분석 첫 화면(analysis-overview.md §2): 위에 다음 프로그램 판단, 아래에 근거.
// 제목 줄 → 판단 → [3대 근력 7 : 종목별 진척·몸의 변화 5] → [부위별 세트 6 : 프로그램 흐름 6] → 상세 8종.
// 트레이너의 회원 분석도 같은 화면이다(저장소만 회원 경로로 바뀐다).
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_web_dto.dart';
import '../../l10n/gen/app_localizations.dart';
import 'analysis_repository.dart';
import 'analysis_text.dart';
import 'analysis_widgets.dart';
import 'overview/body_card.dart';
import 'overview/decision_card.dart';
import 'overview/exercise_card.dart';
import 'overview/flow_card.dart';
import 'overview/muscle_card.dart';
import 'overview/overview_common.dart';
import 'overview/overview_text.dart';
import 'overview/strength_card.dart';

/// 이 폭(본문) 이상이면 두 열. 화면 960 에서 바깥 여백을 뺀 값.
const _twoColumns = 928.0;

class AnalysisDashboardPage extends ConsumerStatefulWidget {
  const AnalysisDashboardPage({super.key});

  @override
  ConsumerState<AnalysisDashboardPage> createState() => _AnalysisDashboardPageState();
}

class _AnalysisDashboardPageState extends ConsumerState<AnalysisDashboardPage> {
  int _weeks = 12;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final memberId = ref.watch(analysisMemberIdProvider);
    final async = ref.watch(analysisOverviewProvider(_weeks));
    final data = async.value;

    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            memberId == null ? l.analysisTitle : l.ovMemberTitle,
            style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
          ),
        ),
        if (data != null) muted(context, programLine(l, data.program), size: 14, key: const Key('overview-program')),
      ],
    );

    return AnPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 24,
            runSpacing: 10,
            children: [
              title,
              Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const OvLegend(),
                  AnPeriodMenu(weeks: _weeks, onChanged: (w) => setState(() => _weeks = w)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          AnAsync<AnalysisOverview>(
            value: async,
            onRetry: () => ref.invalidate(analysisOverviewProvider(_weeks)),
            builder: (context, d) => _Overview(data: d, memberId: memberId),
          ),
        ],
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.data, required this.memberId});
  final AnalysisOverview data;
  final String? memberId;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    String path(AnalysisTool t) => t.pathFor(memberId);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= _twoColumns;
        final strength = StrengthCard(data: data, detailPath: path(AnalysisTool.strength), fill: wide);
        final exercises = ExerciseCard(rows: data.exercises, detailPath: path(AnalysisTool.plateau));
        final body = BodyCard(body: data.body, weeks: data.weeks, detailPath: path(AnalysisTool.strength));
        // 흐름에 그릴 것이 없으면 두 칸의 높이를 맞추지 않는다(빈 칸이 커지지 않게).
        final noFlow = data.flow.weeks.every((w) => w.done + w.planned == 0);
        final flow = FlowCard(
          flow: data.flow,
          hasProgram: data.program != null,
          detailPath: path(AnalysisTool.programs),
          fill: wide && !noFlow,
        );
        final muscles = MuscleCard(rows: data.muscles, detailPath: path(AnalysisTool.balance), fill: wide && !noFlow);
        const gap = SizedBox(width: 16, height: 16);
        // 넓을 때는 같은 줄의 두 칸 높이를 맞춘다.
        Widget row(Widget a, int flexA, Widget b, int flexB) => _EqualRow(children: [(flexA, a), (flexB, b)]);
        final side = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [exercises, gap, body],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecisionCard(data: data, memberMode: memberId != null),
            gap,
            if (wide) row(strength, 7, side, 5) else ...[strength, gap, exercises, gap, body],
            gap,
            if (wide && !noFlow)
              row(muscles, 6, flow, 6)
            else if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: muscles),
                  gap,
                  Expanded(child: flow),
                ],
              )
            else ...[
              muscles,
              gap,
              flow,
            ],
            const SizedBox(height: 24),
            Text(l.ovToolsTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final t in AnalysisTool.values)
                  ActionChip(
                    key: Key('overview-tool-${t.slug}'),
                    label: Text(t.label(l)),
                    onPressed: () => context.go(path(t)),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// 두 칸을 [flex] 비율로 놓고 높이를 큰 쪽에 맞춘다. 안에 LayoutBuilder 가 있어 IntrinsicHeight 를 쓸 수 없다.
class _EqualRow extends MultiChildRenderObjectWidget {
  _EqualRow({required List<(int, Widget)> children})
    : flexes = [for (final c in children) c.$1],
      super(children: [for (final c in children) c.$2]);
  final List<int> flexes;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderEqualRow(flexes);

  @override
  void updateRenderObject(BuildContext context, _RenderEqualRow r) => r.flexes = flexes;
}

class _EqualData extends ContainerBoxParentData<RenderBox> {}

class _RenderEqualRow extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _EqualData>, RenderBoxContainerDefaultsMixin<RenderBox, _EqualData> {
  _RenderEqualRow(this._flexes);
  static const _gap = 16.0;
  List<int> _flexes;
  set flexes(List<int> v) {
    _flexes = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EqualData) child.parentData = _EqualData();
  }

  @override
  void performLayout() {
    final sum = _flexes.fold(0, (a, b) => a + b);
    final free = constraints.maxWidth - _gap * (_flexes.length - 1);
    final widths = [for (final f in _flexes) free * f / sum];
    var height = 0.0;
    var child = firstChild;
    // 1번째: 제 높이를 잰다. 2번째: 가장 큰 높이로 다시 놓는다.
    for (var i = 0; child != null; i++, child = childAfter(child)) {
      child.layout(BoxConstraints.tightFor(width: widths[i]), parentUsesSize: true);
      if (child.size.height > height) height = child.size.height;
    }
    child = firstChild;
    var x = 0.0;
    for (var i = 0; child != null; i++, child = childAfter(child)) {
      // 높이를 딱 고정하면(tight) 그 칸이 안에서 커져도('더 보기') 줄이 다시 재지 않으므로 아주 조금 여유를 둔다.
      final w = widths[i];
      child.layout(
        BoxConstraints(minWidth: w, maxWidth: w, minHeight: height, maxHeight: height + 0.01),
        parentUsesSize: true,
      );
      (child.parentData! as _EqualData).offset = Offset(x, 0);
      x += widths[i] + _gap;
    }
    size = constraints.constrain(Size(constraints.maxWidth, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
