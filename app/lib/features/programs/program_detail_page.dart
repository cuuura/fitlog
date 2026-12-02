// B1 소유. 프로그램 상세: 주 구조·규칙·시작 버튼.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart' show WeightUnit;

import '../../core/api/program_dto.dart';
import '../../core/routes.dart';
import '../../core/ui/bottom_action_bar.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../program_editor/program_editor.dart';
import '../../core/ui/row_menu.dart';
import '../source_badge/source_badge.dart';
import 'history/program_history_page.dart';
import 'program_common.dart';
import 'program_day_view.dart';
import 'programs_providers.dart';

class ProgramDetailPage extends ConsumerWidget {
  const ProgramDetailPage({super.key, required this.programId});
  final String programId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(programViewProvider(programId));
    final units = ref.watch(settingsProvider.select((s) => s.exerciseUnits));
    final c = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(async.value?.program.name ?? l.programsTitle),
        actions: [
          if (async.value != null)
            RowMenu<String>(
              key: const Key('program-detail-menu'),
              items: [
                const RowMenuItem(value: 'copy', label: '복사해서 고치기', key: Key('program-copy-edit')),
                // 변경 이력은 내 프로그램만(기본 템플릿은 이력을 남기지 않는다).
                if (!async.value!.program.builtIn)
                  const RowMenuItem(value: 'history', label: '변경 이력', key: Key('program-history')),
              ],
              onSelected: (a) => a == 'history'
                  ? openProgramHistory(context, programId)
                  : openProgramEditor(context, copyFromProgramId: programId),
            ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorRetry(error: e, onRetry: () => ref.invalidate(programViewProvider(programId))),
        data: (v) {
          final def = v.program.definition;
          final theme = Theme.of(context);
          final sugs = ref.watch(programSuggestProvider(programId)).value ?? const <SuggestItem>[];
          final minStep = ref.watch(settingsProvider.select((s) => s.minStepKg));
          final rules = programRuleEntries(
            l,
            def,
            WeightUnit.KG,
            unitOfLift: (k) => units[liftExerciseId(def, k)] ?? WeightUnit.KG,
          );
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (v.program.source == ProgramSource.AI_JSON || v.program.source == ProgramSource.AI_MCP)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SourceBadge(
                      key: const Key('program-source-badge'),
                      source: v.program.source,
                      importBatchId: v.program.importBatchId,
                    ),
                  ),
                ),
              if (programCategoryLabel(l, v.program.category) case final cat?)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Chip(
                      key: const Key('program-category'),
                      label: Text(cat),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              if (sessionMinutesText(l, v.program.sessionMinutes) case final m?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    m,
                    key: const Key('program-session-minutes'),
                    style: theme.textTheme.bodySmall?.copyWith(color: AppColors.of(context).fg2),
                  ),
                ),
              Text(v.program.description ?? l.programNoDescription, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 20),
              Text(l.progWeekStructure, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: c.line),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Column(
                  children: [
                    for (final (i, day) in programDays(def).indexed) ...[
                      if (i > 0) Divider(height: 1, color: c.line),
                      ProgramDayView(
                        day: day,
                        index: i,
                        liftName: (k) => v.lifts[k]?.name(context) ?? k,
                        unitOfLift: (k) => units[liftExerciseId(def, k)] ?? WeightUnit.KG,
                        estimateKg: (k, load) => _estimate(sugs, k, load, units[liftExerciseId(def, k)] ?? WeightUnit.KG, minStep),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(l.progRules, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: c.line),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Column(
                  children: [
                    for (final (i, r) in rules.indexed) ...[
                      if (i > 0) Divider(height: 1, color: c.line),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(r.icon, color: c.fg2),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.title, style: theme.textTheme.titleSmall),
                                  Text(r.body, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
                                  if (r.table.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        for (final (range, inc) in r.table)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: c.surface2,
                                              borderRadius: BorderRadius.circular(AppRadius.sm),
                                            ),
                                            child: Text.rich(
                                              TextSpan(
                                                text: '$range ',
                                                style: theme.textTheme.bodySmall,
                                                children: [
                                                  TextSpan(
                                                    text: inc,
                                                    style: AppNum.table(context),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: async.hasValue
          ? BottomActionBar(
              child: FilledButton(
                key: const Key('program-start'),
                onPressed: () => context.push(Routes.programStart(programId)),
                child: Text(l.progStartCta),
              ),
            )
          : null,
    );
  }
}

/// 작업 무게·TM 비율 세트의 예상 무게: 내 1RM 기반 제안(작업 무게·TM) × 세트 비율, 원판 단위 반올림.
/// 제안이 없으면(1RM 기록 없음) null.
double? _estimate(List<SuggestItem> sugs, String liftKey, Map<String, Object?> load, WeightUnit unit, double minStep) {
  final needs = switch (load['type']) {
    'WORKING' => SuggestNeeds.WORKING,
    'PERCENT_TM' => SuggestNeeds.TM,
    _ => null,
  };
  if (needs == null) return null;
  final base = sugs.where((x) => x.key == liftKey && x.needs == needs).firstOrNull?.suggestedKg;
  if (base == null) return null;
  final ratio = load['value'] is num ? (load['value'] as num).toDouble() : 1.0;
  return Units.roundPlate(base * ratio, unit, minStepKg: minStep);
}
