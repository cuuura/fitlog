// 이번 주·계획 달력이 같이 쓰는 작은 위젯과 표시 함수.
import 'package:material_ui/material_ui.dart';

import '../../../core/api/dto.dart';
import '../../../core/theme.dart';
import '../../../core/units.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../../exercise_picker/exercise_labels.dart';
import '../../programs/program_common.dart' show programWeekdayCodes, weekdayLabel;
import 'web_plan_data.dart';

/// 웹 화면의 넓은 레이아웃 기준(공통 규칙).
const kWebWideBreakpoint = 1000.0;

String weekdayName(AppLocalizations l, DateTime d) => weekdayLabel(l, programWeekdayCodes[d.weekday - 1]);

/// 종목 이름을 찾는 도우미. 종목 목록이 아직 없으면 계획에 적힌 이름(슬롯 라벨·키)을 쓴다.
class WebNames {
  const WebNames(this.map);
  final Map<String, Exercise> map;

  String of(BuildContext context, WebExerciseLine l) {
    final e = l.exerciseId == null ? null : map[l.exerciseId];
    return e == null ? l.fallbackName : exerciseDisplayName(context, e);
  }
}

/// "8-12", "5+", "45s".
String webRepsText(WebSetLine s) {
  if (s.durationSec != null) return '${s.durationSec}s';
  final r = s.reps;
  if (r == null) return '-';
  return '$r${s.repsMax != null && s.repsMax! > r ? '-${s.repsMax}' : ''}${s.isAmrap ? '+' : ''}';
}

/// "95 × 1+" (무게가 없으면 횟수만).
String webTopSetText(WebSetLine s, WeightUnit unit) {
  final reps = webRepsText(s);
  final w = s.weightKg;
  if (w == null || w <= 0) return reps;
  return '${Units.format(w, unit, withUnit: false)} × $reps';
}

/// "5×5 · 85": 작업 세트 수 × 첫 세트 횟수 · 가장 무거운 무게.
String webLineSummary(AppLocalizations l, WebExerciseLine line, WeightUnit unit) {
  final work = line.workSets.toList();
  if (work.isEmpty) return '';
  final base = l.webPlanSetsReps(work.length, webRepsText(work.first));
  final top = line.topSet?.weightKg;
  if (top == null || top <= 0) return base;
  return '$base · ${Units.format(top, unit, withUnit: false)}';
}

enum WebTone { neutral, green, amber, fail, ai }

/// 작은 상태 칩. 색 의미는 공통 규칙(초록=행동/정상, 호박=주의, 주황빨강=실패, 파랑=AI).
class WebChip extends StatelessWidget {
  const WebChip(this.text, {super.key, this.tone = WebTone.neutral, this.dashed = false});
  final String text;
  final WebTone tone;

  /// 추정값(예상)을 표시할 때 점선 테두리.
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final (bg, fg) = switch (tone) {
      WebTone.neutral => (c.surface3, c.fg2),
      WebTone.green => (c.accentSoft, c.accentStrong),
      WebTone.amber => (c.prSoft, c.pr),
      WebTone.fail => (c.failSoft, c.fail),
      WebTone.ai => (c.aiSoft, c.ai),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: dashed ? Colors.transparent : bg,
        borderRadius: BorderRadius.circular(999),
        border: dashed ? Border.all(color: fg.withValues(alpha: 0.6)) : null,
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

/// 제목줄이 있는 카드.
class WebCard extends StatelessWidget {
  const WebCard({super.key, required this.title, this.trailing, this.subtitle, required this.child});
  final String title;
  final Widget? trailing;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ?trailing,
              if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 12, color: c.fg2)),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// 두 칸(넓은 화면) 또는 한 칸(좁은 화면)으로 나누는 배치.
class WebTwoColumn extends StatelessWidget {
  const WebTwoColumn({super.key, required this.left, required this.right, this.leftFlex = 1.35, this.rightFlex = 1});
  final Widget left;
  final Widget right;
  final double leftFlex;
  final double rightFlex;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= kWebWideBreakpoint - 48) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: (leftFlex * 100).round(), child: left),
              const SizedBox(width: 16),
              Expanded(flex: (rightFlex * 100).round(), child: right),
            ],
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, const SizedBox(height: 16), right]);
      },
    );
  }
}

/// 화면 위쪽 제목줄: 제목·부제 + 오른쪽 버튼들(좁으면 아래로 줄바꿈).
class WebPageHeader extends StatelessWidget {
  const WebPageHeader({super.key, required this.title, required this.subtitle, this.actions = const []});
  final String title;
  final String subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(header: true, child: Text(title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700))),
            const SizedBox(height: 2),
            Text(subtitle, key: const Key('web-page-subtitle'), style: TextStyle(color: c.fg2)),
          ],
        ),
        Wrap(spacing: 8, runSpacing: 8, children: actions),
      ],
    );
  }
}

/// 비어 있을 때 보여 주는 안내와 버튼.
class WebEmptyState extends StatelessWidget {
  const WebEmptyState({super.key, required this.title, required this.body, required this.button, required this.onPressed});
  final String title;
  final String body;
  final String button;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    return Container(
      key: const Key('web-empty'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line),
      ),
      child: Column(
        children: [
          Icon(Icons.event_note_outlined, size: 40, color: c.fg2),
          const SizedBox(height: 12),
          Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700), textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(body, style: TextStyle(color: c.fg2), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(key: const Key('web-empty-button'), onPressed: onPressed, child: Text(button)),
        ],
      ),
    );
  }
}

/// 목록을 못 읽었을 때의 한 줄 안내와 다시 시도.
class WebErrorLine extends StatelessWidget {
  const WebErrorLine({super.key, required this.text, required this.retryLabel, required this.onRetry});
  final String text;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      key: const Key('web-error'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: c.failSoft, borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          Expanded(child: Text(text, style: TextStyle(color: c.fail))),
          TextButton(onPressed: onRetry, child: Text(retryLabel)),
        ],
      ),
    );
  }
}
