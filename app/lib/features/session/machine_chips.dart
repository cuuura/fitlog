// 종목–기구 연동 2단계(contracts/v1.2/gym-machine-stage2.md 2-2): 앱바 장소 칩, 종목 카드 기구 칩, "지난번 이 기구" 줄.
import 'dart:ui' show PathMetric;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/dto.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../locations/location_switch.dart';
import '../locations/locations_logic.dart';
import 'machine_logic.dart';
import 'machine_picker.dart';
import 'machine_ratio.dart';
import 'plan_logic.dart' show formatPastSets;

/// 같은 종목·같은 기구의 마지막 끝난 세션의 세트(로컬 DB). 없으면 null. 오류는 "기록 없음"으로 본다.
final lastOnMachineProvider = FutureProvider.family<LastSets?, ({String exerciseId, String machineId, String sessionId})>((
  ref,
  k,
) async {
  try {
    return await ref
        .watch(sessionRepositoryProvider)
        .lastSetsFor(k.exerciseId, excludeSessionId: k.sessionId, machineId: k.machineId);
  } catch (_) {
    return null;
  }
});

/// 세션의 장소: 세션에 저장된 장소, 없으면 지금 운동 장소.
GymLocation? sessionLocationOf(Session session, List<GymLocation> all, GymLocation? current) =>
    locationById(all, session.locationId) ?? current;

/// 앱바 장소 칩 "📍 짐박스 강남". 누르면 장소 고르기. 장소가 하나도 없으면 아무것도 그리지 않는다.
class SessionLocationChip extends ConsumerWidget {
  const SessionLocationChip({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(locationsProvider).value ?? const <GymLocation>[];
    if (all.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final loc = sessionLocationOf(session, all, ref.watch(currentLocationProvider));
    final colors = AppColors.of(context);
    return Tooltip(
      message: l.sessionLocationChipTip,
      child: ActionChip(
        key: const Key('session-location-chip'),
        visualDensity: VisualDensity.compact,
        avatar: Icon(Icons.place_outlined, size: 16, color: loc == null ? null : colors.accent),
        label: Text(loc?.name ?? l.sessionLocationChipNone, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: loc == null ? null : colors.accentSoft,
        onPressed: () => pickSessionLocation(context, ref),
      ),
    );
  }
}

/// 종목 카드 제목 아래 기구 줄: 기구 칩 `기구 <이름> ▾`(없으면 점선 '기구 선택'), 장소가 없으면 안내 글, 그 아래 "지난번 이 기구".
class MachineChipRow extends ConsumerWidget {
  const MachineChipRow({super.key, required this.session, required this.se, required this.type, required this.unit});
  final Session session;
  final SessionExercise se;
  final ExerciseType type;
  final WeightUnit unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final all = ref.watch(locationsProvider).value ?? const <GymLocation>[];
    final loc = sessionLocationOf(session, all, ref.watch(currentLocationProvider));
    final text = Theme.of(context).textTheme;
    if (loc == null) {
      // 장소가 하나라도 있는데 아직 안 정했을 때만 안내한다(장소를 아예 안 쓰는 사용자에겐 줄을 늘리지 않는다).
      if (all.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(l.machChipNeedLocation, key: Key('machine-need-location-${se.id}'), style: text.bodySmall),
      );
    }
    final chosen = hasMachine(se);
    final last = se.machineId == null
        ? null
        : ref
              .watch(lastOnMachineProvider((exerciseId: se.exerciseId, machineId: se.machineId!, sessionId: session.id)))
              .whenOrNull(data: (v) => v);
    final plan = ref.watch(sessionRatioInfoProvider(session.id)).value;
    final ratio = resolveMachineRatio(
      machineId: se.machineId,
      exerciseId: se.exerciseId,
      locations: all,
      plan: plan,
      liftKey: se.liftKey,
    );
    // 계획이 '처음 쓰는 기구'라고 한 그 기구가 아직 붙어 있고 끝낸 세트가 없을 때만 안내한다.
    final plannedId = plan?.selected[se.liftKey]?.machineId;
    final firstUse =
        plan?.notes[se.liftKey] == 'FIRST_USE' &&
        se.machineId != null &&
        (plannedId == null || plannedId == se.machineId) &&
        !se.sets.any((w) => w.completedAt != null);
    final isoLateral = se.machineId != null && locateMachine(all, se.machineId!)?.machine.isoLateral == true;
    final pastText = last == null ? '' : formatPastSets(last.sets, type, unit);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              _MachineChip(
                key: Key('machine-chip-${se.id}'),
                label: chosen ? l.machChipLabel(se.machineName ?? '') : l.machChipSelect,
                chosen: chosen,
                onTap: () => changeMachineFlow(context, ref, session: session, se: se),
              ),
              if (isoLateral)
                Text(l.machIsoLateral, key: Key('machine-iso-${se.id}'), style: text.bodySmall),
              if (ratio != null && ratio.showsOnCard)
                Text(
                  ratio.isManual ? l.machRatioManual(ratio.percent) : l.machRatioVs(ratio.percent),
                  key: Key('machine-ratio-${se.id}'),
                  style: text.bodySmall,
                ),
            ],
          ),
        ),
        if (firstUse)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(l.machFirstUse, key: Key('machine-first-use-${se.id}'), style: text.bodySmall),
          ),
        if (pastText.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(l.machLastOnMachine(pastText), key: Key('machine-last-${se.id}'), style: text.bodySmall),
          ),
      ],
    );
  }
}

class _MachineChip extends StatelessWidget {
  const _MachineChip({super.key, required this.label, required this.chosen, required this.onTap});
  final String label;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(color: chosen ? colors.accent : colors.fg2);
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(label, style: style, maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 4),
          Icon(Icons.arrow_drop_down, size: 18, color: chosen ? colors.accent : colors.fg2),
        ],
      ),
    );
    return Material(
      color: chosen ? colors.accentSoft : Colors.transparent,
      shape: chosen ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)) : null,
      borderRadius: chosen ? null : BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: chosen
            ? body
            : CustomPaint(painter: _DashedBorder(colors.line), child: body),
      ),
    );
  }
}

/// 둥근 사각형 점선 테두리('기구 선택' 칩).
class _DashedBorder extends CustomPainter {
  _DashedBorder(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final PathMetric m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
        d += 7;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
