// 프로그램 상세의 '주 구조': 요일(회차)마다 종목 카드, 종목마다 세트를 한 줄씩(세트×횟수 · 무게 기준 · AMRAP 등).
// 예전에는 "스쿼트  3×5" 글자 한 줄이라 무게·세트 상세가 보이지 않았다(2026-12-01 사용자 지적).
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart' show WeightUnit;
import '../../core/theme.dart';
import '../../core/units.dart';
import '../../l10n/gen/app_localizations.dart';
import '../program_editor/editor_common.dart' show setSummary;
import '../program_editor/program_definition.dart' show Json;
import 'program_common.dart';

class ProgramDayView extends StatelessWidget {
  const ProgramDayView({
    super.key,
    required this.day,
    required this.index,
    required this.liftName,
    required this.unitOfLift,
    this.estimateKg,
  });

  /// 세트 하나의 예상 무게(kg). 작업 무게·TM 비율 세트에서 사용자 1RM 기반 제안이 있을 때만 값. 없으면 null.
  final double? Function(String liftKey, Map<String, Object?> load)? estimateKg;

  final Map<String, Object?> day;
  final int index;
  final String Function(String liftKey) liftName;
  final WeightUnit Function(String liftKey) unitOfLift;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final dayKey = day['key'] as String? ?? '${index + 1}';
    final weekday = day['weekday'] is String ? weekdayLabel(l, day['weekday'] as String) : null;
    final name = day['name'] is String && (day['name'] as String).isNotEmpty ? day['name'] as String : dayKey;
    final exercises = (day['exercises'] as List? ?? const []).whereType<Map>().toList();
    return Column(
      key: Key('program-day-$dayKey'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: Row(
            children: [
              if (weekday != null) ...[
                Text(weekday, style: theme.textTheme.titleSmall?.copyWith(color: c.accentStrong)),
                const SizedBox(width: 8),
              ],
              Expanded(child: Text(name, style: theme.textTheme.titleSmall)),
            ],
          ),
        ),
        for (final (j, ex) in exercises.indexed) _Exercise(
          key: Key('program-day-$dayKey-ex-$j'),
          ex: ex.cast<String, Object?>(),
          name: liftName(ex['lift'] as String? ?? ''),
          unit: unitOfLift(ex['lift'] as String? ?? ''),
          estimate: estimateKg == null ? null : (load) => estimateKg!(ex['lift'] as String? ?? '', load),
          l: l,
          c: c,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _Exercise extends StatelessWidget {
  const _Exercise({super.key, required this.ex, required this.name, required this.unit, this.estimate, required this.l, required this.c});
  final double? Function(Map<String, Object?> load)? estimate;
  final Map<String, Object?> ex;
  final String name;
  final WeightUnit unit;
  final AppLocalizations l;
  final AppColors c;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sets = (ex['sets'] as List? ?? const []).whereType<Map>().map((s) => Json.from(s)).toList();
    final tags = [
      if (ex['accessory'] == true) '보조',
      if (ex['superset'] is String) '슈퍼세트 ${ex['superset']}',
      if (ex['restSec'] is num) '휴식 ${_rest((ex['restSec'] as num).toInt())}',
      if (sets.any((s) => s['weekly'] is List && (s['weekly'] as List).isNotEmpty)) '주차마다 바뀜',
    ];
    var work = 0, warm = 0;
    final labels = <String>[];
    for (final s in sets) {
      final w = s['warmup'] == true;
      labels.add(_label(s, w ? warm : work, w ? 'W' : ''));
      if (w) {
        warm += _count(s);
      } else {
        work += _count(s);
      }
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 4),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          if (tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(tags.join(' · '), style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
            ),
          const SizedBox(height: 4),
          for (final (i, s) in sets.indexed) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 36,
                    child: Text(
                      labels[i],
                      style: theme.textTheme.labelMedium?.copyWith(color: c.fg2),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _line(s),
                      style: AppNum.table(context).copyWith(fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _line(Map<String, Object?> s) {
    final text = setSummary(l, Map<String, dynamic>.from(s)..remove('warmup'), unit);
    final load = s['load'];
    final kg = load is Map && estimate != null ? estimate!(load.cast<String, Object?>()) : null;
    return kg == null ? text : '$text · 약 ${Units.format(kg, unit)}';
  }

  static int _count(Map s) => s['count'] is num ? (s['count'] as num).toInt().clamp(1, 99) : 1;
  static String _label(Map s, int before, String p) {
    final n = _count(s);
    return n > 1 ? '$p${before + 1}–$p${before + n}'.replaceFirst('–$p', '–') : '$p${before + 1}';
  }

  static String _rest(int sec) => sec >= 60 ? '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}' : '$sec초';
}
