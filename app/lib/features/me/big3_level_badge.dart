// 3대 수준 배지: "중급 · 체중의 3.4배" + "상급까지 +42.5 kg". 누르면 기준표 시트.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart' show Sex;
import '../../core/settings/settings_controller.dart';
import '../../core/theme.dart';
import '../../core/ui/form_sheet.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import 'big3_logic.dart';

final _bodyMeasurementsProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(bodyRepositoryProvider).watchMeasurements(),
);

/// 가장 최근 체중(kg). 신체 측정이 없으면 null(프로필에는 체중이 없다).
final big3BodyWeightKgProvider = Provider.autoDispose<double?>((ref) {
  final list = ref.watch(_bodyMeasurementsProvider).value;
  return list?.where((m) => m.weightKg != null).firstOrNull?.weightKg;
});

String big3LevelName(AppLocalizations l, Big3Level v) => switch (v) {
  Big3Level.novice => l.big3LevelNovice,
  Big3Level.beginner => l.big3LevelBeginner,
  Big3Level.intermediate => l.big3LevelIntermediate,
  Big3Level.advanced => l.big3LevelAdvanced,
  Big3Level.elite => l.big3LevelElite,
};

String _kg(double v) {
  final r = (v * 10 - 1e-9).ceil() / 10; // 남은 양은 올림해서 '이만큼이면 된다'가 되게.
  return r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toStringAsFixed(1);
}

/// [totalKg]가 없거나 체중이 없으면 아무것도 그리지 않는다.
class Big3LevelBadge extends ConsumerWidget {
  const Big3LevelBadge({super.key, required this.totalKg});
  final double? totalKg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weight = ref.watch(big3BodyWeightKgProvider);
    final sex = ref.watch(settingsProvider.select((s) => s.sex));
    final r = big3Level(totalKg, weight, sex);
    if (r == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final next = r.next == null
        ? l.big3LevelTop
        : l.big3LevelNext(big3LevelName(l, r.next!), _kg(r.remainingKg!));
    return Align(
      alignment: Alignment.centerLeft,
      child: InkWell(
        key: const Key('big3-level-badge'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => showBig3LevelSheet(context, sex),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: c.surface3, borderRadius: BorderRadius.circular(999)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.military_tech_outlined, size: 16, color: c.fg2),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        l.big3LevelBadge(big3LevelName(l, r.level), r.multiple.toStringAsFixed(1)),
                        key: const Key('big3-level-text'),
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.fg),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right, size: 16, color: c.fg2),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(next, key: const Key('big3-level-next'), style: TextStyle(fontSize: 13, color: c.fg2)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 기준표 시트. [sex]에 맞는 열을 진하게 보여 준다.
Future<void> showBig3LevelSheet(BuildContext context, Sex? sex) {
  return showFormSheet<bool>(
    context,
    builder: (ctx) {
      final l = AppLocalizations.of(ctx);
      final c = AppColors.of(ctx);
      final cols = [
        (l.profileSexMale, big3LevelMale, sex == Sex.MALE),
        (l.profileSexFemale, big3LevelFemale, sex == Sex.FEMALE),
        (l.big3LevelSexNone, big3LevelNeutral, sex == null),
      ];
      Widget cell(String t, {bool bold = false, TextAlign align = TextAlign.end}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          t,
          textAlign: align,
          style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: bold ? c.fg : c.fg2),
        ),
      );
      return FormSheet<bool>(
        title: l.big3LevelSheetTitle,
        submitLabel: l.big3LevelSheetClose,
        submitKey: const Key('big3-level-close'),
        onSubmit: () async => true,
        children: [
          Text(l.big3LevelSheetHint, style: TextStyle(fontSize: 14, color: c.fg2)),
          Table(
            key: const Key('big3-level-table'),
            columnWidths: const {0: FlexColumnWidth(0.9)},
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(children: [const SizedBox.shrink(), for (final col in cols) cell(col.$1, bold: col.$3)]),
              for (var i = 0; i < Big3Level.values.length; i++)
                TableRow(
                  children: [
                    cell(big3LevelName(l, Big3Level.values[i]), bold: true, align: TextAlign.start),
                    for (final col in cols)
                      cell(i == 0 ? '-' : l.big3LevelSheetMultiple(col.$2[i - 1].toStringAsFixed(1)), bold: col.$3),
                  ],
                ),
            ],
          ),
          Text(l.big3LevelSheetNote, key: const Key('big3-level-note'), style: TextStyle(fontSize: 13, color: c.fg2)),
        ],
      );
    },
  );
}
