// EXR-3 운동 장소 추가·수정 전체 시트: 이름, 기구 칩, 빈 봉 무게, 원판 쌍 수 스텝퍼, 덤벨 목록.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart';
import '../../core/api/place_dto.dart';
import '../../core/ids.dart';
import '../../core/ui/form_sheet.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import 'locations_labels.dart';
import 'locations_logic.dart';

/// 시트에서 고를 수 있는 원판(kg). 장소에 이미 있는 다른 값은 목록에 더한다.
const standardPlateKgs = <double>[25, 20, 15, 10, 5, 2.5, 1.25, 0.5];

const maxPairsPerPlate = 20;

/// 덤벨 입력 문구("2, 4, 6.5")를 kg 목록으로. 잘못된 값이 하나라도 있으면 null. 중복은 합치고 오름차순.
List<double>? parseDumbbells(String text) {
  final parts = text.split(RegExp(r'[,\s]+')).where((e) => e.isNotEmpty);
  final out = <double>{};
  for (final p in parts) {
    final v = double.tryParse(p.replaceAll(',', '.'));
    if (v == null || v <= 0 || v > 200) return null;
    out.add((v * 100).round() / 100);
  }
  if (out.length > 60) return null;
  return out.toList()..sort();
}

/// 주소를 고쳤을 때만 보낼 place. 안 고쳤으면 null(PUT에 place를 싣지 않아 서버가 그대로 둔다).
/// 주소를 비우면 주소만 빠진 place(다른 위치 정보가 없으면 빈 맵 = 지우기). 주소가 원래 없었으면 비워도 null.
Map<String, Object?>? placeForAddressEdit(GymLocation existing, String newAddress) {
  final address = newAddress.trim();
  if (address == (existing.address ?? '')) return null;
  final place = existing.placeJson();
  if (address.isEmpty) {
    place.remove('address');
  } else {
    place['address'] = address;
  }
  return place;
}

String? _blankToNull(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();

String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// 저장하면 저장된 장소를, 취소하면 null을 돌려준다.
/// [prefill]: 지도에서 고른 장소. 새 장소 시트의 이름·주소를 채우고, 저장하면 place(좌표·provider·placeId)도 함께 보낸다.
Future<GymLocation?> showLocationSheet(BuildContext context, {GymLocation? editing, PlaceResult? prefill}) =>
    showFormSheet<GymLocation>(context, builder: (_) => LocationSheet(editing: editing, prefill: prefill));

class LocationSheet extends ConsumerStatefulWidget {
  const LocationSheet({super.key, this.editing, this.prefill});
  final GymLocation? editing;
  final PlaceResult? prefill;

  @override
  ConsumerState<LocationSheet> createState() => _LocationSheetState();
}

class _LocationSheetState extends ConsumerState<LocationSheet> {
  late final _name = TextEditingController(text: widget.editing?.name ?? _prefillName(widget.prefill));
  late final _address = TextEditingController(text: widget.editing?.address ?? widget.prefill?.address ?? '');
  late final _bar = TextEditingController(text: _num(widget.editing?.barKg ?? 20));
  late final _dumbbells = TextEditingController(text: (widget.editing?.dumbbells ?? const []).map(_num).join(', '));
  late final Set<String> _equipment = {...?widget.editing?.equipment};
  late final Map<double, int> _pairs = {
    for (final p in widget.editing?.plates ?? const <PlateStock>[]) p.kg: p.pairs,
  };
  late bool _default = widget.editing?.isDefault ?? false;
  bool _showError = false;

  late final List<double> _plateKinds = ({...standardPlateKgs, ..._pairs.keys}.toList()..sort((a, b) => b.compareTo(a)));

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _bar.dispose();
    _dumbbells.dispose();
    super.dispose();
  }

  /// 이름 입력칸은 40자까지라 긴 상호는 잘라 넣는다.
  static String _prefillName(PlaceResult? p) {
    final n = p?.name.trim() ?? '';
    return n.length > 40 ? n.substring(0, 40) : n;
  }

  bool get _nameOk {
    final n = _name.text.trim();
    return n.isNotEmpty && n.length <= 40;
  }

  double? get _barKg {
    final v = double.tryParse(_bar.text.trim().replaceAll(',', '.'));
    return v != null && v >= 0 && v <= 100 ? v : null;
  }

  List<double>? get _dumbbellList => parseDumbbells(_dumbbells.text);

  Future<GymLocation?> _submit() async {
    final bar = _barKg;
    final db = _dumbbellList;
    if (!_nameOk || bar == null || db == null) {
      setState(() => _showError = true);
      return null;
    }
    final repo = ref.read(locationRepositoryProvider);
    final existing = widget.editing;
    final first = existing == null && (ref.read(locationsProvider).value ?? const []).isEmpty;
    final address = _address.text.trim();
    final equipment = [
      for (final c in equipmentCodes)
        if (_equipment.contains(c)) c,
    ];
    final plates = [
      for (final k in _plateKinds)
        if ((_pairs[k] ?? 0) > 0) PlateStock(kg: k, pairs: _pairs[k]!),
    ];
    final GymLocation saved;
    if (existing == null) {
      saved = await repo.create(GymLocation(
        id: newId(),
        name: _name.text.trim(),
        isDefault: _default || first,
        barKg: bar,
        plates: plates,
        dumbbells: db,
        equipment: equipment,
        address: address.isEmpty ? null : address,
        lat: widget.prefill?.lat,
        lng: widget.prefill?.lng,
        placeProvider: widget.prefill == null ? null : (widget.prefill!.provider ?? 'KAKAO'),
        placeId: _blankToNull(widget.prefill?.placeId),
      ));
    } else {
      saved = await repo.update(
        existing.copyWith(
          name: _name.text.trim(),
          isDefault: _default,
          barKg: bar,
          plates: plates,
          dumbbells: db,
          equipment: equipment,
        ),
        place: placeForAddressEdit(existing, address),
      );
    }
    ref.invalidate(locationsProvider);
    return saved;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final label = Theme.of(context).textTheme.labelLarge;
    return FormSheet<GymLocation>(
      title: widget.editing == null ? l.locSheetAddTitle : l.locSheetEditTitle,
      submitLabel: widget.editing == null ? l.commonAdd : l.commonSave,
      submitKey: const Key('location-save'),
      onSubmit: _submit,
      children: [
        TextField(
          key: const Key('location-name'),
          controller: _name,
          maxLength: 40,
          decoration: InputDecoration(
            labelText: l.locName,
            hintText: l.locNameHint,
            errorText: _showError && !_nameOk ? l.locNameInvalid : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        TextField(
          key: const Key('location-address'),
          controller: _address,
          maxLength: 200,
          decoration: InputDecoration(labelText: l.locAddress, hintText: l.locAddressHint),
        ),
        SwitchListTile(
          key: const Key('location-default'),
          contentPadding: EdgeInsets.zero,
          title: Text(l.locDefault),
          value: _default,
          onChanged: (v) => setState(() => _default = v),
        ),
        Text(l.locEquipment, style: label),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final c in equipmentCodes)
              FilterChip(
                key: Key('location-equip-$c'),
                label: Text(equipmentLabel(l, c)),
                selected: _equipment.contains(c),
                onSelected: (v) => setState(() => v ? _equipment.add(c) : _equipment.remove(c)),
              ),
          ],
        ),
        Text(l.locEquipmentHelp, style: Theme.of(context).textTheme.bodySmall),
        TextField(
          key: const Key('location-bar'),
          controller: _bar,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: l.locBarKg,
            suffixText: 'kg',
            errorText: _showError && _barKg == null ? l.locBarInvalid : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        Text(l.locPlates, style: label),
        Text(l.locPlatesHelp, style: Theme.of(context).textTheme.bodySmall),
        for (final k in _plateKinds) _plateRow(l, k),
        TextField(
          key: const Key('location-dumbbells'),
          controller: _dumbbells,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: l.locDumbbells,
            helperText: l.locDumbbellsHelp,
            helperMaxLines: 2,
            errorText: _showError && _dumbbellList == null ? l.locDumbbellsInvalid : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }

  Widget _plateRow(AppLocalizations l, double kg) {
    final n = _pairs[kg] ?? 0;
    final id = _num(kg);
    return Row(
      key: Key('location-plate-$id'),
      children: [
        Expanded(child: Text('$id kg', style: Theme.of(context).textTheme.bodyLarge)),
        IconButton(
          key: Key('location-plate-$id-minus'),
          tooltip: l.qaStepDecrease,
          onPressed: n <= 0 ? null : () => setState(() => _pairs[kg] = n - 1),
          icon: const Icon(Icons.remove_circle_outline),
        ),
        SizedBox(
          width: 72,
          child: Text(
            l.locPairs(n),
            key: Key('location-plate-$id-count'),
            textAlign: TextAlign.center,
          ),
        ),
        IconButton(
          key: Key('location-plate-$id-plus'),
          tooltip: l.qaStepIncrease,
          onPressed: n >= maxPairsPerPlate ? null : () => setState(() => _pairs[kg] = n + 1),
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    );
  }
}
