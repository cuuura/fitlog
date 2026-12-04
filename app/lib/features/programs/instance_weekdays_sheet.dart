// 진행 중 프로그램의 운동 요일 줄과 요일 바꾸기 시트(계약 v1.2 instance-weekdays §3).
import 'program_phase.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/ui/form_sheet.dart';
import '../../l10n/gen/app_localizations.dart';
import 'program_common.dart';

/// "A 월 · B 화 · C 목 · D 금". 요일이 하나도 없으면 "정해지지 않음".
String instanceWeekdaysSummary(AppLocalizations l, Map<String, Object?> def) {
  final items = [
    for (final d in programDays(def))
      if (d['weekday'] is String) l.instanceWeekdaysItem('${d['key']}', weekdayLabel(l, d['weekday'] as String)),
  ];
  return items.isEmpty ? l.instanceWeekdaysNone : items.join(' · ');
}

/// '운동 요일' 줄: 요약과 [요일 바꾸기] 버튼.
class InstanceWeekdaysRow extends StatelessWidget {
  const InstanceWeekdaysRow({super.key, required this.definition, required this.onEdit});
  final Map<String, Object?> definition;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.instanceWeekdaysTitle, style: theme.textTheme.labelLarge),
          const SizedBox(height: 2),
          Text(
            instanceWeekdaysSummary(l, definition),
            key: const Key('instance-weekdays-summary'),
            style: theme.textTheme.bodyMedium,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('instance-weekdays-edit'),
              onPressed: onEdit,
              icon: const Icon(Icons.edit_calendar_outlined),
              label: Text(l.instanceWeekdaysEdit),
            ),
          ),
        ],
      ),
    );
  }
}

/// 요일 시트를 연다. 저장하면 true. [requireAll]이면 모든 날에 요일을 골라야 저장된다('요일 고정'용).
/// [save]에는 바뀐 날과 '프로그램 기본 요일로도 저장'(instance-weekdays.md 7절) 여부를 넘긴다. 실패하면 예외를 던져 시트 안에 오류가 보이게 한다.
Future<bool?> showInstanceWeekdaysSheet(
  BuildContext context, {
  required Map<String, Object?> definition,
  required Future<void> Function(Map<String, String> changed, bool toProgram) save,
  bool requireAll = false,
}) => showFormSheet<bool>(
  context,
  builder: (_) => _WeekdaysSheet(definition: definition, save: save, requireAll: requireAll),
);

class _WeekdaysSheet extends StatefulWidget {
  const _WeekdaysSheet({required this.definition, required this.save, required this.requireAll});
  final Map<String, Object?> definition;
  final Future<void> Function(Map<String, String> changed, bool toProgram) save;
  final bool requireAll;

  @override
  State<_WeekdaysSheet> createState() => _WeekdaysSheetState();
}

class _WeekdaysSheetState extends State<_WeekdaysSheet> {
  late final Map<String, String> _initial = programDayWeekdays(widget.definition);
  late Map<String, String> _now = {..._initial};
  bool _toProgram = true;

  List<Map<String, Object?>> get _days => programDays(widget.definition);

  Map<String, String> get _changed => {
    for (final e in _now.entries)
      if (_initial[e.key] != e.value) e.key: e.value,
  };

  bool get _duplicate => weekdaysConflict(widget.definition, _now);

  bool get _complete => _days.every((d) => _now.containsKey('${d['key']}'));

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    final canSave =
        !_duplicate && (_changed.isNotEmpty || (_toProgram && _now.isNotEmpty)) && (!widget.requireAll || _complete);
    return FormSheet<bool>(
      title: l.instanceWeekdaysSheetTitle,
      submitLabel: l.commonSave,
      enabled: canSave,
      failureMessage: (e) => errorMessage(l, e),
      onSubmit: () async {
        await widget.save(_changed, _toProgram);
        return true;
      },
      children: [
        if (widget.requireAll)
          Text(l.instanceWeekdaysFixedHint, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
        for (final d in _days)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${d['name'] ?? d['key']}', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final code in programWeekdayCodes)
                    ChoiceChip(
                      key: Key('instance-weekday-${d['key']}-$code'),
                      label: Text(weekdayLabel(l, code)),
                      selected: _now['${d['key']}'] == code,
                      onSelected: (_) => setState(() => _now = {..._now, '${d['key']}': code}),
                    ),
                ],
              ),
            ],
          ),
        CheckboxListTile(
          key: const Key('instance-weekdays-to-program'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          value: _toProgram,
          onChanged: (v) => setState(() => _toProgram = v ?? false),
          title: Text(l.instanceWeekdaysToProgram),
          subtitle: Text(l.instanceWeekdaysToProgramHint),
        ),
        if (_duplicate)
          Row(
            key: const Key('instance-weekdays-duplicate'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: c.warn),
              const SizedBox(width: 8),
              Expanded(
                child: Text(l.instanceWeekdaysDuplicate, style: theme.textTheme.bodySmall?.copyWith(color: c.warn)),
              ),
            ],
          ),
      ],
    );
  }
}
