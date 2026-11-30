// v1.2 2차 PRG-17: 맞추기 화면의 '기간·단계' 카드. 단계 목록(읽기)·기간(계속 | N주 후)·끝 동작을 고른다.
// 기본값 통과: 안 건드리면 요청에 아무것도 싣지 않는다(program_start_page가 원래 값과 비교해 정한다).
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/program_dto.dart';
import '../../core/theme.dart';
import '../../core/ui/form_sheet.dart';
import '../../l10n/gen/app_localizations.dart';
import 'program_phase.dart';
import 'programs_providers.dart';
import 'start_cards.dart' show StartCard;

/// N주 스텝퍼 범위(계약 4절).
const periodMinWeeks = 4;
const periodMaxWeeks = 52;
const periodDefaultWeeks = 12;

/// 끝 동작 선택. [onEnd]는 지금 고른 값(처음엔 정의 기본), [weeks]는 N주(없으면 계속 진행).
class PeriodSection extends ConsumerWidget {
  const PeriodSection({
    super.key,
    required this.phases,
    required this.lockedWeeks,
    required this.weeks,
    required this.onEnd,
    required this.expanded,
    required this.programId,
    required this.submitted,
  });

  final List<({String key, String name, int weeks})> phases;

  /// 정의가 이미 기간을 정해 둔 경우: '계속 진행'을 고를 수 없다(서버는 기간을 지우지 못한다).
  final bool lockedWeeks;
  final ValueNotifier<int?> weeks;
  final ValueNotifier<OnEnd> onEnd;
  final ValueNotifier<bool> expanded;

  /// 지금 시작하는 프로그램(이어갈 대상에서 뺀다).
  final String programId;
  final ValueListenable<bool> submitted;

  bool get _hasPhases => phases.isNotEmpty;

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final id = await showNextProgramPicker(context, excludeId: programId, selectedId: onEnd.value.programId);
    if (id == null) return;
    onEnd.value = OnEnd(OnEndType.NEXT_PROGRAM, programId: id, carryTm: onEnd.value.carryTm);
  }

  void _setWeeks(int v) => weeks.value = v.clamp(periodMinWeeks, periodMaxWeeks);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final programs = ref.watch(programListProvider).value ?? const <ProgramSummary>[];
    String? nameOf(String? id) {
      if (id == null) return null;
      for (final p in programs) {
        if (p.id == id) return p.name;
      }
      return null;
    }

    return StartCard(
      key: const Key('start-period-card'),
      title: l.periodTitle,
      expanded: expanded,
      summary: ListenableBuilder(
        listenable: Listenable.merge([weeks, onEnd]),
        builder: (context, _) {
          final w = weeks.value;
          final end = onEndText(l, onEnd.value, programName: nameOf(onEnd.value.programId));
          if (_hasPhases) {
            final total = phases.fold<int>(0, (a, p) => a + p.weeks);
            return Text(l.periodSummaryPhases(phases.length, total, end), key: const Key('start-period-summary'));
          }
          if (w == null) return Text(l.periodContinue, key: const Key('start-period-summary'));
          return Text(l.periodSummaryWeeks(w, end), key: const Key('start-period-summary'));
        },
      ),
      child: ListenableBuilder(
        listenable: Listenable.merge([weeks, onEnd, submitted]),
        builder: (context, _) {
          final w = weeks.value;
          final end = onEnd.value;
          final hasEnd = _hasPhases || w != null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_hasPhases) ...[
                for (var i = 0; i < phases.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      l.periodPhaseLine(i + 1, phases[i].name, phases[i].weeks),
                      key: Key('start-phase-${phases[i].key}'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                Text(
                  l.periodPhaseTotal(phases.fold<int>(0, (a, p) => a + p.weeks)),
                  key: const Key('start-phase-total'),
                  style: theme.textTheme.bodySmall?.copyWith(color: c.fg2),
                ),
              ] else ...[
                SegmentedButton<bool>(
                  key: const Key('start-period-mode'),
                  showSelectedIcon: false,
                  segments: [
                    if (!lockedWeeks) ButtonSegment(value: false, label: Text(l.periodContinue, maxLines: 1)),
                    ButtonSegment(value: true, label: Text(l.periodAfterWeeks, maxLines: 1)),
                  ],
                  selected: {w != null},
                  onSelectionChanged: (s) => weeks.value = s.first ? (w ?? periodDefaultWeeks) : null,
                ),
                if (w != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.filledTonal(
                        key: const Key('start-weeks-down'),
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        tooltip: l.periodWeeksDown,
                        onPressed: w <= periodMinWeeks ? null : () => _setWeeks(w - 1),
                        icon: const Icon(Icons.remove),
                      ),
                      SizedBox(
                        width: 96,
                        child: Text(
                          l.periodWeeksValue(w),
                          key: const Key('start-weeks-value'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      IconButton.filledTonal(
                        key: const Key('start-weeks-up'),
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        tooltip: l.periodWeeksUp,
                        onPressed: w >= periodMaxWeeks ? null : () => _setWeeks(w + 1),
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ],
              ],
              if (hasEnd) ...[
                const SizedBox(height: 14),
                Text(l.periodEndTitle, style: theme.textTheme.labelLarge),
                const SizedBox(height: 6),
                SegmentedButton<OnEndType>(
                  key: const Key('start-onend'),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: OnEndType.REPEAT,
                      label: Text(l.periodEndRepeatShort, maxLines: 2, textAlign: TextAlign.center),
                    ),
                    ButtonSegment(
                      value: OnEndType.FINISH,
                      label: Text(l.periodEndFinishShort, maxLines: 2, textAlign: TextAlign.center),
                    ),
                    ButtonSegment(
                      value: OnEndType.NEXT_PROGRAM,
                      label: Text(l.periodEndNextShort, maxLines: 2, textAlign: TextAlign.center),
                    ),
                  ],
                  selected: {end.type},
                  onSelectionChanged: (s) {
                    final t = s.first;
                    if (t == OnEndType.NEXT_PROGRAM) {
                      onEnd.value = OnEnd(t, programId: end.programId, carryTm: end.carryTm);
                      if (end.programId == null) _pick(context, ref);
                    } else {
                      onEnd.value = OnEnd(t);
                    }
                  },
                ),
                if (end.type == OnEndType.NEXT_PROGRAM) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          nameOf(end.programId) ?? l.periodEndNextUnset,
                          key: const Key('start-onend-target'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: end.programId == null && submitted.value ? c.warn : null,
                          ),
                        ),
                      ),
                      TextButton(
                        key: const Key('start-onend-pick'),
                        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                        onPressed: () => _pick(context, ref),
                        child: Text(end.programId == null ? l.periodPick : l.periodChange),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    key: const Key('start-onend-carry'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(l.periodCarryTm),
                    subtitle: Text(l.periodCarryTmHelp),
                    value: end.carryTm,
                    onChanged: (v) => onEnd.value = OnEnd(OnEndType.NEXT_PROGRAM, programId: end.programId, carryTm: v),
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

/// 이어서 시작할 프로그램 고르기: 내 프로그램과 템플릿. 고른 프로그램 id, 닫으면 null.
Future<String?> showNextProgramPicker(BuildContext context, {required String excludeId, String? selectedId}) {
  return showFormSheet<String>(
    context,
    builder: (_) => _NextProgramSheet(excludeId: excludeId, selectedId: selectedId),
  );
}

class _NextProgramSheet extends ConsumerStatefulWidget {
  const _NextProgramSheet({required this.excludeId, this.selectedId});
  final String excludeId;
  final String? selectedId;

  @override
  ConsumerState<_NextProgramSheet> createState() => _NextProgramSheetState();
}

class _NextProgramSheetState extends ConsumerState<_NextProgramSheet> {
  String? _picked;

  @override
  void initState() {
    super.initState();
    _picked = widget.selectedId;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final async = ref.watch(programListProvider);
    final all = [for (final p in async.value ?? const <ProgramSummary>[]) if (p.id != widget.excludeId) p];
    final mine = [for (final p in all) if (!p.builtIn) p];
    final templates = [for (final p in all) if (p.builtIn) p];

    Widget tile(ProgramSummary p) => ListTile(
      key: Key('next-program-${p.id}'),
      contentPadding: EdgeInsets.zero,
      minVerticalPadding: 8,
      title: Text(p.name),
      trailing: _picked == p.id ? Icon(Icons.check, color: theme.colorScheme.primary) : null,
      selected: _picked == p.id,
      onTap: () => setState(() => _picked = p.id),
    );

    return FormSheet<String>(
      title: l.periodPickTitle,
      submitLabel: l.periodPickSubmit,
      submitKey: const Key('next-program-submit'),
      enabled: _picked != null,
      onSubmit: () async => _picked,
      children: [
        if (async.isLoading && all.isEmpty) const Center(child: CircularProgressIndicator()),
        if (async.hasError && all.isEmpty) Text(l.commonError),
        if (mine.isNotEmpty) ...[Text(l.periodPickMine, style: theme.textTheme.titleSmall), for (final p in mine) tile(p)],
        if (templates.isNotEmpty) ...[
          Text(l.periodPickTemplates, style: theme.textTheme.titleSmall),
          for (final p in templates) tile(p),
        ],
      ],
    );
  }
}
