// 트레이너의 회원 상세: 개요 / 기록 / 프로그램 / 분석 탭.
// 분석 탭은 기존 분석 화면을 MemberAnalysisScope(ProviderScope 덮어쓰기)로 회원 경로에 붙여 재사용한다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart' show SessionSummary, WeightUnit;
import '../../core/api/program_dto.dart' show ProgramSummary;
import '../../core/api/trainer_dto.dart';
import '../../core/routes.dart';
import '../../core/theme.dart';
import '../../core/ui/row_menu.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../programs/program_common.dart' show ErrorRetry;
import '../session/session_format.dart';
import '../analysis/analysis_dashboard_page.dart';
import 'member_analysis_scope.dart';
import 'trainer_providers.dart';

class MemberDetailPage extends ConsumerWidget {
  const MemberDetailPage({super.key, required this.memberId});
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final members = ref.watch(membersProvider).value ?? const <MemberSummary>[];
    final summary = members.where((m) => m.member.id == memberId).firstOrNull;
    final title = summary?.title ?? ref.watch(memberOverviewProvider(memberId)).value?.member.label ?? l.trainerNavMembers;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          bottom: TabBar(
            tabs: [
              Tab(key: const Key('member-tab-overview'), text: l.memberTabOverview),
              Tab(key: const Key('member-tab-records'), text: l.memberTabRecords),
              Tab(key: const Key('member-tab-programs'), text: l.memberTabPrograms),
              Tab(key: const Key('member-tab-analysis'), text: l.memberTabAnalysis),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _OverviewTab(memberId: memberId),
            _RecordsTab(memberId: memberId),
            _ProgramsTab(memberId: memberId),
            MemberAnalysisScope(memberId: memberId, child: const AnalysisDashboardPage()),
          ],
        ),
      ),
    );
  }
}

String _sessionLine(AppLocalizations l, SessionSummary s) {
  final local = sessionLocalTime(s.startedAt, s.tz);
  return '${formatDate(local)} ${formatClock(local)} · ${l.memberSessionLine(s.exerciseCount, s.setCount, formatVolume(s.totalVolumeKg, WeightUnit.KG))}';
}

String _liftName(AppLocalizations l, String key) => switch (key) {
  'squat' => l.memberBig3Squat,
  'bench' => l.memberBig3Bench,
  'deadlift' => l.memberBig3Deadlift,
  _ => key,
};

String _kg(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

class _OverviewTab extends ConsumerWidget {
  const _OverviewTab({required this.memberId});
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final async = ref.watch(memberOverviewProvider(memberId));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorRetry(error: e, onRetry: () => ref.invalidate(memberOverviewProvider(memberId))),
      data: (o) {
        final big3 = o.big3;
        final body = o.latestBody;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(l.memberBig3Title, style: text.titleMedium),
            const SizedBox(height: 8),
            Card(
              key: const Key('member-big3'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: big3 == null || big3.lifts.every((x) => x.oneRmKg == null)
                    ? Text(l.memberBig3Empty, style: TextStyle(color: c.fg2))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final x in big3.lifts)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Expanded(child: Text(_liftName(l, x.key))),
                                  Text(x.oneRmKg == null ? '-' : '${_kg(x.oneRmKg!)} kg', style: AppNum.style(context, 20)),
                                ],
                              ),
                            ),
                          if (big3.totalKg != null) ...[
                            const Divider(),
                            Row(
                              children: [
                                Expanded(child: Text(l.memberBig3Total)),
                                Text('${_kg(big3.totalKg!)} kg', style: AppNum.style(context, 22, weight: FontWeight.w700)),
                              ],
                            ),
                            if (big3.bodyweightMultiple != null)
                              Text(l.memberBig3Multiple(big3.bodyweightMultiple!.toStringAsFixed(2)), style: TextStyle(fontSize: 12, color: c.fg2)),
                          ],
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 16),
            Text(l.memberBodyTitle, style: text.titleMedium),
            const SizedBox(height: 8),
            Card(
              key: const Key('member-body'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: !o.shareBody
                    ? Text(l.memberBodyNotShared, style: TextStyle(color: c.fg2))
                    : body == null
                    ? Text(l.memberBodyEmpty, style: TextStyle(color: c.fg2))
                    : Text(
                        [
                          if (body.weightKg != null) l.memberBodyWeight(_kg(body.weightKg!)),
                          if (body.bodyFatPct != null) l.memberBodyFat(_kg(body.bodyFatPct!)),
                          if (body.skeletalMuscleKg != null) l.memberBodyMuscle(_kg(body.skeletalMuscleKg!)),
                          DateFormat('M/d').format(body.measuredAt.toLocal()),
                        ].join(' · '),
                      ),
              ),
            ),
            const SizedBox(height: 16),
            Text(l.memberActivePrograms, style: text.titleMedium),
            const SizedBox(height: 8),
            if (o.activePrograms.isEmpty)
              Text(l.membersNoProgram, style: TextStyle(color: c.fg2))
            else
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final p in o.activePrograms)
                    Chip(label: Text(p.assignedByMe ? '${p.name} · ${l.memberAssignedByMe}' : p.name)),
                ],
              ),
            const SizedBox(height: 16),
            Text(l.memberRecentSessions, style: text.titleMedium),
            const SizedBox(height: 8),
            if (o.recentSessions.isEmpty) Text(l.memberNoSessions, style: TextStyle(color: c.fg2)),
            for (final s in o.recentSessions)
              ListTile(
                key: Key('overview-session-${s.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(_sessionLine(l, s)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(Routes.memberSession(memberId, s.id)),
              ),
          ],
        );
      },
    );
  }
}

class _RecordsTab extends ConsumerWidget {
  const _RecordsTab({required this.memberId});
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final async = ref.watch(memberSessionsProvider(memberId));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorRetry(error: e, onRetry: () => ref.invalidate(memberSessionsProvider(memberId))),
      data: (list) => list.isEmpty
          ? Center(child: Text(l.memberNoSessions, key: const Key('member-records-empty')))
          : RefreshIndicator(
              onRefresh: () => ref.refresh(memberSessionsProvider(memberId).future),
              child: ListView(
                padding: const EdgeInsets.all(8),
                children: [
                  for (final r in list)
                    ListTile(
                      key: Key('record-${r.summary.id}'),
                      title: Text(_sessionLine(l, r.summary)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (r.feedbackCount > 0)
                            Badge(
                              key: Key('record-feedback-${r.summary.id}'),
                              label: Text('${r.feedbackCount}'),
                              child: const Icon(Icons.chat_bubble_outline, size: 20),
                            ),
                          const SizedBox(width: 8),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                      onTap: () async {
                        await context.push(Routes.memberSession(memberId, r.summary.id));
                        ref.invalidate(memberSessionsProvider(memberId));
                      },
                    ),
                ],
              ),
            ),
    );
  }
}

class _ProgramsTab extends ConsumerWidget {
  const _ProgramsTab({required this.memberId});
  final String memberId;

  Future<void> _assign(BuildContext context, WidgetRef ref) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const AssignProgramSheet(),
    );
    if (picked == null || !context.mounted) return;
    final started = await context.push<bool>(Routes.memberProgramStart(memberId, picked));
    if (started == true) {
      ref.invalidate(memberInstancesProvider(memberId));
      ref.invalidate(membersProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final async = ref.watch(memberInstancesProvider(memberId));
    // 프로그램 목록은 보조 정보: 못 읽어도 진행 현황은 보이게 값만 쓴다.
    final programs = ref.watch(memberProgramsProvider(memberId)).value ?? const <MemberProgramRow>[];
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
      child: Text(t, style: Theme.of(context).textTheme.titleSmall),
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('member-assign'),
        onPressed: () => _assign(context, ref),
        icon: const Icon(Icons.assignment_add),
        label: Text(l.memberAssign),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorRetry(error: e, onRetry: () => ref.invalidate(memberInstancesProvider(memberId))),
        data: (list) => list.isEmpty && programs.isEmpty
            ? Center(child: Text(l.membersNoProgram, key: const Key('member-programs-empty')))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  if (programs.isNotEmpty) header(l.memberProgramsHeader),
                  for (final p in programs)
                    Card(
                      key: Key('member-program-${p.id}'),
                      child: ListTile(
                        title: Text(p.name),
                        subtitle: Text(
                          p.assignedByMe
                              ? l.memberAssignedByMe
                              : p.assignedBy != null
                              ? l.memberAssignedByOther(p.assignedBy!.displayName)
                              : l.memberOwnProgram,
                          style: TextStyle(color: c.fg2),
                        ),
                        // 내가 배정한 프로그램만 정의를 직접 고칠 수 있다(PUT /v1/trainer/members/{m}/programs/{id}).
                        trailing: p.assignedByMe
                            ? RowMenu<String>(
                                items: [RowMenuItem(value: 'edit', label: l.commonEdit, key: Key('member-program-edit-${p.id}'))],
                                onSelected: (_) async {
                                  await context.push(Routes.memberProgramEdit(memberId, p.id));
                                  ref.invalidate(memberProgramsProvider(memberId));
                                },
                              )
                            : null,
                      ),
                    ),
                  if (list.isNotEmpty && programs.isNotEmpty) header(l.memberInstancesHeader),
                  for (final i in list)
                    Card(
                      key: Key('member-instance-${i.id}'),
                      child: ListTile(
                        title: Text(i.name),
                        subtitle: Text(
                          [
                            switch (i.status) {
                              'ACTIVE' => l.instanceStatusActive,
                              'PAUSED' => l.instanceStatusPaused,
                              'FINISHED' => l.instanceStatusFinished,
                              _ => '',
                            },
                            if (i.assignedByMe)
                              l.memberAssignedByMe
                            else if (i.assignedBy != null)
                              l.memberAssignedByOther(i.assignedBy!.displayName)
                            else
                              l.memberOwnProgram,
                          ].where((e) => e.isNotEmpty).join(' · '),
                          style: TextStyle(color: c.fg2),
                        ),
                        // 내가 배정한 진행 중 프로그램만 고칠 수 있다.
                        trailing: i.assignedByMe && !i.finished
                            ? RowMenu<String>(
                                items: [RowMenuItem(value: 'edit', label: l.commonEdit, key: Key('member-instance-edit-${i.id}'))],
                                onSelected: (_) async {
                                  await context.push(Routes.memberInstanceEdit(memberId, i.id));
                                  ref.invalidate(memberInstancesProvider(memberId));
                                },
                              )
                            : null,
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// 배정할 프로그램 고르기: 내 프로그램·템플릿 중에서. 고르면 programId 로 닫힌다. "새로 만들기"는 기존 편집기를 연다.
class AssignProgramSheet extends ConsumerStatefulWidget {
  const AssignProgramSheet({super.key});

  @override
  ConsumerState<AssignProgramSheet> createState() => _AssignProgramSheetState();
}

class _AssignProgramSheetState extends ConsumerState<AssignProgramSheet> {
  late Future<List<ProgramSummary>> _future = ref.read(programRepositoryProvider).listPrograms();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(l.memberAssignTitle, style: Theme.of(context).textTheme.titleLarge),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              key: const Key('assign-create-new'),
              onPressed: () async {
                // 내 프로그램으로 새로 만든 뒤 목록에서 골라 배정한다.
                await context.push(Routes.programEditor);
                if (mounted) setState(() => _future = ref.read(programRepositoryProvider).listPrograms());
              },
              icon: const Icon(Icons.add),
              label: Text(l.memberAssignCreate),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder<List<ProgramSummary>>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) {
                  return ErrorRetry(
                    error: snap.error!,
                    onRetry: () => setState(() => _future = ref.read(programRepositoryProvider).listPrograms()),
                  );
                }
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final all = snap.data!;
                final mine = [for (final p in all) if (!p.builtIn) p];
                final templates = [for (final p in all) if (p.builtIn) p];
                Widget header(String t) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(t, style: Theme.of(context).textTheme.titleSmall),
                );
                Widget tile(ProgramSummary p) => ListTile(
                  key: Key('assign-program-${p.id}'),
                  title: Text(p.name),
                  subtitle: Text(l.memberAssignDays(p.dayCount)),
                  onTap: () => Navigator.pop(context, p.id),
                );
                return ListView(
                  children: [
                    header(l.memberAssignMine),
                    if (mine.isEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(l.memberAssignMineEmpty)),
                    for (final p in mine) tile(p),
                    header(l.memberAssignTemplates),
                    for (final p in templates) tile(p),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
