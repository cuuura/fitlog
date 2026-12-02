// 덤벨 '범위로 추가' 시트(계약 gym-registration-fixes 3-1·7절): 시작·끝·간격과 따로 더할 무게를 받아 [DumbbellRange]를 돌려준다.
// 장소 시트의 덤벨 칸과 장소 상세 '확인할 것' 카드가 같이 쓴다.
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/ui/form_sheet.dart';
import '../../l10n/gen/app_localizations.dart';
import 'location_sheet.dart' show parseDumbbells;

String _n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

double? _parse(String t) => double.tryParse(t.trim().replaceAll(',', '.'));

/// 적용하면 범위를, 취소하면 null. [initial]이 있으면 칸을 채운다.
Future<DumbbellRange?> showDumbbellRangeSheet(BuildContext context, {DumbbellRange? initial, List<double> current = const []}) =>
    showFormSheet<DumbbellRange>(context, builder: (_) => DumbbellRangeSheet(initial: initial, current: current));

class DumbbellRangeSheet extends StatefulWidget {
  const DumbbellRangeSheet({super.key, this.initial, this.current = const []});
  final DumbbellRange? initial;

  /// 지금 장소의 덤벨 목록. 있으면 처음 칸(시작·끝·간격)을 거기서 짐작해 채운다.
  final List<double> current;

  @override
  State<DumbbellRangeSheet> createState() => _DumbbellRangeSheetState();
}

class _DumbbellRangeSheetState extends State<DumbbellRangeSheet> {
  late final TextEditingController _from;
  late final TextEditingController _to;
  late final TextEditingController _step;
  late final TextEditingController _extra;
  bool _showError = false;

  @override
  void initState() {
    super.initState();
    final r = widget.initial;
    final cur = widget.current;
    _from = TextEditingController(text: r != null ? _n(r.fromKg) : (cur.isEmpty ? '' : _n(cur.first)));
    _to = TextEditingController(text: r != null ? _n(r.toKg) : (cur.isEmpty ? '' : _n(cur.last)));
    _step = TextEditingController(text: r != null ? _n(r.stepKg) : '');
    _extra = TextEditingController(text: r == null ? '' : r.extra.map(_n).join(', '));
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    _step.dispose();
    _extra.dispose();
    super.dispose();
  }

  /// 입력이 모두 숫자면 범위, 아니면 null(규칙 위반은 [DumbbellRange.valid]로 따로 본다).
  DumbbellRange? get _range {
    final from = _parse(_from.text);
    final to = _parse(_to.text);
    final step = _parse(_step.text);
    if (from == null || to == null || step == null) return null;
    final extraText = _extra.text.trim();
    final extra = extraText.isEmpty ? <double>[] : parseDumbbells(extraText);
    if (extra == null) return null;
    return DumbbellRange(fromKg: from, toKg: to, stepKg: step, extra: extra);
  }

  bool get _ok => _range?.valid ?? false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final range = _range;
    final preview = range != null && range.valid ? range.expand() : null;
    return FormSheet<DumbbellRange>(
      title: l.dbRangeTitle,
      submitLabel: l.dbRangeApply,
      submitKey: const Key('range-apply'),
      onSubmit: () async {
        if (!_ok) {
          setState(() => _showError = true);
          return null;
        }
        return _range;
      },
      children: [
        Text(l.dbRangeHelp, style: text.bodySmall),
        Row(
          children: [
            for (final (key, ctl, label) in [
              ('range-from', _from, l.dbRangeFrom),
              ('range-to', _to, l.dbRangeTo),
              ('range-step', _step, l.dbRangeStep),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextField(
                    key: Key(key),
                    controller: ctl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: label),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ),
          ],
        ),
        TextField(
          key: const Key('range-extra'),
          controller: _extra,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: l.dbRangeExtra, hintText: l.dbRangeExtraHint),
          onChanged: (_) => setState(() {}),
        ),
        if (preview != null)
          Text(l.dbRangePreview(preview.length, preview.map(_n).join(', ')), key: const Key('range-preview'), style: text.bodySmall)
        else if (_showError)
          Text(
            l.dbRangeInvalid,
            key: const Key('range-error'),
            style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
