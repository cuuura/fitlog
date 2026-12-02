// 신체 수치 입력·수정 시트(body-strength.md §6): 체중·체지방률·골격근량 한 장, 하나만 있어도 저장.
// MY 탭 '내 수치' 카드의 +, 체중 화면의 기록 수정이 같이 쓴다.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/body_fields.dart';
import '../../core/clock.dart';
import '../../core/ids.dart';
import '../../core/one_rm_calc.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/units.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import 'body_field_labels.dart';

/// 새로 넣거나([existing]이 null) 고친다. 저장하면 true.
Future<bool?> showBodySheet(BuildContext context, {BodyMeasurement? existing}) =>
    showFormSheet<bool>(context, builder: (_) => BodyMeasurementSheet(existing: existing));

class BodyMeasurementSheet extends ConsumerStatefulWidget {
  const BodyMeasurementSheet({super.key, this.existing});
  final BodyMeasurement? existing;

  @override
  ConsumerState<BodyMeasurementSheet> createState() => _BodyMeasurementSheetState();
}

class _BodyMeasurementSheetState extends ConsumerState<BodyMeasurementSheet> {
  late final TextEditingController _weight, _fat, _muscle;
  late final String _w0, _f0, _m0; // 처음 표시한 글자(안 고친 값은 원래 값 그대로 저장)
  late DateTime _at;
  String? _weightErr, _fatErr, _muscleErr, _needOne;

  /// v2.0 "더 보기" 확장 항목(body-composition.md §4.2).
  final Map<BodyField, TextEditingController> _ext = {};
  final Map<BodyField, String> _ext0 = {};
  final Map<BodyField, String> _extErr = {};
  bool _moreOpen = false;

  @override
  void initState() {
    super.initState();
    const unit = WeightUnit.KG; // 체중·근육량은 kg 고정
    final m = widget.existing;
    String f(double? v, {bool unitConv = false}) =>
        v == null ? '' : (unitConv ? Units.format(v, unit, withUnit: false) : _trim(v));
    _w0 = f(m?.weightKg, unitConv: true);
    _f0 = f(m?.bodyFatPct);
    _m0 = f(m?.skeletalMuscleKg, unitConv: true);
    _weight = TextEditingController(text: _w0);
    _fat = TextEditingController(text: _f0);
    _muscle = TextEditingController(text: _m0);
    _at = (m?.measuredAt ?? ref.read(clockProvider)()).toLocal();
    for (final f in BodyField.extended) {
      final v = m == null ? null : f.of(m);
      final t = v == null ? '' : _trim(v);
      _ext0[f] = t;
      _ext[f] = TextEditingController(text: t);
      if (t.isNotEmpty) _moreOpen = true;
    }
  }

  static String _trim(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void dispose() {
    _weight.dispose();
    _fat.dispose();
    _muscle.dispose();
    for (final c in _ext.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = ref.read(clockProvider)().toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final cur = DateTime(_at.year, _at.month, _at.day);
    final d = await showDatePicker(
      context: context,
      initialDate: cur.isAfter(today) ? today : cur,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    if (d == null || !mounted) return;
    setState(() => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute, _at.second));
  }

  /// 칸 하나를 읽는다. 비었으면 (null, ok). 범위 밖이면 (null, 오류). [orig]는 안 고쳤을 때 쓸 원래 값.
  ({double? v, bool bad}) _read(TextEditingController c, String initial, double? orig, double Function(double) conv) {
    final t = c.text.trim();
    if (t.isEmpty) return (v: null, bad: false);
    if (t == initial && orig != null) return (v: orig, bad: false);
    final x = double.tryParse(t.replaceAll(',', '.'));
    return x == null ? (v: null, bad: true) : (v: conv(x), bad: false);
  }

  Future<bool?> _submit() async {
    final l = AppLocalizations.of(context);
    const unit = WeightUnit.KG; // 체중·근육량은 kg 고정
    final u = unit == WeightUnit.KG ? 'kg' : 'lb';
    final old = widget.existing;
    double toKg(double x) => Units.fromDisplay(x, unit);
    final w = _read(_weight, _w0, old?.weightKg, toKg);
    final f = _read(_fat, _f0, old?.bodyFatPct, (x) => x);
    final m = _read(_muscle, _m0, old?.skeletalMuscleKg, toKg);

    bool out(({double? v, bool bad}) r, double lo, double hi) => r.bad || (r.v != null && (r.v! < lo || r.v! > hi));
    final wBad = out(w, bodyWeightMinKg, bodyWeightMaxKg);
    final fBad = out(f, bodyFatMinPct, bodyFatMaxPct);
    final mBad = out(m, skeletalMuscleMinKg, skeletalMuscleMaxKg);
    String disp(double kg) => Units.format(kg, unit, withUnit: false);
    // 확장 항목: 비면 없음, 안 고쳤으면 원래 값, 범위 밖·숫자 아님이면 오류.
    final extVals = <BodyField, double>{};
    final extErr = <BodyField, String>{};
    for (final fld in BodyField.extended) {
      final t = _ext[fld]!.text.trim();
      if (t.isEmpty) continue;
      final orig = old == null ? null : fld.of(old);
      if (t == _ext0[fld] && orig != null) {
        extVals[fld] = orig;
        continue;
      }
      final x = double.tryParse(t.replaceAll(',', '.'));
      if (x == null || !fld.inRange(x) || (fld.isInt && x != x.roundToDouble())) {
        extErr[fld] = l.bodyInvalid(_trim(fld.min), _trim(fld.max), bodyFieldUnit(fld));
      } else {
        extVals[fld] = x;
      }
    }
    // 뼈 무게는 입력 칸이 없다(Health Connect 에서만 들어옴): 고치는 기록이면 값을 지키고 "하나 이상" 판단에도 넣는다.
    final bone = old?.boneMassKg;
    final none = w.v == null &&
        f.v == null &&
        m.v == null &&
        extVals.isEmpty &&
        extErr.isEmpty &&
        bone == null &&
        !wBad &&
        !fBad &&
        !mBad;
    setState(() {
      _extErr
        ..clear()
        ..addAll(extErr);
      if (extErr.isNotEmpty) _moreOpen = true;
      _weightErr = wBad ? l.bodyInvalid(disp(bodyWeightMinKg), disp(bodyWeightMaxKg), u) : null;
      _fatErr = fBad ? l.bodyInvalid(_trim(bodyFatMinPct), _trim(bodyFatMaxPct), '%') : null;
      _muscleErr = mBad ? l.bodyInvalid(disp(skeletalMuscleMinKg), disp(skeletalMuscleMaxKg), u) : null;
      _needOne = none ? l.bodyNeedOne : null;
    });
    if (wBad || fBad || mBad || extErr.isNotEmpty || none) return null;

    // 새 기록이면 직전 값과 20% 넘게 다른 칸이 있는지 확인한다.
    if (old == null) {
      final list = await ref.read(bodyRepositoryProvider).watchMeasurements().first;
      double? prev(double? Function(BodyMeasurement) pick) {
        for (final x in list) {
          final v = pick(x);
          if (v != null) return v;
        }
        return null;
      }

      final checks = <({String label, double v, double? prev, String Function(double) fmt})>[
        if (w.v != null)
          (label: l.meBodyCellWeight, v: w.v!, prev: prev((x) => x.weightKg), fmt: (k) => Units.format(k, unit)),
        if (f.v != null) (label: l.bodyMetricFat, v: f.v!, prev: prev((x) => x.bodyFatPct), fmt: (p) => '${_trim(p)}%'),
        if (m.v != null)
          (label: l.bodyMetricMuscle, v: m.v!, prev: prev((x) => x.skeletalMuscleKg), fmt: (k) => Units.format(k, unit)),
      ];
      for (final c in checks) {
        if (!bodyJumped(c.v, c.prev)) continue;
        if (!mounted) return null;
        final ok = await confirmAction(
          context,
          title: l.bodyJumpTitle(c.label, c.fmt(c.prev!)),
          body: l.bodyJumpBody(c.fmt(c.v)),
          action: l.bodyJumpAction,
          confirmKey: const Key('body-jump-ok'),
        );
        if (!ok) return null;
      }
    }

    await ref
        .read(bodyRepositoryProvider)
        .add(
          BodyMeasurement(
            id: old?.id ?? newId(),
            measuredAt: old != null && _at == old.measuredAt.toLocal() ? old.measuredAt : _at.toUtc(),
            weightKg: w.v,
            bodyFatPct: f.v,
            skeletalMuscleKg: m.v,
            bodyFatMassKg: extVals[BodyField.bodyFatMass],
            leanBodyMassKg: extVals[BodyField.leanBodyMass],
            totalBodyWaterKg: extVals[BodyField.totalBodyWater],
            proteinKg: extVals[BodyField.protein],
            mineralKg: extVals[BodyField.mineral],
            boneMassKg: bone,
            visceralFatLevel: extVals[BodyField.visceralFat]?.round(),
            bmrKcal: extVals[BodyField.bmr]?.round(),
            inbodyScore: extVals[BodyField.inbodyScore]?.round(),
            externalKey: old?.externalKey,
            source: old?.source ?? MeasurementSource.MANUAL,
            importBatchId: old?.importBatchId,
          ),
        );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    const unit = WeightUnit.KG; // 체중·근육량은 kg 고정
    final u = unit == WeightUnit.KG ? 'kg' : 'lb';
    final dateText = DateFormat.yMd(Localizations.localeOf(context).toString()).format(_at);
    final formatters = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    const kb = TextInputType.numberWithOptions(decimal: true);
    final editing = widget.existing != null;
    return FormSheet<bool>(
      title: editing ? l.bodyEditTitle : l.bodySheetTitle,
      submitLabel: l.commonSave,
      submitKey: const Key('body-edit-save'),
      onSubmit: _submit,
      children: [
        if (!editing) Text(l.bodySheetHint),
        TextField(
          key: const Key('body-edit-weight'),
          controller: _weight,
          autofocus: true,
          keyboardType: kb,
          inputFormatters: formatters,
          decoration: InputDecoration(
            labelText: l.bodyWeightLabel(u),
            suffixText: u,
            errorText: _weightErr ?? _needOne,
            errorMaxLines: 2,
          ),
        ),
        TextField(
          key: const Key('body-edit-fat'),
          controller: _fat,
          keyboardType: kb,
          inputFormatters: formatters,
          decoration: InputDecoration(labelText: l.bodyFatLabel, suffixText: '%', errorText: _fatErr, errorMaxLines: 2),
        ),
        TextField(
          key: const Key('body-edit-muscle'),
          controller: _muscle,
          keyboardType: kb,
          inputFormatters: formatters,
          decoration: InputDecoration(
            labelText: l.bodyMuscleLabel(u),
            suffixText: u,
            errorText: _muscleErr,
            errorMaxLines: 2,
          ),
        ),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: Key('body-more-${_moreOpen ? 'open' : 'closed'}'),
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: _moreOpen,
            title: Text(l.bodyMoreTitle),
            children: [
              for (final fld in BodyField.extended)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    key: Key('body-edit-${fld.key}'),
                    controller: _ext[fld],
                    keyboardType: kb,
                    inputFormatters: formatters,
                    decoration: InputDecoration(
                      labelText: bodyFieldLabel(l, fld),
                      suffixText: bodyFieldUnit(fld),
                      errorText: _extErr[fld],
                      errorMaxLines: 2,
                    ),
                  ),
                ),
            ],
          ),
        ),
        ListTile(
          key: const Key('body-edit-date'),
          contentPadding: EdgeInsets.zero,
          title: Text(l.bodyMeasuredAt),
          subtitle: Text(dateText),
          trailing: const Icon(Icons.calendar_today_outlined),
          onTap: _pickDate,
        ),
      ],
    );
  }
}
