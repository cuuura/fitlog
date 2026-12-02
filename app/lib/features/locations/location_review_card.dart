// 장소 상세 맨 위 '확인할 것 N개' 카드(계약 gym-registration-fixes 5·7절).
// 서버가 계산한 reviewItems 를 항목마다 행동과 함께 보여 준다: 덤벨 범위 시트, 원판 입력, 미연결 기구 후보 칩, AI 기구 확인.
// 모르는 code 는 message 만 보여 준다. 행동은 모두 서버를 거치므로 오프라인이면 실패 문구만 보인다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import 'dumbbell_range_sheet.dart';
import 'locations_logic.dart' show locationsProvider;
import 'location_sheet.dart' show showLocationSheet;

class LocationReviewCard extends ConsumerStatefulWidget {
  const LocationReviewCard({super.key, required this.location, this.onOpenMachine});
  final GymLocation location;

  /// ISO_LATERAL_BASIS 처럼 기구를 열어 고칠 항목에서 그 기구의 시트를 연다(없으면 버튼을 숨긴다).
  final void Function(GymMachine machine)? onOpenMachine;

  @override
  ConsumerState<LocationReviewCard> createState() => _LocationReviewCardState();
}

class _LocationReviewCardState extends ConsumerState<LocationReviewCard> {
  bool _expanded = false;
  bool _busy = false;

  GymLocation get _loc => widget.location;

  /// 서버 호출 하나를 감싼다: 성공하면 목록을 다시 받고 [done] 안내, 실패하면 오류 안내.
  Future<void> _run(Future<void> Function() action, String done) async {
    if (_busy) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(locationsProvider);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.commonError)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fillRange() async {
    final l = AppLocalizations.of(context);
    final r = await showDumbbellRangeSheet(context, current: _loc.dumbbells);
    if (r == null || !mounted) return;
    // 범위로 채우면 전부로 본다(계약 3-1 기본). 목록은 범위로만 보낸다.
    await _run(
      () async {
        await ref.read(locationRepositoryProvider).update(_loc.copyWith(dumbbellsStatus: ListStatus.COMPLETE), dumbbellRange: r);
      },
      l.reviewRangeSaved,
    );
  }

  /// 목록이 전부라고 표시(PUT machinesStatus COMPLETE). 기구는 보내지 않는다.
  Future<void> _machinesComplete() async {
    final l = AppLocalizations.of(context);
    await _run(
      () async {
        await ref.read(locationRepositoryProvider).update(_loc.copyWith(machinesStatus: ListStatus.COMPLETE));
      },
      l.reviewStatusSaved,
    );
  }

  Future<void> _link(GymMachine m, String exerciseId) async {
    final l = AppLocalizations.of(context);
    await _run(
      () async {
        await ref.read(locationRepositoryProvider).patchMachine(
          _loc.id,
          m,
          m.copyWith(exerciseIds: [...m.exerciseIds, if (!m.exerciseIds.contains(exerciseId)) exerciseId]),
        );
      },
      l.reviewLinked,
    );
  }

  Future<void> _verify({List<String>? ids}) async {
    final l = AppLocalizations.of(context);
    await _run(() => ref.read(locationRepositoryProvider).verifyMachines(_loc.id, machineIds: ids), l.reviewVerified);
  }

  @override
  Widget build(BuildContext context) {
    final items = _loc.reviewItems;
    if (items.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    return Card(
      key: const Key('location-review-card'),
      margin: const EdgeInsets.only(bottom: 12),
      color: c.accentSoft,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.reviewTitle(items.length), key: const Key('review-title'), style: text.titleMedium),
            const SizedBox(height: 4),
            for (var i = 0; i < items.length; i++) _item(context, l, c, items[i], i),
          ],
        ),
      ),
    );
  }

  Widget _item(BuildContext context, AppLocalizations l, AppColors c, ReviewItem it, int index) {
    final text = Theme.of(context).textTheme;
    final key = Key('review-item-$index');
    switch (it.code) {
      case ReviewItem.dumbbellsPartial:
      case ReviewItem.dumbbellsEmpty:
        return _row(key, it.message, TextButton(
          key: Key('review-fill-range-$index'),
          onPressed: _busy ? null : _fillRange,
          child: Text(l.reviewFillRange),
        ));
      case ReviewItem.platesAssumed:
        return _row(key, it.message, TextButton(
          key: Key('review-edit-plates-$index'),
          onPressed: _busy ? null : () => showLocationSheet(context, editing: _loc),
          child: Text(l.reviewEditPlates),
        ));
      case ReviewItem.equipmentPartial:
        return _row(key, it.message, TextButton(
          key: Key('review-open-location-$index'),
          onPressed: _busy ? null : () => showLocationSheet(context, editing: _loc),
          child: Text(l.reviewOpenLocation),
        ));
      case ReviewItem.machinesPartial:
        return _row(key, it.message, TextButton(
          key: Key('review-machines-complete-$index'),
          onPressed: _busy ? null : _machinesComplete,
          child: Text(l.reviewMachinesComplete),
        ));
      case ReviewItem.isoLateralBasis:
        final iso = _loc.machines.where((e) => e.id == it.machineId).firstOrNull;
        final open = widget.onOpenMachine;
        return _row(key, it.message, iso == null || open == null
            ? null
            : TextButton(
                key: Key('review-open-machine-$index'),
                onPressed: _busy ? null : () => open(iso),
                child: Text(l.reviewOpenMachine),
              ));
      case ReviewItem.machineUnlinked:
        final m = _loc.machines.where((e) => e.id == it.machineId).firstOrNull;
        return Padding(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(it.message, style: text.bodyMedium),
              if (m != null && it.suggestions.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final s in it.suggestions)
                      ActionChip(
                        key: Key('review-suggest-${m.id}-${s.exerciseId}'),
                        label: Text(s.name),
                        onPressed: _busy ? null : () => _link(m, s.exerciseId),
                      ),
                  ],
                ),
            ],
          ),
        );
      case ReviewItem.machinesUnverified:
        final pending = [
          for (final m in _loc.machines)
            if (m.needsReview) m,
        ];
        final n = it.count ?? pending.length;
        return Padding(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(l.reviewVerifyAll(n), style: text.bodyMedium)),
                  FilledButton.tonal(
                    key: const Key('review-verify-all'),
                    onPressed: _busy ? null : () => _verify(),
                    child: Text(l.reviewVerifyOne),
                  ),
                ],
              ),
              if (pending.isNotEmpty)
                TextButton(
                  key: const Key('review-verify-toggle'),
                  onPressed: () => setState(() => _expanded = !_expanded),
                  child: Text(_expanded ? l.reviewHideMachines : l.reviewShowMachines),
                ),
              if (_expanded)
                for (final m in pending)
                  Row(
                    key: Key('review-machine-${m.id}'),
                    children: [
                      Expanded(child: Text([m.name, if (m.brand != null) m.brand!, if (m.model != null) m.model!].join(' · '))),
                      TextButton(
                        key: Key('review-verify-${m.id}'),
                        onPressed: _busy ? null : () => _verify(ids: [m.id]),
                        child: Text(l.reviewVerifyOne),
                      ),
                    ],
                  ),
            ],
          ),
        );
      default:
        // ISO_LATERAL_NO_SINGLE(정보성)와 모르는 code: 문구만.
        return _row(key, it.message, null);
    }
  }

  Widget _row(Key key, String message, Widget? action) => Padding(
    key: key,
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(message, style: Theme.of(context).textTheme.bodyMedium)),
        ?action,
      ],
    ),
  );
}
