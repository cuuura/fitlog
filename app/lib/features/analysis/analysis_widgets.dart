// 분석 화면 공용 조각: 카드, 칩, 스파크라인, 작은 막대, 로딩·오류·빈 상태, 반응형 칸 배치.
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';

/// 넓은 화면 기준(px).
const analysisWide = 1000.0;

/// 분석 화면 안쪽 최대 폭. 넓은 모니터에서 카드가 늘어지지 않게 한다.
const analysisMaxWidth = 1400.0;

/// 숫자 하나를 짧게: 정수면 소수점 없이, 아니면 [digits] 자리.
String fmtNum(double v, {int digits = 1}) {
  final s = v.toStringAsFixed(digits);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

String fmtSigned(double v, {int digits = 1}) => '${v >= 0 ? '+' : '−'}${fmtNum(v.abs(), digits: digits)}';

/// 큰 숫자 글꼴. Barlow 에는 한글·화살표가 없어, 숫자·기호뿐일 때만 쓰고 한글이 섞이면 본문 글꼴로 비슷하게 그린다.
TextStyle numStyle(BuildContext context, double size, String text, {FontWeight weight = FontWeight.w700}) {
  final ascii = text.runes.every((r) => r < 0x80);
  return ascii
      ? AppNum.style(context, size, weight: weight)
      : TextStyle(fontSize: size * 0.9, fontWeight: weight, height: 1.1, color: AppColors.of(context).fg);
}

String fmtPct(double fraction, {int digits = 0}) => '${fmtNum(fraction * 100, digits: digits)}%';

/// kg 값을 표시 단위로. [exerciseId] 가 있으면 그 종목의 단위, 없으면(합계·체중) 설정의 기본 단위.
WeightUnit analysisUnit(WidgetRef ref, String? exerciseId) {
  if (exerciseId != null) return ref.watch(exerciseUnitProvider(exerciseId));
  return ref.watch(settingsProvider.select((s) => s.weightUnit));
}

String fmtKg(double kg, WeightUnit unit, {bool withUnit = true}) => Units.format(kg, unit, withUnit: withUnit);

/// 상태 색 의미: 초록=정상, 호박=주의, 주황빨강=경고.
enum Tone { good, caution, bad, neutral }

Color toneColor(AppColors c, Tone t) => switch (t) {
  Tone.good => c.accent,
  Tone.caution => c.pr,
  Tone.bad => c.fail,
  Tone.neutral => c.surface3,
};

/// 부위 점수 색 의미: ≥65 경고, ≥45 주의, ≥25 낮음(초록), 그 밖은 회복됨.
Tone scoreTone(num score) => score >= 65
    ? Tone.bad
    : score >= 45
    ? Tone.caution
    : score >= 25
    ? Tone.good
    : Tone.neutral;

class AnChip extends StatelessWidget {
  const AnChip(this.text, {super.key, this.tone = Tone.neutral, this.onTap, this.selected = false, this.leading});
  final String text;
  final IconData? leading;
  final Tone tone;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final (bg, fg) = switch (tone) {
      Tone.good => (c.accentSoft, c.accentStrong),
      Tone.caution => (c.prSoft, c.pr),
      Tone.bad => (c.failSoft, c.fail),
      Tone.neutral => (c.surface3, c.fg2),
    };
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
        border: selected ? Border.all(color: fg, width: 1.2) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[Icon(leading, size: 14, color: fg), const SizedBox(width: 2)],
          Flexible(child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg))),
        ],
      ),
    );
    if (onTap == null) return chip;
    return InkWell(borderRadius: BorderRadius.circular(99), onTap: onTap, child: chip);
  }
}

/// 제목 + 본문 카드. [warn] 이면 경고색 테두리.
class AnCard extends StatelessWidget {
  const AnCard({super.key, this.title, this.small, this.trailing, this.warn = false, required this.child, this.padding = 16});
  final String? title;
  final String? small;
  final Widget? trailing;
  final bool warn;
  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: warn ? c.fail : c.line),
        boxShadow: warn ? [BoxShadow(color: c.fail, spreadRadius: 0.5)] : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(child: Text(title!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                        if (small != null) ...[
                          const SizedBox(width: 8),
                          Flexible(child: Text(small!, style: TextStyle(fontSize: 12, color: c.fg2))),
                        ],
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

Widget muted(BuildContext context, String text, {double size = 12.5, Key? key}) =>
    Text(text, key: key, style: TextStyle(fontSize: size, height: 1.4, color: AppColors.of(context).fg2));

/// 작은 꺾은선. null 값은 건너뛰어 앞뒤 점을 잇는다.
class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.values, required this.color, this.height = 36, this.strokeWidth = 2.5});
  final List<double?> values;
  final Color color;
  final double height;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: _SparkPainter(values, color, strokeWidth)));
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color, this.strokeWidth);
  final List<double?> values;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = [for (var i = 0; i < values.length; i++) if (values[i] != null) (i, values[i]!)];
    if (pts.isEmpty) return;
    final mn = pts.map((p) => p.$2).reduce(math.min);
    final mx = pts.map((p) => p.$2).reduce(math.max);
    final n = math.max(values.length - 1, 1);
    Offset at((int, double) p) =>
        Offset(p.$1 * size.width / n, size.height - 3 - (p.$2 - mn) / (mx - mn == 0 ? 1 : mx - mn) * (size.height - 6));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    if (pts.length == 1) {
      canvas.drawCircle(at(pts.first), strokeWidth, paint..style = PaintingStyle.fill);
      return;
    }
    final path = Path()..moveTo(at(pts.first).dx, at(pts.first).dy);
    for (final p in pts.skip(1)) {
      final o = at(p);
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.values != values || old.color != color;
}

/// 라벨 + 가로 막대(0~1).
class MiniBar extends StatelessWidget {
  const MiniBar({super.key, required this.label, required this.fraction, required this.color, this.value, this.labelWidth = 78});
  final String label;
  final double fraction;
  final Color color;
  final String? value;
  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: c.fg2)),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              height: 7,
              decoration: BoxDecoration(color: c.surface3, borderRadius: BorderRadius.circular(4)),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: fraction.clamp(0.0, 1.0).toDouble(),
                child: Container(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4))),
              ),
            ),
          ),
          if (value != null) ...[
            const SizedBox(width: 8),
            Text(value!, style: numStyle(context, 13, value!, weight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }
}

/// 로딩·오류(다시 시도)·빈 상태를 한곳에서 처리한다. [isEmpty] 가 true 면 빈 상태 문구.
class AnAsync<T> extends StatelessWidget {
  const AnAsync({
    super.key,
    required this.value,
    required this.onRetry,
    required this.builder,
    this.isEmpty,
    this.emptyText,
  });
  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(BuildContext context, T data) builder;
  final bool Function(T data)? isEmpty;
  final String? emptyText;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (value.hasError && !value.hasValue) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.analysisLoadFailed, key: const Key('analysis-error'), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(key: const Key('analysis-retry'), onPressed: onRetry, child: Text(l.commonRetry)),
            ],
          ),
        ),
      );
    }
    final data = value.value;
    if (data == null) {
      return const Center(
        child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(key: Key('analysis-loading'))),
      );
    }
    if (isEmpty?.call(data) ?? false) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(emptyText ?? l.analysisEmpty, key: const Key('analysis-empty'), textAlign: TextAlign.center),
        ),
      );
    }
    return builder(context, data);
  }
}

/// 열 배치. 넓으면 [flex] 비율의 가로 열, 좁으면 세로로 쌓는다.
class AnColumns extends StatelessWidget {
  const AnColumns({super.key, required this.children, this.flex, this.wideAt = 900, this.gap = 16});
  final List<Widget> children;
  final List<int>? flex;
  final double wideAt;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth >= wideAt) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, w) in children.indexed) ...[
              if (i > 0) SizedBox(width: gap),
              Expanded(flex: flex?[i] ?? 1, child: w),
            ],
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, w) in children.indexed) ...[if (i > 0) SizedBox(height: gap), w],
        ],
      );
    },
  );
}

/// 세로로 쌓되 칸 사이 간격을 둔다.
class AnStack extends StatelessWidget {
  const AnStack({super.key, required this.children, this.gap = 16});
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, w) in children.indexed) ...[if (i > 0) SizedBox(height: gap), w],
    ],
  );
}

/// 표 한 줄 느낌의 라벨-값(오른쪽 정렬 숫자).
class AnRow extends StatelessWidget {
  const AnRow(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(value, style: numStyle(context, 16, value, weight: FontWeight.w600)),
      ],
    ),
  );
}

/// 화면 위쪽 제목줄(제목 + 부제 + 오른쪽 동작).
class AnHead extends StatelessWidget {
  const AnHead({super.key, required this.title, this.sub, this.actions = const []});
  final String title;
  final String? sub;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            if (sub != null) ...[const SizedBox(height: 4), muted(context, sub!, size: 13.5)],
          ],
        ),
      ),
      ...actions,
    ],
  );
}

/// 화면 공통 바깥 틀: 스크롤 + 가운데 정렬 + 최대 폭.
class AnPage extends StatelessWidget {
  const AnPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Center(
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: analysisMaxWidth), child: child),
        ),
      ),
    ),
  );
}

/// 주 시작일(yyyy-MM-dd)을 "M/d" 로.
String weekShort(String weekStart) {
  final d = DateTime.tryParse(weekStart);
  return d == null ? weekStart : '${d.month}/${d.day}';
}

/// 기간(주) 고르는 버튼. 4·8·12·26주.
class AnPeriodMenu extends StatelessWidget {
  const AnPeriodMenu({super.key, required this.weeks, required this.onChanged, this.options = const [4, 8, 12, 26]});
  final int weeks;
  final ValueChanged<int> onChanged;
  final List<int> options;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return PopupMenuButton<int>(
      key: const Key('analysis-period'),
      tooltip: l.analysisPeriodLabel(weeks),
      initialValue: weeks,
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final w in options) PopupMenuItem(value: w, key: Key('analysis-period-$w'), child: Text(l.analysisPeriodOption(w))),
      ],
      child: IgnorePointer(
        child: OutlinedButton.icon(
          onPressed: () {},
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.arrow_drop_down),
          label: Text(l.analysisPeriodLabel(weeks)),
        ),
      ),
    );
  }
}
