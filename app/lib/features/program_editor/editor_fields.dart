// 편집기 입력 칸들. 값은 정의 Map의 한 칸에 바로 쓰고, 비우면 그 칸을 지운다(선택 필드).
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/units.dart';
import 'program_definition.dart';

/// 편집 중인 종목(lift)의 표시 단위를 아래 칸들에 알린다. 종목 밖(프로그램 전체 값)은 kg.
class EditorUnitScope extends InheritedWidget {
  const EditorUnitScope({super.key, required this.unit, required super.child});
  final WeightUnit unit;

  @override
  bool updateShouldNotify(EditorUnitScope old) => old.unit != unit;
}

/// 지금 칸의 무게 단위: 가까운 [EditorUnitScope]의 단위, 없으면 kg. 편집 중에는 바뀌지 않는다.
WeightUnit weightUnitOf(BuildContext context) =>
    context.getInheritedWidgetOfExactType<EditorUnitScope>()?.unit ?? WeightUnit.KG;

/// [liftKey] 종목이 운동 id를 가지면 그 운동의 단위, 아니면 kg.
WeightUnit liftUnitOf(BuildContext context, ProgramDef def, String liftKey) {
  final id = def.liftExerciseId(liftKey);
  if (id == null) return WeightUnit.KG;
  return ProviderScope.containerOf(context, listen: false).read(exerciseUnitProvider(id));
}

String fmtNum(num? v) {
  if (v == null) return '';
  final d = v.toDouble();
  if (d == d.roundToDouble()) return d.toInt().toString();
  return double.parse(d.toStringAsFixed(4)).toString();
}

/// 숫자 칸. [scale]이 100이면 화면은 퍼센트, 저장은 비율.
class MapNumField extends StatefulWidget {
  const MapNumField({
    super.key,
    required this.map,
    required this.field,
    required this.label,
    this.integer = false,
    this.scale = 1,
    this.programKg = false,
    this.suffix,
    this.helper,
    this.errorText,
    this.onChanged,
  });
  final Json map;
  final String field;
  final String label;
  final bool integer;
  final double scale;

  /// true 면 저장 값은 kg 이고 화면은 설정 단위(lb 는 [Units.lbFriendlyLb] 로 보여 줌, 입력은 [Units.fromDisplay]).
  final bool programKg;
  final String? suffix;
  final String? helper;
  final String? errorText;
  final VoidCallback? onChanged;

  @override
  State<MapNumField> createState() => _MapNumFieldState();
}

class _MapNumFieldState extends State<MapNumField> {
  late final TextEditingController _c;

  @override
  void initState() {
    super.initState();
    final v = widget.map[widget.field];
    _c = TextEditingController(text: v is num ? _shown(v) : '');
  }

  @override
  void didUpdateWidget(MapNumField old) {
    super.didUpdateWidget(old);
    // 같은 칸이 무게 ↔ 비율로 바뀌면(실패 방법 선택) 화면 값을 새 해석으로 다시 만든다.
    if (old.programKg != widget.programKg) {
      final v = widget.map[widget.field];
      _c.text = v is num ? _shown(v) : '';
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String _shown(num v) {
    if (!widget.programKg) return fmtNum(v * widget.scale);
    final d = Units.toProgramDisplay(v.toDouble(), weightUnitOf(context));
    return fmtNum(double.parse(d.toStringAsFixed(2)));
  }

  void _changed(String t) {
    final text = t.trim().replaceAll(',', '.');
    final parsed = double.tryParse(text);
    if (parsed == null) {
      widget.map.remove(widget.field);
    } else if (widget.programKg) {
      widget.map[widget.field] = Units.fromDisplay(parsed, weightUnitOf(context));
    } else if (widget.integer) {
      widget.map[widget.field] = parsed.round();
    } else {
      final v = parsed / widget.scale;
      widget.map[widget.field] = double.parse(v.toStringAsFixed(6));
    }
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _c,
      onChanged: _changed,
      keyboardType: TextInputType.numberWithOptions(decimal: !widget.integer, signed: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]'))],
      decoration: InputDecoration(
        isDense: true,
        labelText: widget.label,
        suffixText: widget.suffix,
        helperText: widget.helper,
        errorText: widget.errorText,
        errorMaxLines: 3,
        border: const OutlineInputBorder(),
      ),
    );
  }
}

class MapTextField extends StatefulWidget {
  const MapTextField({
    super.key,
    required this.map,
    required this.field,
    required this.label,
    this.maxLength,
    this.maxLines = 1,
    this.errorText,
    this.onChanged,
  });
  final Json map;
  final String field;
  final String label;
  final int? maxLength;
  final int? maxLines;
  final String? errorText;
  final VoidCallback? onChanged;

  @override
  State<MapTextField> createState() => _MapTextFieldState();
}

class _MapTextFieldState extends State<MapTextField> {
  late final TextEditingController _c;

  @override
  void initState() {
    super.initState();
    final v = widget.map[widget.field];
    _c = TextEditingController(text: v is String ? v : '');
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _c,
      maxLength: widget.maxLength,
      maxLines: widget.maxLines,
      onChanged: (t) {
        if (t.trim().isEmpty && widget.field != 'name') {
          widget.map.remove(widget.field);
        } else {
          widget.map[widget.field] = t;
        }
        widget.onChanged?.call();
      },
      decoration: InputDecoration(
        isDense: true,
        labelText: widget.label,
        errorText: widget.errorText,
        errorMaxLines: 3,
        border: const OutlineInputBorder(),
      ),
    );
  }
}

/// 켜기·끄기. 기본값과 같으면 그 칸을 지워 정의를 깔끔하게 둔다.
class MapSwitch extends StatelessWidget {
  const MapSwitch({
    super.key,
    required this.map,
    required this.field,
    required this.label,
    this.defaultValue = false,
    this.subtitle,
    required this.onChanged,
  });
  final Json map;
  final String field;
  final String label;
  final bool defaultValue;
  final String? subtitle;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final cur = map[field] is bool ? map[field] as bool : defaultValue;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: subtitle == null ? null : Text(subtitle!),
      value: cur,
      onChanged: (v) {
        if (v == defaultValue) {
          map.remove(field);
        } else {
          map[field] = v;
        }
        onChanged();
      },
    );
  }
}

/// 고르기 칸. [allowNone]이면 첫 항목이 "고르지 않음"이고 고르면 그 칸을 지운다.
class MapDropdown extends StatelessWidget {
  const MapDropdown({
    super.key,
    required this.map,
    required this.field,
    required this.label,
    required this.options,
    this.noneLabel,
    this.defaultValue,
    this.errorText,
    required this.onChanged,
  });
  final Json map;
  final String field;
  final String label;

  /// 값 → 화면 이름.
  final Map<String, String> options;
  final String? noneLabel;

  /// 칸이 없을 때 화면에 보여 줄 값(스키마 기본값).
  final String? defaultValue;
  final String? errorText;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final raw = map[field];
    final cur = raw is String && options.containsKey(raw) ? raw : (noneLabel == null ? defaultValue : null);
    return DropdownButtonFormField<String?>(
      key: ValueKey('$field-$cur'),
      initialValue: cur,
      isExpanded: true,
      decoration: InputDecoration(
        isDense: true,
        labelText: label,
        errorText: errorText,
        errorMaxLines: 3,
        border: const OutlineInputBorder(),
      ),
      items: [
        if (noneLabel != null) DropdownMenuItem<String?>(value: null, child: Text(noneLabel!)),
        for (final e in options.entries) DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
      ],
      onChanged: (v) {
        if (v == null) {
          map.remove(field);
        } else {
          map[field] = v;
        }
        onChanged();
      },
    );
  }
}
