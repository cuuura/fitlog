// P2 소유. 맞추기 화면(program_start_page)의 카드·칸 위젯.
// 입력 중에는 칸 하나(와 그 칸을 보는 요약)만 다시 그린다: 값은 TextEditingController·ValueNotifier로만 흐른다.
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/one_rm_notice.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/weight_meaning.dart';
import '../../core/ui/weight_step.dart';
import '../../core/units.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';
import '../session/session_controller.dart' show exerciseMapProvider;
import 'infer_sheet.dart';
import 'program_phase.dart';
import 'program_common.dart';
import 'programs_providers.dart';
import 'slot_ui.dart';

String startDateText(AppLocalizations l, DateTime d) =>
    l.programStartDateLabel(d.month, d.day, weekdayLabel(l, programWeekdayCodes[d.weekday - 1]));

String weekdaysText(AppLocalizations l, Iterable<String> days) => days.map((d) => weekdayLabel(l, d)).join('·');

/// 이 프로그램과 겹치는 기존 인스턴스(같은 프로그램이거나 운동 요일이 하나라도 같음).
class StartOverlap {
  const StartOverlap(this.running, this.days, this.same);
  final RunningProgram running;
  final List<String> days;
  final bool same;
  bool get paused => running.instance.status == InstanceStatus.PAUSED;
}

/// [def]는 요일을 바꾼 정의(없으면 프로그램 정의 그대로).
List<StartOverlap> computeOverlaps(StartView v, [Map<String, Object?>? def]) {
  final mine = programWeekdays(def ?? v.program.definition);
  return [
    for (final r in v.running)
      if (r.instance.programId == v.program.id || r.weekdays.any(mine.contains))
        StartOverlap(r, [for (final d in r.weekdays) if (mine.contains(d)) d], r.instance.programId == v.program.id),
  ];
}

enum StartChipTone { ok, warn, neutral }

class StartChip extends StatelessWidget {
  const StartChip(this.text, this.tone, {super.key});
  final String text;
  final StartChipTone tone;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final (bg, fg) = switch (tone) {
      StartChipTone.ok => (c.accentSoft, c.accentStrong),
      StartChipTone.warn => (c.warnSoft, c.warn),
      StartChipTone.neutral => (null, c.fg2),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        border: bg == null ? Border.all(color: c.line) : null,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: fg)),
    );
  }
}

/// 접히는 설정 카드: 제목 + 요약 한 줄 + 상태 칩.
class StartCard extends StatelessWidget {
  const StartCard({
    super.key,
    required this.title,
    required this.summary,
    this.chip,
    required this.expanded,
    required this.child,
  });
  final String title;
  final Widget summary;
  final Widget? chip;
  final ValueNotifier<bool> expanded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: ValueListenableBuilder<bool>(
        valueListenable: expanded,
        builder: (context, open, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              expanded: open,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () => expanded.value = !open,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [Text(title, style: theme.textTheme.titleSmall), ?chip],
                              ),
                              DefaultTextStyle.merge(
                                style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                child: summary,
                              ),
                            ],
                          ),
                        ),
                        Icon(open ? Icons.expand_less : Icons.expand_more, color: c.fg2),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (open) Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), child: child),
          ],
        ),
      ),
    );
  }
}

/// 미리 계산 결과 상태. data가 null이면 기존(날짜·종목) 표시로 돌아간다.
class StartPreviewState {
  const StartPreviewState({this.data, this.loading = false});
  final StartPreview? data;

  /// 입력이 바뀌어 새 결과를 기다리는 중(이전 결과를 흐리게 보인다).
  final bool loading;
}

/// 운동 id → 그 운동의 표시 단위(없으면 kg).
typedef UnitOfExercise = WeightUnit Function(String? exerciseId);

/// 맨 위 "첫 운동 · 날짜 · 그날 종목". 미리 계산이 있으면 세트×횟수@무게와 예상 시간을 보이고,
/// 없으면(칸이 비었거나 실패·오프라인) 날짜·종목과 "무게를 채우면 세트가 보여요". 앱은 무게를 계산하지 않는다.
class FirstWorkoutBanner extends StatelessWidget {
  const FirstWorkoutBanner({
    super.key,
    required this.view,
    required this.startDate,
    required this.policy,
    required this.weekdays,
    required this.preview,
    required this.unitOf,
    this.slotChoices,
  });
  final StartView view;

  /// 맞추기 화면에서 고른 슬롯 종목(lift 키 → 종목). 미리 계산 줄 이름에 쓴다.
  final ValueListenable<Map<String, LiftRef>>? slotChoices;
  final ValueListenable<DateTime> startDate;
  final ValueListenable<SkipPolicy> policy;
  final ValueListenable<Map<String, String>> weekdays;
  final ValueListenable<StartPreviewState> preview;
  final UnitOfExercise unitOf;

  @override
  Widget build(BuildContext context) {
    final def0 = view.program.definition;
    if (programFirstDay(def0) == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([startDate, policy, weekdays, preview, ?slotChoices]),
      builder: (context, _) {
        final def = definitionWithWeekdays(def0, weekdays.value);
        final first = programFirstDay(def)!;
        final names = [for (final k in first.lifts) view.lifts[k]?.name(context) ?? k];
        final date = firstWorkoutDate(def, startDate.value, policy.value);
        final st = preview.value;
        final w = st.data?.workouts.firstOrNull;
        final minutes = w?.estimatedMinutes;
        final muted = theme.textTheme.bodyMedium?.copyWith(color: c.fg2);
        return Container(
          key: const Key('start-first'),
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(AppRadius.md)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(l.programStartFirstTitle(startDateText(l, date)), style: theme.textTheme.titleSmall)),
                  if (minutes != null)
                    Text(l.programStartPreviewMinutes(minutes), key: const Key('start-preview-minutes'), style: muted),
                ],
              ),
              const SizedBox(height: 2),
              Text([if (first.name.isNotEmpty) first.name, ...names].join(' · '), style: muted),
              if (w != null && w.exercises.isNotEmpty)
                Opacity(
                  opacity: st.loading ? 0.5 : 1,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      key: const Key('start-preview-sets'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final e in w.exercises)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    plannedTitle(
                                      l,
                                      e,
                                      slotChoices?.value[e.key]?.name(context) ?? view.lifts[e.key]?.name(context),
                                    ),
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    summarizePlannedSets(e.sets, unitOf(e.exerciseId), l),
                                    key: Key('start-preview-${e.key}'),
                                    textAlign: TextAlign.end,
                                    style: AppNum.table(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    l.programStartPreviewHint,
                    key: const Key('start-preview-hint'),
                    style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 겹침 알림 + "같이 진행 / 기존 것 일시정지".
class OverlapNotice extends StatelessWidget {
  const OverlapNotice({super.key, required this.overlaps, required this.pauseOthers});
  final ValueListenable<List<StartOverlap>> overlaps;
  final ValueNotifier<bool> pauseOthers;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<StartOverlap>>(
    valueListenable: overlaps,
    builder: (context, list, _) => list.isEmpty
        ? const SizedBox.shrink()
        : Padding(padding: const EdgeInsets.only(top: 12), child: _notice(context, list)),
  );

  Widget _notice(BuildContext context, List<StartOverlap> overlaps) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    final hasActive = overlaps.any((o) => !o.paused);
    return Container(
      key: const Key('start-overlap'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.warnSoft,
        border: Border.all(color: c.warn),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final o in overlaps)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                o.same || o.days.isEmpty
                    ? l.programStartOverlapSame(o.running.instance.name)
                    : l.programStartOverlapDays(o.running.instance.name, weekdaysText(l, o.days)),
                style: theme.textTheme.titleSmall,
              ),
            ),
          ValueListenableBuilder<bool>(
            valueListenable: pauseOthers,
            builder: (context, pause, _) => Text(
              !hasActive
                  ? l.programStartOverlapPaused
                  : (pause ? l.programStartOverlapPause : l.programStartOverlapBoth),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          if (hasActive) ...[
            const SizedBox(height: 10),
            ValueListenableBuilder<bool>(
              valueListenable: pauseOthers,
              builder: (context, pause, _) => SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  key: const Key('start-keep'),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(l.programStartKeepBoth, maxLines: 2, textAlign: TextAlign.center),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text(l.programStartKeepPause, maxLines: 2, textAlign: TextAlign.center),
                    ),
                  ],
                  selected: {pause},
                  onSelectionChanged: (s) => pauseOthers.value = s.first,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ───────────────────────── 시작 무게 ─────────────────────────

enum _SrcKind { measured, estimated, calculated, inferred }

/// 모르는 출처 값(앞으로 새 출처가 추가돼도)은 null로 보고 칩·근거 없이 그린다.
_SrcKind? _sourceKind(SuggestItem s) => switch (s.oneRmSource?.name) {
  'MEASURED' => _SrcKind.measured,
  'ESTIMATED' => _SrcKind.estimated,
  'CALCULATED' => _SrcKind.calculated,
  'INFERRED' => _SrcKind.inferred,
  _ => null,
};

String _itemId(SuggestItem s) => '${s.needs.name}:${s.key}';

typedef StartDetail = ({String path, String message});

class WeightsSection extends StatelessWidget {
  const WeightsSection({
    super.key,
    required this.items,
    required this.nameOf,
    required this.controllers,
    required this.focusNodes,
    required this.rowKeys,
    required this.unitOf,
    required this.expanded,
    required this.optionalExpanded,
    required this.derivedExpanded,
    required this.submitted,
    required this.details,
    required this.nameOfKey,
    this.rpe = false,
    this.minStepKg = 2.5,
    this.wide = false,
    this.canInfer = true,
  });

  /// PC 웹 넓은 화면: 종목 칸을 2열로 놓고 입력 칸을 작게 만든다(좁은 폭이면 1열).
  final bool wide;

  /// '다른 종목에서 유추' 버튼을 보일지.
  final bool canInfer;

  /// 사용자 가장 작은 원판 단위(kg). "가볍게" 제안 반올림에 쓴다.
  final double minStepKg;

  /// true면 RPE 카드(기준 1RM 입력, E1RM 항목만): 제목·설명이 다르고 추천값/가볍게 선택과 빈 봉 채우기는 없다.
  final bool rpe;
  final List<SuggestItem> items;
  final String Function(SuggestItem) nameOf;

  /// lift 키 → 종목 이름(자동 계산 근거 "<기준 종목> × 80%"용).
  final String Function(String key) nameOfKey;
  final ValueNotifier<bool> derivedExpanded;
  final Map<String, TextEditingController> controllers;
  final Map<String, FocusNode> focusNodes;
  final Map<String, GlobalKey> rowKeys;

  /// 칸(종목)별 표시 단위. 종목마다 kg·lb가 다를 수 있다.
  final WeightUnit Function(SuggestItem) unitOf;
  final ValueNotifier<bool> expanded;
  final ValueNotifier<bool> optionalExpanded;
  final ValueListenable<bool> submitted;
  final ValueListenable<List<StartDetail>> details;

  Listenable get _all => Listenable.merge(controllers.values.toList());
  List<SuggestItem> get _required => [for (final s in items) if (!s.canSkip) s];
  List<SuggestItem> get _optional => [for (final s in items) if (s.canSkip && !s.isDerived) s];
  List<SuggestItem> get _derived => [for (final s in items) if (s.isDerived) s];

  double? _kg(SuggestItem s) {
    final v = parseNumber(controllers[_itemId(s)]!.text);
    return v == null || v <= 0 ? null : Units.fromDisplay(v, unitOf(s));
  }

  void _setKg(SuggestItem s, double kg) =>
      controllers[_itemId(s)]!.text = Units.format(kg, unitOf(s), withUnit: false);

  double _light(SuggestItem s, double sug) => Units.roundPlate(sug * 0.9, unitOf(s), minStepKg: minStepKg);

  /// 모든 칸이 같은 단위면 그 단위, 섞여 있으면 null.
  WeightUnit? get _commonUnit {
    final us = {for (final s in items) unitOf(s)};
    return us.length == 1 ? us.first : null;
  }

  int? _selectedPreset() {
    final withSug = [for (final s in items) if (s.suggestedKg != null) s];
    if (withSug.isEmpty) return null;
    bool all(double Function(SuggestItem, double) f) => withSug.every((s) {
      final v = _kg(s);
      return v != null && (v - f(s, s.suggestedKg!)).abs() < 0.011;
    });
    if (all((s, x) => x)) return 0;
    if (all(_light)) return 1;
    return null;
  }

  void _applyPreset(int p) {
    for (final s in items) {
      final sug = s.suggestedKg;
      if (sug != null) _setKg(s, p == 0 ? sug : _light(s, sug));
    }
  }

  /// 빈 봉(20kg, 데드리프트류는 원판 포함 40kg)으로 비어 있는 필수 칸을 채운다.
  void _fillBar() {
    for (final s in _required) {
      if (_kg(s) != null) continue;
      final name = '${s.key} ${nameOf(s)}'.toLowerCase();
      _setKg(s, name.contains('deadlift') || name.contains('데드') ? 40 : 20);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final req = _required;
    final opt = _optional;
    final der = _derived;
    final anyTm = items.any((s) => s.needs == SuggestNeeds.TM);
    final anySug = !rpe && items.any((s) => s.suggestedKg != null);
    final anyNoSug = !rpe && req.any((s) => s.suggestedKg == null);

    Widget row(SuggestItem s) => WeightRow(
      key: rowKeys[_itemId(s)],
      item: s,
      name: nameOf(s),
      controller: controllers[_itemId(s)]!,
      focus: focusNodes[_itemId(s)]!,
      unit: unitOf(s),
      submitted: submitted,
      details: details,
      compact: wide,
      canInfer: canInfer,
      basis: s.isDerived
          ? l.programStartDerivedBasis(nameOfKey(s.derivedFrom!), ((s.derivedRatio ?? 0) * 100).round())
          : null,
    );

    List<Widget> rowsOf(List<SuggestItem> list) {
      if (list.isEmpty) return const [];
      if (!wide) return [for (final s in list) ...[row(s), const SizedBox(height: 10)]];
      return [
        LayoutBuilder(
          builder: (context, box) {
            const gap = 12.0;
            final cols = box.maxWidth >= 560 ? 2 : 1;
            final w = (box.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [for (final s in list) SizedBox(width: w, child: row(s))],
            );
          },
        ),
        const SizedBox(height: 10),
      ];
    }

    return StartCard(
      key: Key(rpe ? 'start-rpe-card' : 'start-weights-card'),
      title: rpe ? l.programStartRpeTitle : l.programStartWeightsTitle,
      expanded: expanded,
      summary: ListenableBuilder(
        listenable: _all,
        builder: (context, _) {
          final filled = [for (final s in req) if (_kg(s) != null) s];
          if (filled.length < req.length) {
            final missing = [for (final s in req) if (_kg(s) == null) nameOf(s)];
            return Text(l.programStartWeightsMissing(missing.join(', ')));
          }
          final common = _commonUnit;
          if (common == null) {
            // 단위가 섞이면 종목마다 단위를 붙인다.
            return Text(filled.map((s) => '${nameOf(s)} ${Units.format(_kg(s)!, unitOf(s))}').join(' · '));
          }
          final text = filled.map((s) => '${nameOf(s)} ${Units.format(_kg(s)!, common, withUnit: false)}').join(' · ');
          return Text('$text ${common == WeightUnit.KG ? 'kg' : 'lb'}');
        },
      ),
      chip: req.isEmpty
          ? null
          : ListenableBuilder(
              listenable: _all,
              builder: (context, _) {
                final need = req.where((s) => _kg(s) == null).length;
                return need == 0
                    ? StartChip(l.programStartWeightsReady(req.length), StartChipTone.ok, key: const Key('start-weights-chip'))
                    : StartChip(l.programStartWeightsNeed(need), StartChipTone.warn, key: const Key('start-weights-chip'));
              },
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (anyTm) ...[
            Text(l.programStartWeightsHelp, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
            const SizedBox(height: 10),
          ],
          if (rpe) ...[
            Text(
              l.programStartRpeHelp,
              key: const Key('start-rpe-help'),
              style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
            ),
            const SizedBox(height: 10),
          ],
          if (anySug) ...[
            ListenableBuilder(
              listenable: _all,
              builder: (context, _) {
                final sel = _selectedPreset();
                return SegmentedButton<int>(
                  key: const Key('start-preset'),
                  showSelectedIcon: false,
                  emptySelectionAllowed: true,
                  segments: [
                    ButtonSegment(value: 0, label: Text(l.programStartPresetSuggest, maxLines: 2, textAlign: TextAlign.center)),
                    ButtonSegment(value: 1, label: Text(l.programStartPresetLight, maxLines: 2, textAlign: TextAlign.center)),
                  ],
                  selected: {?sel},
                  onSelectionChanged: (s) {
                    if (s.isNotEmpty) _applyPreset(s.first);
                  },
                );
              },
            ),
            const SizedBox(height: 10),
          ],
          if (items.isNotEmpty) ...[
          ],
          ...rowsOf(req),
          if (anyNoSug) ...[
            Text(l.programStartNoRecordHint, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('start-fill-bar'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _fillBar,
                child: Text(l.programStartFillBar),
              ),
            ),
          ],
          if (der.isNotEmpty)
            Column(
              key: const Key('start-derived-group'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: derivedExpanded,
                  builder: (context, open, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: const Key('start-derived-toggle'),
                          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                          onPressed: () => derivedExpanded.value = !open,
                          icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                          label: Text(l.programStartDerivedTitle(der.length)),
                        ),
                      ),
                      if (open) ...[
                        Text(l.programStartDerivedHelp, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
                        const SizedBox(height: 10),
                        ...rowsOf(der),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          if (opt.isNotEmpty)
            ValueListenableBuilder<bool>(
              valueListenable: optionalExpanded,
              builder: (context, open, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const Key('start-optional-toggle'),
                      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                      onPressed: () => optionalExpanded.value = !open,
                      icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                      label: Text(l.programStartOptionalGroup(opt.length)),
                    ),
                  ),
                  if (open) ...[
                    Text(
                      l.programStartFirstSessionNote,
                      key: const Key('start-first-session-note'),
                      style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
                    ),
                    const SizedBox(height: 10),
                    ...rowsOf(opt),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 종목 하나의 무게 칸. 이 칸 안의 변화만 이 위젯에서 다시 그린다.
class WeightRow extends ConsumerStatefulWidget {
  const WeightRow({
    super.key,
    required this.item,
    required this.name,
    required this.controller,
    required this.focus,
    required this.unit,
    required this.submitted,
    required this.details,
    this.basis,
    this.compact = false,
    this.canInfer = true,
  });

  final bool canInfer;

  /// PC 웹: 입력 칸을 폭 150 안에 두고 가감 버튼을 그 아래 왼쪽 정렬로 둔다(카드 끝까지 늘리지 않는다).
  final bool compact;

  /// 있으면 근거 줄을 이 문구로 바꾼다(자동 계산 종목).
  final String? basis;
  final SuggestItem item;
  final String name;
  final TextEditingController controller;
  final FocusNode focus;
  final WeightUnit unit;
  final ValueListenable<bool> submitted;
  final ValueListenable<List<StartDetail>> details;

  @override
  ConsumerState<WeightRow> createState() => _WeightRowState();
}

class _WeightRowState extends ConsumerState<WeightRow> {
  final _calcW = TextEditingController();
  final _calcR = TextEditingController();
  bool _calcOpen = false;
  bool _calcBad = false;
  String? _calcNote;

  /// 시트에서 직접 유추해 적용한 근거(없으면 null).
  InferredOneRm? _inferred;

  /// 1RM 입력 칸(기본). TM·작업 무게는 이 값 × 프로그램 비율을 원판 단위로 반올림해 [WeightRow.controller]에 넣는다.
  /// 2026-12-01 사용자: "1RM을 기준으로 계산해줘야 옳다" → 시작 화면은 1RM 입력이 기본, 직접 입력은 보조.
  final _rm = TextEditingController();
  bool _direct = false;
  bool _sync = false;

  SuggestItem get s => widget.item;

  /// 1RM으로 입력받는 줄인가(TM·작업 무게이고 자동 계산 종목이 아니며 직접 입력을 고르지 않음).
  bool get _rmMode => !_direct && !_assisted && s.needs != SuggestNeeds.E1RM && !s.isDerived;

  /// 보조 무게 종목(어시스트 풀업 등, 적을수록 힘들다)인가. 1RM × 비율은 뜻이 반대라 쓰지 않고
  /// 지금 쓰는 보조 무게를 바로 받는다(2026-12-28 실사용: 1RM 15 → 시작 12.5로 더 힘든 값이 나옴).
  bool get _assisted => ref.read(exerciseWeightMeaningProvider(s.exerciseId)) == WeightMeaning.ASSISTED;
  double get _pct => s.percentOrDefault;

  @override
  void initState() {
    super.initState();
    final rm = s.oneRmKg;
    if (rm != null) {
      _setRmText(rm);
    } else {
      final v = _kg();
      if (v != null) _setRmText(v / _pct);
    }
    _rm.addListener(_onRm);
    widget.controller.addListener(_onOuter);
  }

  @override
  void didUpdateWidget(WeightRow old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onOuter);
      widget.controller.addListener(_onOuter);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onOuter);
    _rm.dispose();
    _calcW.dispose();
    _calcR.dispose();
    super.dispose();
  }

  double? _kgOf(TextEditingController ctrl) {
    final v = parseNumber(ctrl.text);
    return v == null || v <= 0 ? null : Units.fromDisplay(v, widget.unit);
  }

  double? _kg() => _kgOf(widget.controller);

  double _fromRm(double rmKg) => Units.roundPlate(rmKg * _pct, widget.unit, minStepKg: ref.read(settingsProvider).minStepKg);

  void _setOn(TextEditingController ctrl, double kg) => ctrl.text = Units.format(kg, widget.unit, withUnit: false);

  void _set(double kg) => _setOn(widget.controller, kg);

  /// 1RM 칸을 바꾸되 작업 무게로 다시 계산하지 않는다(바깥에서 값이 들어온 경우). 표시 단위 0.5로 맞춘다.
  void _setRmText(double kg) {
    _sync = true;
    final shown = (Units.toDisplay(kg, widget.unit) * 2).roundToDouble() / 2;
    _rm.text = Units.format(Units.fromDisplay(shown, widget.unit), widget.unit, withUnit: false);
    _sync = false;
  }

  void _onRm() {
    if (_sync || !_rmMode) return;
    final rm = _kgOf(_rm);
    _sync = true;
    widget.controller.text = rm == null ? '' : Units.format(_fromRm(rm), widget.unit, withUnit: false);
    _sync = false;
  }

  /// '제안대로'·'10% 가볍게'·'빈 봉' 등 바깥에서 작업 무게가 바뀌면 1RM 칸을 역산해 맞춘다.
  void _onOuter() {
    if (_sync || !_rmMode) return;
    final v = _kg();
    if (v == null) {
      if (_rm.text.isNotEmpty) {
        _sync = true;
        _rm.text = '';
        _sync = false;
      }
      return;
    }
    final cur = _kgOf(_rm);
    if (cur != null && (_fromRm(cur) - v).abs() < 0.011) return;
    _setRmText(v / _pct);
    // 바깥 값(제안대로 등)으로 덮였으면 직접 유추한 근거는 더 이상 맞지 않는다.
    if (_inferred != null) setState(() => _inferred = null);
  }

  /// [delta]는 표시 단위 변화량. 0 이하가 되면 그대로 둔다(무게는 0보다 커야 한다).
  void _step(double delta) {
    final ctrl = _rmMode ? _rm : widget.controller;
    final cur = _kgOf(ctrl);
    if (cur == null && delta < 0) return;
    final shown = Units.toDisplay(cur ?? 0, widget.unit) + delta;
    final next = Units.fromDisplay((shown * 100).roundToDouble() / 100, widget.unit);
    if (next <= 0) return;
    _setOn(ctrl, next > 500 ? 500 : next);
  }

  void _toggleDirect() {
    setState(() => _direct = !_direct);
    if (!_direct) _onOuter();
  }

  void _calc() {
    final w = parseNumber(_calcW.text);
    final r = int.tryParse(_calcR.text.trim());
    final rm = (w == null || r == null) ? null : epleyOneRm(Units.fromDisplay(w, widget.unit), r);
    if (rm == null) {
      setState(() => _calcBad = true);
      return;
    }
    if (_rmMode) {
      // 1RM 칸에 추정 1RM을 넣으면 작업 무게는 _onRm이 계산한다.
      _rm.text = Units.format(Units.fromDisplay((Units.toDisplay(rm, widget.unit) * 2).roundToDouble() / 2, widget.unit), widget.unit, withUnit: false);
      setState(() {
        _calcOpen = false;
        _calcBad = false;
        _calcNote = null;
        _inferred = null;
      });
      return;
    }
    // 1RM(횟수 1) 또는 든 무게·횟수 → 추정 1RM → 프로그램 비율(서버 percent, 없으면 TM 0.9·작업 0.8).
    final pct = s.percentOrDefault;
    _set(Units.roundPlate(rm * pct, widget.unit, minStepKg: ref.read(settingsProvider).minStepKg));
    setState(() {
      _calcOpen = false;
      _calcBad = false;
      _inferred = null;
      _calcNote = s.needs == SuggestNeeds.E1RM
          ? null
          : AppLocalizations.of(context).programStartCalcDone(Units.format(rm, widget.unit), (pct * 100).round());
    });
  }

  Future<void> _openInfer() async {
    final picked = await showInferSheet(
      context,
      repository: ref.read(programRepositoryProvider),
      exercises: ref.read(exerciseMapProvider).value ?? const {},
      exerciseId: s.exerciseId,
      unit: widget.unit,
    );
    if (picked == null || !mounted) return;
    // 1RM 줄은 1RM 칸에 넣어 기존 1RM → 시작 무게 계산을 그대로 탄다. E1RM 줄은 그 칸이 곧 1RM이다.
    if (s.needs != SuggestNeeds.E1RM) _direct = false;
    if (_rmMode) {
      _setRmText(picked.oneRmKg);
      _onRm();
    } else {
      _set(picked.oneRmKg);
    }
    setState(() {
      _inferred = picked;
      _calcOpen = false;
      _calcBad = false;
      _calcNote = null;
    });
  }

  static String? _joinOrNull(List<String> lines) => lines.isEmpty ? null : lines.join('\n');

  String? _basis(AppLocalizations l, Exercise? inferredBase) {
    final rm = s.oneRmKg;
    final kind = _sourceKind(s);
    final sug = s.suggestedKg;
    if (rm == null || kind == null) return sug == null ? l.programStartNoBasis : null;
    // 서버 유추: 기준 종목과 비율을 그대로 보여 준다. 기준 종목을 모르면 아래 일반 문구.
    final ratio = s.inferenceRatio;
    if (kind == _SrcKind.inferred && inferredBase != null && ratio != null && ratio > 0) {
      return l.progInferNote(
        exerciseDisplayName(context, inferredBase),
        Units.format(_half(rm / ratio), widget.unit),
        (ratio * 100).round(),
      );
    }
    final measured = kind == _SrcKind.measured;
    String f(double v) => Units.format(v, widget.unit);
    if (s.needs == SuggestNeeds.E1RM) return sug == null ? null : l.programStartE1rmBasis(f(rm));
    if (kind == _SrcKind.calculated || kind == _SrcKind.inferred) {
      final k = kind == _SrcKind.calculated ? l.oneRmKindCalculated : l.oneRmKindInferred;
      if (sug == null) return l.programStartOther(k, f(rm));
      final pct = (sug / rm * 100).round();
      return s.needs == SuggestNeeds.TM
          ? l.progStartBasisOther(k, f(rm), f(sug), pct)
          : l.progStartBasisWorkingOther(k, f(rm), f(sug));
    }
    if (sug == null) return measured ? l.programStartMeasured(f(rm)) : l.programStartEstimated(f(rm));
    if (s.needs == SuggestNeeds.TM) {
      final pct = (sug / rm * 100).round();
      return measured ? l.progStartBasisMeasured(f(rm), f(sug), pct) : l.progStartBasisEstimated(f(rm), f(sug), pct);
    }
    return measured ? l.progStartBasisWorkingMeasured(f(rm), f(sug)) : l.progStartBasisWorkingEstimated(f(rm), f(sug));
  }

  /// 표시 단위 0.5 눈금의 kg.
  double _half(double kg) => Units.fromDisplay((Units.toDisplay(kg, widget.unit) * 2).roundToDouble() / 2, widget.unit);

  Widget _compactField(bool rmMode, bool hasError) {
    final ctrl = rmMode ? _rm : widget.controller;
    final decoration = InputDecoration(
      border: const OutlineInputBorder(),
      errorText: hasError ? '' : null,
      errorStyle: const TextStyle(height: 0, fontSize: 0),
    );
    Key? stepKey(String code) => Key('start-$code-${_itemId(s)}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: WeightStepField(
            centered: true,
            showButtons: false,
            fieldKey: ValueKey('start-${_itemId(s)}'),
            controller: ctrl,
            unit: widget.unit,
            focusNode: widget.focus,
            style: AppNum.medium(context),
            decoration: decoration,
          ),
        ),
        const SizedBox(height: 6),
        WeightStepButtons(controller: ctrl, unit: widget.unit, stepKey: stepKey, onStep: _step),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final unitText = widget.unit == WeightUnit.KG ? 'kg' : 'lb';
    final inferred = _inferred;
    final kind = inferred != null ? _SrcKind.inferred : _sourceKind(s);
    final inferredBase = ref.watch(exerciseMapProvider.select((a) => a.value?[s.inferredFrom]));
    final id = _itemId(s);
    final assisted = ref.watch(exerciseWeightMeaningProvider(s.exerciseId)) == WeightMeaning.ASSISTED;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(widget.name, style: theme.textTheme.titleSmall)),
              if (kind != null) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  // 긴 문구(영어·큰 글자)는 칩 안에서 줄바꿈해 이름 칸을 남긴다.
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: StartChip(
                    switch (kind) {
                      _SrcKind.measured => l.progStartSourceMeasured,
                      _SrcKind.calculated => l.progStartSourceCalculated,
                      _SrcKind.inferred => l.progStartSourceInferred,
                      _SrcKind.estimated => l.progStartSourceEstimated,
                    },
                    kind == _SrcKind.measured || kind == _SrcKind.calculated ? StartChipTone.ok : StartChipTone.neutral,
                    key: Key('start-source-$id'),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              final sug = s.suggestedKg;
              final v = _kg();
              final rm = s.oneRmKg;
              if (!_rmMode && s.needs != SuggestNeeds.E1RM && rm != null && v != null && v >= rm * 0.97) {
                return Text(
                  l.programStartNearOneRm(Units.format(rm, widget.unit), (s.percentOrDefault * 100).round()),
                  key: Key('start-near1rm-$id'),
                  style: theme.textTheme.bodySmall?.copyWith(color: c.warn),
                );
              }
              if (inferred != null) {
                return Text(
                  l.progInferNote(inferred.baseName, Units.format(inferred.baseKg, widget.unit), inferred.percent),
                  key: Key('start-infer-note-$id'),
                  style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
                );
              }
              if (_calcNote != null) {
                return Text(_calcNote!, key: Key('start-calc-note-$id'), style: theme.textTheme.bodySmall?.copyWith(color: c.fg2));
              }
              if (sug != null && v != null && (v - sug).abs() / sug > 0.4) {
                return Text(
                  l.programStartFar(Units.format(sug, widget.unit)),
                  key: Key('start-far-$id'),
                  style: theme.textTheme.bodySmall?.copyWith(color: c.warn),
                );
              }
              final b = widget.basis ?? _basis(l, inferredBase);
              if (b == null) return const SizedBox.shrink();
              final serverInferred = widget.basis == null && kind == _SrcKind.inferred;
              return Text(b, key: serverInferred ? Key('start-infer-note-$id') : null, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2));
            },
          ),
          // 직접 유추한 값에는 서버 1RM의 오래됨 안내가 맞지 않는다.
          if (inferred == null) OneRmNotice(freshness: s.freshness, unit: widget.unit),
          const SizedBox(height: 6),
          ListenableBuilder(
            listenable: Listenable.merge([widget.controller, widget.submitted, widget.details]),
            builder: (context, _) {
              final errors = [
                for (final d in widget.details.value)
                  if (d.path.endsWith('/${s.key}')) d.message,
              ];
              final required = widget.submitted.value && !s.canSkip && _kg() == null;
              final rmMode = _rmMode;
              final targetLabel = s.needs == SuggestNeeds.TM ? l.progStartTmField : l.progStartWorkingField;
              return LabeledStepField(
                label: assisted ? l.progStartAssistField : rmMode ? l.progStartRmField : switch (s.needs) {
                  SuggestNeeds.TM => l.progStartTmField,
                  SuggestNeeds.WORKING => l.progStartWorkingField,
                  SuggestNeeds.E1RM => l.progStartE1rmField,
                },
                error: errors.isNotEmpty ? errors.join('\n') : (required ? l.programStartRequired : null),
                helper: s.isDerived
                    ? l.programStartDerivedPending
                    : rmMode
                    ? _joinOrNull([
                        if (_kg() case final v?) l.progStartRmResult(targetLabel, Units.format(v, widget.unit), (_pct * 100).round()),
                        if (s.optional) l.progStartOptionalHint,
                      ])
                    : assisted
                    ? _joinOrNull([l.progStartAssistHint, if (s.optional) l.progStartOptionalHint])
                    : _joinOrNull([
                        if (s.needs == SuggestNeeds.WORKING) l.progStartWorkingHint,
                        if (s.needs == SuggestNeeds.TM) l.progStartTmHint((s.percentOrDefault * 100).round()),
                        if (s.optional) l.progStartOptionalHint,
                      ]),
                child: widget.compact ? _compactField(rmMode, errors.isNotEmpty || required) : WeightStepField(
                  centered: true,
                  fieldKey: ValueKey('start-$id'),
                  stepKey: (c) => Key('start-$c-$id'),
                  controller: rmMode ? _rm : widget.controller,
                  unit: widget.unit,
                  focusNode: widget.focus,
                  onStep: _step,
                  style: AppNum.medium(context),
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    errorText: errors.isNotEmpty || required ? '' : null,
                    errorStyle: const TextStyle(height: 0, fontSize: 0),
                  ),
                ),
              );
            },
          ),
          // 1RM 모르면 든 무게·횟수로 추정. 1RM 입력/직접 입력 전환(TM·작업 무게만).
          if (!s.isDerived && !assisted) ...[
            Wrap(
              children: [
                TextButton(
                  key: Key('start-calc-$id'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => setState(() => _calcOpen = !_calcOpen),
                  child: Text(_rmMode || s.needs == SuggestNeeds.E1RM ? l.programStartCalcRmLink : l.programStartCalcLink),
                ),
                if (s.needs != SuggestNeeds.E1RM)
                  TextButton(
                    key: Key('start-direct-$id'),
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: _toggleDirect,
                    child: Text(
                      _direct
                          ? l.progStartRmLink
                          : l.progStartDirectLink(s.needs == SuggestNeeds.TM ? l.progStartTmField : l.progStartWorkingField),
                    ),
                  ),
                if (widget.canInfer)
                  TextButton(
                    key: Key('start-infer-$id'),
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: _openInfer,
                    child: Text(l.progInferLink),
                  ),
              ],
            ),
            if (_calcOpen)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 110,
                    child: TextField(
                      key: Key('start-calc-w-$id'),
                      controller: _calcW,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                      decoration: InputDecoration(labelText: l.programStartCalcWeight, suffixText: unitText, isDense: true, border: const OutlineInputBorder()),
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      key: Key('start-calc-r-$id'),
                      controller: _calcR,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(labelText: l.programStartCalcReps, isDense: true, border: const OutlineInputBorder()),
                    ),
                  ),
                  FilledButton.tonal(
                    key: Key('start-calc-ok-$id'),
                    style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: _calc,
                    child: Text(l.programStartCalcOk),
                  ),
                  if (!_rmMode && s.needs != SuggestNeeds.E1RM)
                    Text(l.programStartCalcOneRmTip, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
                  if (_calcBad)
                    Text(l.programStartCalcInvalid, style: theme.textTheme.bodySmall?.copyWith(color: c.warn)),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

// ───────────────────────── 일정 ─────────────────────────

class ScheduleSection extends StatelessWidget {
  const ScheduleSection({
    super.key,
    required this.view,
    required this.overlaps,
    required this.weekdays,
    required this.today,
    required this.startDate,
    required this.policy,
    required this.pauseOthers,
    required this.expanded,
    required this.onPickDate,
  });
  final StartView view;
  final ValueListenable<List<StartOverlap>> overlaps;

  /// 날 키 → 현재 요일(바꾼 값 포함).
  final ValueNotifier<Map<String, String>> weekdays;
  final DateTime today;
  final ValueNotifier<DateTime> startDate;
  final ValueNotifier<SkipPolicy> policy;
  final ValueNotifier<bool> pauseOthers;
  final ValueNotifier<bool> expanded;
  final VoidCallback onPickDate;

  /// 다른 진행 중(ACTIVE) 프로그램의 운동 요일. "기존 것 일시정지"를 고르면 겹치는 것은 뺀다.
  Set<String> _otherDays(bool pause) {
    final skip = pause ? {for (final o in overlaps.value) o.running.instance.id} : const <String>{};
    return {
      for (final r in view.running)
        if (r.instance.status == InstanceStatus.ACTIVE && !skip.contains(r.instance.id)) ...r.weekdays,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    final days = programDays(view.program.definition);
    List<String> mineNow() => programWeekdays(definitionWithWeekdays(view.program.definition, weekdays.value));
    bool fixedOkNow() => programHasWeekdays(definitionWithWeekdays(view.program.definition, weekdays.value));
    final muted = theme.textTheme.bodySmall?.copyWith(color: c.fg2);
    String policyText(SkipPolicy p) => p == SkipPolicy.SHIFT ? l.progSkipShiftSeg : l.progSkipFixedSeg;

    return StartCard(
      key: const Key('start-schedule-card'),
      title: l.programStartScheduleTitle,
      expanded: expanded,
      summary: ListenableBuilder(
        listenable: Listenable.merge([startDate, policy, weekdays]),
        builder: (context, _) {
          final mine = mineNow();
          final d = startDate.value;
          final isToday = d.year == today.year && d.month == today.month && d.day == today.day;
          return Text(
            l.programStartScheduleSummary(
              isToday ? l.programStartDateToday : startDateText(l, d),
              mine.isEmpty ? l.programStartAnyDay : weekdaysText(l, mine),
              policyText(policy.value),
            ),
          );
        },
      ),
      chip: ListenableBuilder(
        listenable: Listenable.merge([pauseOthers, weekdays, overlaps]),
        builder: (context, _) {
          if (overlaps.value.isEmpty) return const SizedBox.shrink();
          final other = _otherDays(pauseOthers.value);
          final both = mineNow().where(other.contains).length;
          return both == 0
              ? const SizedBox.shrink()
              : StartChip(l.programStartOverlapChip(both), StartChipTone.warn, key: const Key('start-overlap-chip'));
        },
      ),
      child: ListenableBuilder(
        listenable: Listenable.merge([weekdays, overlaps]),
        builder: (context, _) {
          final mine = mineNow();
          final fixedOk = fixedOkNow();
          return _body(context, l, c, theme, muted, mine, fixedOk, days, policyText);
        },
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AppLocalizations l,
    AppColors c,
    ThemeData theme,
    TextStyle? muted,
    List<String> mine,
    bool fixedOk,
    List<Map<String, Object?>> days,
    String Function(SkipPolicy) policyText,
  ) {
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.programStartDate, style: theme.textTheme.labelLarge),
          ValueListenableBuilder<DateTime>(
            valueListenable: startDate,
            builder: (context, d, _) => ListTile(
              key: const Key('start-date'),
              contentPadding: EdgeInsets.zero,
              minVerticalPadding: 8,
              leading: const Icon(Icons.calendar_today),
              title: Text(startDateText(l, d)),
              onTap: onPickDate,
            ),
          ),
          if (mine.isNotEmpty)
            ValueListenableBuilder<bool>(
              valueListenable: pauseOthers,
              builder: (context, pause, _) {
                final other = _otherDays(pause);
                final anyBoth = mine.any(other.contains);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      key: const Key('start-weekdays'),
                      children: [
                        for (final code in programWeekdayCodes)
                          Expanded(child: _DayCell(code: code, on: mine.contains(code), other: other.contains(code))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(l.programStartLegendThis, style: muted),
                        if (other.isNotEmpty) Text(l.programStartLegendOther, style: muted),
                        if (anyBoth) Text(l.programStartLegendBoth, style: muted?.copyWith(color: c.warn)),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                );
              },
            ),
          if (days.isNotEmpty) ...[
            Text(l.programStartWeekdaysTitle, style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            ValueListenableBuilder<Map<String, String>>(
              valueListenable: weekdays,
              builder: (context, wd, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final d in days)
                    _WeekdayChips(
                      key: Key('start-weekday-${d['key']}'),
                      dayKey: '${d['key']}',
                      name: '${d['name'] ?? d['key']}',
                      current: wd['${d['key']}'],
                      taken: {for (final k in weekdaySiblings(view.program.definition, '${d['key']}')) ?wd[k]},
                      onPick: (code) => weekdays.value = {...wd, '${d['key']}': code},
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ],
          Text(l.programStartPolicy, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          ValueListenableBuilder<SkipPolicy>(
            valueListenable: policy,
            builder: (context, p, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<SkipPolicy>(
                  key: const Key('start-skip-policy'),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: SkipPolicy.SHIFT,
                      label: Text(l.progSkipShiftSeg, maxLines: 2, textAlign: TextAlign.center),
                    ),
                    ButtonSegment(
                      value: SkipPolicy.FIXED_DATE,
                      enabled: fixedOk,
                      label: Text(l.progSkipFixedSeg, maxLines: 2, textAlign: TextAlign.center),
                    ),
                  ],
                  selected: {p},
                  onSelectionChanged: (s) => policy.value = s.first,
                ),
                const SizedBox(height: 6),
                Text(
                  p == SkipPolicy.SHIFT
                      ? l.programSkipShiftDesc
                      : (fixedOk ? l.programSkipFixedDesc : l.programSkipFixedUnavailable),
                  style: muted,
                ),
                if (!fixedOk && p == SkipPolicy.SHIFT) Text(l.programSkipFixedUnavailable, style: muted),
              ],
            ),
          ),
        ],
    );
  }
}

class _WeekdayChips extends StatelessWidget {
  const _WeekdayChips({
    super.key,
    required this.dayKey,
    required this.name,
    required this.current,
    required this.taken,
    required this.onPick,
  });
  final String dayKey;
  final String name;
  final String? current;
  final Set<String> taken;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: theme.textTheme.bodyMedium),
          Wrap(
            spacing: 6,
            children: [
              for (final code in programWeekdayCodes)
                Tooltip(
                  message: taken.contains(code) ? l.programStartWeekdayTaken : '',
                  child: ChoiceChip(
                    key: Key('start-weekday-$dayKey-$code'),
                    label: Text(weekdayLabel(l, code)),
                    selected: current == code,
                    // 같은 요일 두 날은 막는다.
                    onSelected: taken.contains(code) ? null : (_) => onPick(code),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({required this.code, required this.on, required this.other});
  final String code;
  final bool on;
  final bool other;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final day = weekdayLabel(l, code);
    final both = on && other;
    final label = both
        ? l.programStartDayBoth(day)
        : on
        ? l.programStartDayThis(day)
        : other
        ? l.programStartDayOther(day)
        : l.programStartDayNone(day);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        key: Key('start-day-$code'),
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: both ? c.warnSoft : (on ? c.accentSoft : null),
          border: Border.all(color: both ? c.warn : (on ? c.accent : c.line)),
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(day, style: TextStyle(color: both ? c.warn : (on ? c.accentStrong : c.fg2), fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: other ? c.fg2 : Colors.transparent, shape: BoxShape.circle),
            ),
          ],
        ),
      ),
    );
  }
}

/// 오프라인 안내(프로그램 화면은 온라인 전용).
class StartOffline extends StatelessWidget {
  const StartOffline({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    return Center(
      key: const Key('start-offline'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, size: 40, color: c.fg2),
            const SizedBox(height: 12),
            Text(l.programStartOffline, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: Text(l.commonRetry)),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── 보조 종목(선택) ─────────────────────────

/// 시작 전에 고른 보조 종목. 시작이 성공하면 PUT /accessories로 저장한다.
class StartAccessory {
  const StartAccessory({
    required this.id,
    required this.dayKey,
    required this.exercise,
    required this.sets,
    required this.reps,
    this.weightKg,
  });
  final String id;
  final String dayKey;
  final LiftRef exercise;
  final int sets;
  final int reps;
  final double? weightKg;
}

class AccessoriesSection extends StatelessWidget {
  const AccessoriesSection({
    super.key,
    required this.view,
    required this.items,
    required this.expanded,
    required this.unitOf,
    required this.onAdd,
    required this.onRemove,
    this.slotChoices,
    this.onPickSlot,
    this.onClearSlot,
  });
  final StartView view;

  /// v1.2 3차: 정의의 선택형 슬롯과 지금 고른 종목. 슬롯이 없으면 줄이 안 나온다.
  final ValueListenable<Map<String, LiftRef>>? slotChoices;
  final void Function(SlotDef slot)? onPickSlot;
  final void Function(SlotDef slot)? onClearSlot;
  final ValueListenable<List<StartAccessory>> items;
  final ValueNotifier<bool> expanded;
  final UnitOfExercise unitOf;
  final void Function(String dayKey) onAdd;
  final void Function(StartAccessory a) onRemove;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final theme = Theme.of(context);
    final days = programDays(view.program.definition);
    final slots = programSlots(view.program.definition);
    final choices = slotChoices;
    return ListenableBuilder(
      listenable: Listenable.merge([items, ?choices]),
      builder: (context, _) {
        final list = items.value;
        final chosen = choices?.value ?? const <String, LiftRef>{};
        return StartCard(
        key: const Key('start-accessories'),
        title: l.programStartAccTitle,
        chip: StartChip(l.programStartAccChip, StartChipTone.neutral),
        expanded: expanded,
        summary: Text(
          slots.isNotEmpty
              ? l.startSlotsSummary(slots.length, slots.where((s) => chosen.containsKey(s.key)).length)
              : (list.isEmpty ? l.programStartAccSummaryNone : l.programStartAccSummary(list.length)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (slots.isNotEmpty) ...[
              Text(l.startSlotsTitle, style: theme.textTheme.titleSmall),
              Text(l.startSlotsHelp, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
              for (final s in slots)
                Padding(
                  key: Key('start-slot-${s.key}'),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.dayName.isEmpty ? s.label : '${s.dayName} · ${s.label}',
                              style: theme.textTheme.bodyMedium,
                            ),
                            Text(
                              chosen[s.key]?.name(context) ?? l.slotLater,
                              key: Key('start-slot-value-${s.key}'),
                              style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
                            ),
                          ],
                        ),
                      ),
                      if (chosen.containsKey(s.key))
                        TextButton(
                          key: Key('start-slot-clear-${s.key}'),
                          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                          onPressed: () => onClearSlot?.call(s),
                          child: Text(l.slotLater),
                        ),
                      TextButton(
                        key: Key('start-slot-pick-${s.key}'),
                        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                        onPressed: () => onPickSlot?.call(s),
                        child: Text(chosen.containsKey(s.key) ? l.slotChange : l.slotPickShort),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 24),
            ],
            Text(l.programStartAccHelp, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
            for (final d in days) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text('${d['name'] ?? d['key']}', style: theme.textTheme.titleSmall)),
                  TextButton.icon(
                    key: Key('start-acc-add-${d['key']}'),
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: () => onAdd('${d['key']}'),
                    icon: const Icon(Icons.add),
                    label: Text(l.commonAdd),
                  ),
                ],
              ),
              for (final a in list.where((a) => a.dayKey == '${d['key']}'))
                Container(
                  key: Key('start-acc-${a.id}'),
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(AppRadius.md)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${a.exercise.name(context)}  ${l.instanceAccessorySummary(a.sets, a.reps)}'
                          '${a.weightKg == null ? '' : ' @ ${Units.format(a.weightKg!, unitOf(a.exercise.exerciseId))}'}',
                        ),
                      ),
                      RowMenu<String>(
                        items: [
                          RowMenuItem(
                            key: Key('start-acc-remove-${a.id}'),
                            value: 'remove',
                            label: l.commonDelete,
                            destructive: true,
                          ),
                        ],
                        onSelected: (_) => onRemove(a),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
        );
      },
    );
  }
}
