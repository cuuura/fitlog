// 세트 표: 세트 한 줄 = 표 한 줄(세트 · 무게 · 횟수 · 선택 열 · 선택 체크). 줄을 누르면 [onRowTap](보통 세트 시트를 연다),
// 고르는 중인 줄은 연한 초록 배경. 맨 아래 점선 "+ 세트 추가  <마지막 세트 복사 힌트>" 버튼.
// 줄은 드래그 손잡이([SetTableRowData.handleKey])로 순서를 바꾼다(ReorderableDragStartListener).
// 화면 전용 타입을 모르는 범용 부품이라 문구는 모두 호출 쪽이 넘긴다(l10n은 호출 쪽 몫).
import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// 워밍업이면 true인 목록으로 세트 번호를 센다. 워밍업끼리, 본 세트끼리 따로 1부터.
/// 예) [true,true,false,false] → [1,2,1,2]. 표 라벨(W1, 1)과 시트 제목에 같이 쓴다.
List<int> setOrdinals(List<bool> warmups) {
  var w = 0, n = 0;
  return [for (final isWarmup in warmups) isWarmup ? ++w : ++n];
}

/// 표 한 줄의 표시 값. 모두 이미 만들어진 문자열이다.
class SetTableRowData {
  const SetTableRowData({
    required this.id,
    required this.label,
    required this.weight,
    required this.reps,
    this.last,
    this.warmup = false,
    this.selected = false,
    this.rowKey,
    this.handleKey,
  });

  /// 순서를 바꿔도 변하지 않는 값(줄의 ValueKey).
  final Object id;

  /// 세트 칸: 워밍업은 "W1", 본 세트는 "1".
  final String label;

  /// 무게 칸(표시 단위 숫자). 비면 "–".
  final String weight;

  /// 횟수 칸. 범위면 "8–10"처럼 미리 만들어 넘긴다. 비면 "–".
  final String reps;

  /// 마지막 열(RIR/RPE). [SetTable.lastHeader]가 있을 때만 보인다. 비면 "–".
  final String? last;
  final bool warmup, selected;

  /// 줄 전체(탭 영역)의 키. 예) `sched-set-row-<k>`.
  final Key? rowKey;

  /// 드래그 손잡이의 키. 예) `sched-set-handle-<k>`.
  final Key? handleKey;
}

class SetTable extends StatelessWidget {
  const SetTable({
    super.key,
    required this.rows,
    required this.setHeader,
    required this.weightHeader,
    required this.repsHeader,
    this.lastHeader,
    this.checkBuilder,
    this.onRowTap,
    this.onReorder,
    required this.addLabel,
    this.addHint,
    this.onAdd,
    this.addKey,
    this.listKey,
  });

  final List<SetTableRowData> rows;

  /// 머리글: 세트 · 무게(단위 포함, 예: kg) · 횟수 · (선택)RIR/RPE.
  final String setHeader, weightHeader, repsHeader;

  /// null이면 마지막 열이 없다.
  final String? lastHeader;

  /// 있으면 맨 오른쪽에 체크 열(완료 체크 등)을 만든다. 인자는 줄 번호.
  final Widget Function(BuildContext context, int index)? checkBuilder;

  /// 줄을 눌렀을 때(줄 번호).
  final ValueChanged<int>? onRowTap;

  /// 있으면 손잡이로 순서를 바꾼다(`onReorderItem`: 보정된 to). null이면 손잡이를 숨긴다.
  final void Function(int from, int to)? onReorder;

  /// "+ 세트 추가" 버튼. [addHint]는 그 옆 흐린 글씨(예: "80 × 8–10 복사"). [onAdd]가 null이면 비활성.
  final String addLabel;
  final String? addHint;
  final VoidCallback? onAdd;
  final Key? addKey;

  /// 줄 목록(ReorderableListView)의 키.
  final Key? listKey;

  static const double _handleW = 32, _labelW = 40, _checkW = 44;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final head = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final reorderable = onReorder != null;

    Widget header() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          if (reorderable) const SizedBox(width: _handleW),
          SizedBox(
            width: _labelW,
            child: Text(setHeader, style: head),
          ),
          Expanded(
            flex: 3,
            child: Text(weightHeader, style: head, textAlign: TextAlign.center),
          ),
          Expanded(
            flex: 3,
            child: Text(repsHeader, style: head, textAlign: TextAlign.center),
          ),
          if (lastHeader != null)
            Expanded(
              flex: 2,
              child: Text(
                lastHeader!,
                style: head,
                textAlign: TextAlign.center,
              ),
            ),
          if (checkBuilder != null) const SizedBox(width: _checkW),
        ],
      ),
    );

    Widget rowBody(BuildContext context, int i) {
      final r = rows[i];
      final style = theme.textTheme.bodyLarge;
      Widget cell(String t, int flex) => Expanded(
        flex: flex,
        child: Text(
          t.isEmpty ? '–' : t,
          style: style,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
      return Material(
        color: r.selected ? colors.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: r.rowKey,
          borderRadius: BorderRadius.circular(8),
          onTap: onRowTap == null ? null : () => onRowTap!(i),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                if (reorderable)
                  ReorderableDragStartListener(
                    index: i,
                    child: SizedBox(
                      key: r.handleKey,
                      width: _handleW,
                      height: 48,
                      child: const Icon(Icons.drag_handle, size: 20),
                    ),
                  ),
                SizedBox(
                  width: _labelW,
                  child: Text(
                    r.label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: r.warmup
                          ? theme.colorScheme.onSurfaceVariant
                          : null,
                    ),
                  ),
                ),
                cell(r.weight, 3),
                cell(r.reps, 3),
                if (lastHeader != null) cell(r.last ?? '', 2),
                if (checkBuilder != null)
                  SizedBox(width: _checkW, child: checkBuilder!(context, i)),
              ],
            ),
          ),
        ),
      );
    }

    final list = ReorderableListView.builder(
      key: listKey,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: rows.length,
      onReorderItem: onReorder ?? (_, _) {},
      proxyDecorator: (child, _, _) => Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(8),
        child: child,
      ),
      itemBuilder: (context, i) =>
          KeyedSubtree(key: ValueKey(rows[i].id), child: rowBody(context, i)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header(),
        list,
        const SizedBox(height: 6),
        _DashedAddButton(
          key: addKey,
          label: addLabel,
          hint: addHint,
          onTap: onAdd,
        ),
      ],
    );
  }
}

class _DashedAddButton extends StatelessWidget {
  const _DashedAddButton({
    super.key,
    required this.label,
    this.hint,
    this.onTap,
  });
  final String label;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    final color = enabled ? theme.colorScheme.primary : theme.disabledColor;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: CustomPaint(
        painter: _DashedBorder(color: theme.colorScheme.outline, radius: 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add, size: 18, color: color),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(color: color),
                ),
                if (hint != null && hint!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      hint!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    for (final PathMetric m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 8) {
        canvas.drawPath(m.extractPath(d, (d + 4).clamp(0, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius;
}
