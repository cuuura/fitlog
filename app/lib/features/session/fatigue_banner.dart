// v1.1 FTG-1~3: 운동 전 컨디션 시트, 피로도 조회, 오늘 디로드 배너(analysis.md §2·§6).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/ui/form_sheet.dart';
import '../../data/providers.dart';
import '../../domain/repositories.dart';
import '../../l10n/gen/app_localizations.dart';

/// 세션 하나에 걸린 디로드 제안(메모리만, 앱을 다시 켜면 사라진다).
class DeloadOffer {
  const DeloadOffer({required this.instanceId, required this.planSeq, required this.percent, required this.reasons});
  final String instanceId;
  final int planSeq;
  final double percent;
  final List<String> reasons;
}

/// sessionId → 아직 결정하지 않은 제안.
class DeloadOffers extends Notifier<Map<String, DeloadOffer>> {
  @override
  Map<String, DeloadOffer> build() => const {};

  void offer(String sessionId, DeloadOffer o) => state = {...state, sessionId: o};
  void clear(String sessionId) => state = {...state}..remove(sessionId);
}

final deloadOffersProvider = NotifierProvider<DeloadOffers, Map<String, DeloadOffer>>(DeloadOffers.new);

/// 피로도를 조회해 디로드를 권하면 제안을 올린다. 오프라인·실패·억제면 아무것도 안 한다.
Future<void> checkFatigue(WidgetRef ref, Session session, Readiness? readiness) async {
  final instanceId = session.programInstanceId;
  final planSeq = session.planSeq;
  if (instanceId == null || planSeq == null) return;
  final offers = ref.read(deloadOffersProvider.notifier);
  final repo = ref.read(programRepositoryProvider);
  try {
    final r = await repo.fatigue(
      instanceId,
      sleep: readiness?.sleep,
      energy: readiness?.energy,
      soreness: readiness?.soreness,
    );
    if (!r.showBanner) return;
    offers.offer(
      session.id,
      DeloadOffer(
        instanceId: instanceId,
        planSeq: planSeq,
        percent: r.deloadPercent,
        reasons: [
          for (final x in r.reasons)
            if (x.text.isNotEmpty) x.text,
        ],
      ),
    );
  } catch (_) {
    // 온라인 전용: 실패하면 배너 없이 진행한다.
  }
}

/// 컨디션 시트. 값을 고르면 Readiness, 건너뛰면 빈 Readiness, 그냥 닫으면 null(시작 취소).
Future<Readiness?> showReadinessSheet(BuildContext context) =>
    showFormSheet<Readiness>(context, builder: (_) => const _ReadinessSheet());

class _ReadinessSheet extends StatefulWidget {
  const _ReadinessSheet();
  @override
  State<_ReadinessSheet> createState() => _ReadinessSheetState();
}

class _ReadinessSheetState extends State<_ReadinessSheet> {
  int? _sleep;
  int? _energy;
  int? _soreness;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FormSheet<Readiness>(
      title: l.readinessTitle,
      submitLabel: l.readinessSubmit,
      submitKey: const Key('readiness-submit'),
      onSubmit: () async => Readiness(sleep: _sleep, energy: _energy, soreness: _soreness),
      children: [
        _ChipRow(
          keyPrefix: 'readiness-sleep',
          label: l.readinessSleep,
          low: l.readinessBad,
          high: l.readinessGood,
          value: _sleep,
          onChanged: (v) => setState(() => _sleep = v),
        ),
        _ChipRow(
          keyPrefix: 'readiness-energy',
          label: l.readinessEnergy,
          low: l.readinessBad,
          high: l.readinessGood,
          value: _energy,
          onChanged: (v) => setState(() => _energy = v),
        ),
        // 근육통은 5가 "없음"이다(5가 가장 좋음).
        _ChipRow(
          keyPrefix: 'readiness-soreness',
          label: l.readinessSoreness,
          low: l.readinessSevere,
          high: l.readinessNone,
          value: _soreness,
          onChanged: (v) => setState(() => _soreness = v),
        ),
        TextButton(
          key: const Key('readiness-skip'),
          onPressed: () => Navigator.pop(context, const Readiness()),
          child: Text(l.readinessSkip),
        ),
      ],
    );
  }
}

class _ChipRow extends StatelessWidget {
  const _ChipRow({
    required this.keyPrefix,
    required this.label,
    required this.low,
    required this.high,
    required this.value,
    required this.onChanged,
  });
  final String keyPrefix;
  final String label;
  final String low;
  final String high;
  final int? value;
  final ValueChanged<int?> onChanged;

  String _text(int n) => n == 1
      ? '1 $low'
      : n == 5
      ? '5 $high'
      : '$n';

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (var n = 1; n <= 5; n++)
              ChoiceChip(
                key: Key('$keyPrefix-$n'),
                label: Text(_text(n)),
                selected: value == n,
                // 다시 누르면 선택 해제(칸마다 선택 사항).
                onSelected: (_) => onChanged(value == n ? null : n),
              ),
          ],
        ),
      ],
    );
  }
}

/// 운동 화면 맨 위 디로드 배너. 제안이 없으면 아무것도 그리지 않는다.
class DeloadBanner extends ConsumerStatefulWidget {
  const DeloadBanner({super.key, required this.session});
  final Session session;

  @override
  ConsumerState<DeloadBanner> createState() => _DeloadBannerState();
}

class _DeloadBannerState extends ConsumerState<DeloadBanner> {
  bool _open = false;
  bool _busy = false;

  Future<void> _decide(DeloadOffer offer, bool accept) async {
    if (_busy) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final offers = ref.read(deloadOffersProvider.notifier);
    final sessions = ref.read(sessionRepositoryProvider);
    final programs = ref.read(programRepositoryProvider);
    setState(() => _busy = true);
    try {
      final plan = await programs.deloadToday(offer.instanceId, offer.planSeq, accept: accept);
      if (accept && plan != null) await applyDeloadWeights(sessions, widget.session.id, plan);
      offers.clear(widget.session.id);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.fatigueDecisionError)));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offer = ref.watch(deloadOffersProvider)[widget.session.id];
    if (offer == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final percent = (offer.percent * 100).round();
    return Card(
      key: const Key('deload-banner'),
      color: cs.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.battery_alert_outlined, color: cs.onTertiaryContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.fatigueBanner(percent),
                    style: TextStyle(color: cs.onTertiaryContainer, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            if (offer.reasons.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('deload-reasons-toggle'),
                  onPressed: () => setState(() => _open = !_open),
                  icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
                  label: Text(l.fatigueReasons),
                ),
              ),
            if (_open)
              for (final r in offer.reasons)
                Padding(
                  padding: const EdgeInsets.only(left: 8, bottom: 4),
                  child: Text('• $r', style: TextStyle(color: cs.onTertiaryContainer)),
                ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('deload-keep'),
                  onPressed: _busy ? null : () => _decide(offer, false),
                  child: Text(l.fatigueKeep),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('deload-accept'),
                  onPressed: _busy ? null : () => _decide(offer, true),
                  child: Text(l.fatigueDeload),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 받은 계획의 무게로 아직 안 끝낸 세트의 목표 무게를 바꾼다(plannedSetKey로 맞춘다, 워밍업·무게 없는 세트는 건드리지 않음).
/// 입력 칸 무게는 비어 있거나 목표와 같았을 때만 같이 바꿔, 사용자가 직접 고친 값은 지킨다.
Future<void> applyDeloadWeights(SessionRepository repo, String sessionId, PlannedWorkout plan) async {
  final weights = <String, double>{
    for (final e in plan.exercises)
      for (final s in e.sets)
        if (!s.isWarmup && s.targetWeightKg != null) s.plannedSetKey: s.targetWeightKg!,
  };
  final session = await repo.watchSession(sessionId).first;
  if (session == null) return;
  for (final se in session.exercises) {
    for (final w in se.sets) {
      final key = w.plannedSetKey;
      final next = key == null ? null : weights[key];
      if (next == null || w.completedAt != null || w.isWarmup) continue;
      final followsTarget = w.weightKg == null || w.weightKg == w.targetWeightKg;
      await repo.updateSet(
        w.copyWith(targetWeightKg: () => next, weightKg: followsTarget ? () => next : null),
      );
    }
  }
}
