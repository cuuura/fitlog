// 결과지 인식 결과 확인 시트(v2.0 body-composition.md §4.2): 항목별 값 칸(LOW 는 주황), 측정 일시, 원문 접기, 저장(source OCR).
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/body_fields.dart';
import '../../core/clock.dart';
import '../../core/ids.dart';
import '../../core/theme.dart';
import '../../core/ui/form_sheet.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../profile/body_field_labels.dart';

/// 확인하고 저장하면 true.
Future<bool?> showBodyOcrConfirmSheet(BuildContext context, {required BodyOcrResult result, required String rawText}) =>
    showFormSheet<bool>(context, builder: (_) => BodyOcrConfirmSheet(result: result, rawText: rawText));

class BodyOcrConfirmSheet extends ConsumerStatefulWidget {
  const BodyOcrConfirmSheet({super.key, required this.result, required this.rawText});
  final BodyOcrResult result;
  final String rawText;

  @override
  ConsumerState<BodyOcrConfirmSheet> createState() => _BodyOcrConfirmSheetState();
}

class _BodyOcrConfirmSheetState extends ConsumerState<BodyOcrConfirmSheet> {
  /// 서버가 찾은 항목(앱이 아는 것만). 순서는 BodyField 선언 순서.
  late final List<BodyField> _fields;
  final Map<BodyField, TextEditingController> _ctl = {};
  final Set<BodyField> _edited = {}; // 사용자가 고친 칸은 더 이상 LOW 표시를 하지 않는다.
  final Map<BodyField, String> _err = {};
  late DateTime _at;
  String? _empty;

  @override
  void initState() {
    super.initState();
    _fields = [
      for (final f in BodyField.values)
        if (widget.result.fields.containsKey(f.key)) f,
    ];
    for (final f in _fields) {
      final v = widget.result.fields[f.key]!.value;
      _ctl[f] = TextEditingController(text: v == v.roundToDouble() ? v.round().toString() : v.toString());
    }
    _at = (widget.result.measuredAt ?? ref.read(clockProvider)()).toLocal();
  }

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final now = ref.read(clockProvider)().toLocal();
    final d = await showDatePicker(
      context: context,
      initialDate: _at.isAfter(now) ? now : _at,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (!mounted) return;
    setState(() => _at = DateTime(d.year, d.month, d.day, t?.hour ?? _at.hour, t?.minute ?? _at.minute));
  }

  Future<bool?> _submit() async {
    final l = AppLocalizations.of(context);
    final values = <BodyField, double>{};
    final err = <BodyField, String>{};
    for (final f in _fields) {
      final t = _ctl[f]!.text.trim();
      if (t.isEmpty) continue;
      final x = double.tryParse(t.replaceAll(',', '.'));
      if (x == null || !f.inRange(x) || (f.isInt && x != x.roundToDouble())) {
        err[f] = l.bodyInvalid(_trim(f.min), _trim(f.max), bodyFieldUnit(f));
      } else {
        values[f] = x;
      }
    }
    final none = values.isEmpty && err.isEmpty;
    setState(() {
      _err
        ..clear()
        ..addAll(err);
      _empty = none ? l.bodyNeedOne : null;
    });
    if (err.isNotEmpty || none) return null;
    final now = ref.read(clockProvider)();
    final at = _at.toUtc().isAfter(now) ? now : _at.toUtc();
    await ref
        .read(bodyRepositoryProvider)
        .add(bodyMeasurementFrom(id: newId(), measuredAt: at, values: values, source: MeasurementSource.OCR));
    return true;
  }

  static String _trim(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final dateText = DateFormat.yMd(Localizations.localeOf(context).toString()).add_Hm().format(_at);
    final anyLow = _fields.any((f) => !widget.result.fields[f.key]!.high);
    return FormSheet<bool>(
      title: l.bodyOcrConfirmTitle,
      submitLabel: l.commonSave,
      submitKey: const Key('ocr-save'),
      onSubmit: _submit,
      children: [
        Text(l.bodyOcrConfirmHint),
        if (anyLow)
          Container(
            key: const Key('ocr-low-hint'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: c.warnSoft, borderRadius: BorderRadius.circular(8)),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 18, color: c.warn),
                const SizedBox(width: 8),
                Expanded(child: Text(l.bodyOcrLowHint, style: TextStyle(color: c.warn))),
              ],
            ),
          ),
        for (final w in widget.result.warnings)
          if (w.message.isNotEmpty) Text(w.message, key: Key('ocr-warning-${w.code}'), style: TextStyle(color: c.fg2)),
        for (final f in _fields)
          Builder(
            builder: (_) {
              final low = !widget.result.fields[f.key]!.high && !_edited.contains(f);
              final unit = bodyFieldUnit(f);
              return TextField(
                key: Key('ocr-field-${f.key}'),
                controller: _ctl[f],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                onChanged: (_) {
                  if (!low) return;
                  setState(() => _edited.add(f));
                },
                decoration: InputDecoration(
                  labelText: bodyFieldLabel(l, f),
                  suffixText: unit.isEmpty ? null : unit,
                  errorText: _err[f] ?? (f == _fields.first ? _empty : null),
                  errorMaxLines: 2,
                  helperText: low ? l.bodyOcrLowField : null,
                  helperStyle: TextStyle(color: c.warn),
                  filled: low,
                  fillColor: low ? c.warnSoft : null,
                  enabledBorder: low ? OutlineInputBorder(borderSide: BorderSide(color: c.warn, width: 1.5)) : null,
                ),
              );
            },
          ),
        if (_fields.isEmpty)
          Text(l.bodyOcrNothing, key: const Key('ocr-nothing'), style: TextStyle(color: c.fg2)),
        ListTile(
          key: const Key('ocr-date'),
          contentPadding: EdgeInsets.zero,
          title: Text(l.bodyMeasuredAt),
          subtitle: Text(dateText),
          trailing: const Icon(Icons.calendar_today_outlined),
          onTap: _pickDateTime,
        ),
        ExpansionTile(
          key: const Key('ocr-raw'),
          tilePadding: EdgeInsets.zero,
          title: Text(l.bodyOcrRawTitle),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: SelectableText(widget.rawText, key: const Key('ocr-raw-text'), style: TextStyle(color: c.fg2, fontSize: 12)),
            ),
          ],
        ),
      ],
    );
  }
}
