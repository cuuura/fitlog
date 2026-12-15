import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/analysis_dto.dart' show equipmentCodes;
import '../../core/api/dto.dart';
import '../../core/ids.dart';
import '../../core/ui/confirm.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/ui/row_menu.dart';
import '../../core/ui/weight_meaning.dart';
import '../../l10n/gen/app_localizations.dart';
import '../web/web_mode.dart';
import '../locations/at_location_badge.dart';
import '../locations/locations_labels.dart';
import '../locations/locations_logic.dart';
import 'exercise_controller.dart';
import '../exercise_merge/exercise_merge_page.dart';
import 'exercise_labels.dart';
import '../session/accessory_suggest.dart' show pickerRecommendationsProvider;

class ExercisePickerPage extends ConsumerStatefulWidget {
  const ExercisePickerPage({super.key, this.recommend = false});

  /// 진행 중 운동에 종목을 추가하려고 열었을 때: 추천 종목을 표시하고 먼저 보여 준다.
  final bool recommend;

  @override
  ConsumerState<ExercisePickerPage> createState() => _ExercisePickerPageState();
}

class _ExercisePickerPageState extends ConsumerState<ExercisePickerPage> {
  String _query = '';
  Muscle? _muscle;
  ExerciseType? _type;

  /// '이 장소에서 가능한 것만'. 현재 장소가 있으면 기본 켬.
  bool _atLocation = true;

  /// 추천 종목을 목록 맨 위로.
  bool _recFirst = true;
  List<Exercise> _items = const [];
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final my = ++_seq;
    final r = await ref
        .read(exerciseControllerProvider)
        .search(query: _query, muscle: _muscle, type: _type);
    if (mounted && my == _seq) setState(() => _items = r);
  }

  Future<void> _openForm({Exercise? editing}) async {
    final id = await showFormSheet<String>(
      context,
      builder: (_) => _CustomExerciseSheet(editing: editing),
    );
    if (id == null || !mounted) return;
    if (editing == null) context.pop(id);
  }

  Future<void> _delete(Exercise e) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await confirmAction(
      context,
      title: l.exerciseDeleteConfirm(exerciseDisplayName(context, e)),
      body: l.exerciseDeleteBody,
      action: l.commonDelete,
      destructive: true,
      confirmKey: const Key('custom-delete-confirm'),
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(exerciseControllerProvider).deleteCustom(e.id);
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.commonError)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    ref.listen(allExercisesProvider, (_, _) => _reload());
    final location = ref.watch(currentLocationProvider);
    final filtered = _atLocation && location != null
        ? [
            for (final e in _items)
              if (exerciseAvailableAt(e, location)) e,
          ]
        : _items;
    final recIds = widget.recommend
        ? (ref.watch(pickerRecommendationsProvider).value ?? const <String>[])
        : const <String>[];
    final recSet = recIds.toSet();
    final hasRec = filtered.any((e) => recSet.contains(e.id));
    final shown = hasRec && _recFirst
        ? [
            ...[for (final e in filtered) if (recSet.contains(e.id)) e]
              ..sort((a, b) => recIds.indexOf(a.id).compareTo(recIds.indexOf(b.id))),
            for (final e in filtered)
              if (!recSet.contains(e.id)) e,
          ]
        : filtered;

    final wide = useWideWeb(context, ref);
    final search = TextField(
      key: const Key('exercise-search'),
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        hintText: l.exerciseSearchHint,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onChanged: (v) {
        _query = v;
        _reload();
      },
    );
    final muscleDd = DropdownButton<Muscle?>(
      key: const Key('filter-muscle'),
      isExpanded: true,
      value: _muscle,
      items: [
        DropdownMenuItem(value: null, child: Text(l.exerciseAllMuscles)),
        for (final m in Muscle.values)
          DropdownMenuItem(value: m, child: Text(muscleLabel(l, m))),
      ],
      onChanged: (m) {
        _muscle = m;
        _reload();
        setState(() {});
      },
    );
    final typeDd = DropdownButton<ExerciseType?>(
      key: const Key('filter-type'),
      isExpanded: true,
      value: _type,
      items: [
        DropdownMenuItem(value: null, child: Text(l.exerciseAllTypes)),
        for (final t in loggableExerciseTypes)
          DropdownMenuItem(value: t, child: Text(typeLabel(l, t))),
      ],
      onChanged: (t) {
        _type = t;
        _reload();
        setState(() {});
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l.exercisePickerTitle),
        actions: [
          IconButton(
            key: const Key('add-custom'),
            tooltip: l.exerciseAddCustom,
            icon: const Icon(Icons.add),
            onPressed: () => _openForm(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (wide)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  Expanded(child: search),
                  const SizedBox(width: 12),
                  SizedBox(width: 180, child: muscleDd),
                  const SizedBox(width: 12),
                  SizedBox(width: 180, child: typeDd),
                ],
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: search,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(child: muscleDd),
                  const SizedBox(width: 12),
                  Expanded(child: typeDd),
                ],
              ),
            ),
          ],
          if (location != null || hasRec)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (hasRec)
                      FilterChip(
                        key: const Key('filter-recommended'),
                        label: Text(l.pickRecommendedFirst),
                        selected: _recFirst,
                        onSelected: (v) => setState(() => _recFirst = v),
                      ),
                    if (location != null)
                      FilterChip(
                        key: const Key('filter-location'),
                        label: Text(l.exerciseAtLocationOnly(location.name)),
                        selected: _atLocation,
                        onSelected: (v) => setState(() => _atLocation = v),
                      ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: shown.isEmpty
                ? Center(child: Text(l.exerciseEmpty))
                : ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final e = shown[i];
                      return ListTile(
                        key: Key('exercise-${e.id}'),
                        title: Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(exerciseDisplayName(context, e)),
                            if (recSet.contains(e.id))
                              Container(
                                key: Key('rec-badge-${e.id}'),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  l.pickRecommendedBadge,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            AtLocationBadge(
                              atLocation: atLocationOf(e, location),
                              idKey: e.id,
                            ),
                          ],
                        ),
                        subtitle: Text(
                          '${typeLabel(l, e.type)} · ${muscleLabel(l, e.primaryMuscle)}',
                        ),
                        trailing: e.builtIn
                            ? null
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Chip(label: Text(l.exerciseCustomBadge)),
                                  RowMenu<String>(
                                    key: Key('exercise-menu-${e.id}'),
                                    items: [
                                      RowMenuItem(
                                        value: 'edit',
                                        label: l.commonEdit,
                                        key: const Key('custom-edit'),
                                      ),
                                      RowMenuItem(
                                        value: 'merge',
                                        label: l.mergeAction,
                                        key: const Key('custom-merge'),
                                      ),
                                      RowMenuItem(
                                        value: 'delete',
                                        label: l.commonDelete,
                                        destructive: true,
                                        key: const Key('custom-delete'),
                                      ),
                                    ],
                                    onSelected: (v) => switch (v) {
                                      'edit' => _openForm(editing: e),
                                      // 선택 화면은 루트 경로라 합치기 화면(셸 경로)도 루트에 직접 올린다.
                                      'merge' =>
                                        Navigator.of(
                                          context,
                                          rootNavigator: true,
                                        ).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) =>
                                                ExerciseMergePage(fromId: e.id),
                                          ),
                                        ),
                                      _ => _delete(e),
                                    },
                                  ),
                                ],
                              ),
                        onTap: () => context.pop(e.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 내 종목 추가/수정 시트(EXR-2). 저장은 시트 안에서 하고, 닫힐 때 종목 id를 돌려준다.
class _CustomExerciseSheet extends ConsumerStatefulWidget {
  const _CustomExerciseSheet({this.editing});
  final Exercise? editing;

  @override
  ConsumerState<_CustomExerciseSheet> createState() =>
      _CustomExerciseSheetState();
}

class _CustomExerciseSheetState extends ConsumerState<_CustomExerciseSheet> {
  late final _nameKo = TextEditingController(
    text: widget.editing?.nameKo ?? '',
  );
  late final _nameEn = TextEditingController(
    text: widget.editing?.nameEn ?? '',
  );
  late ExerciseType _type = widget.editing?.type ?? ExerciseType.BARBELL;
  late Muscle _primary = widget.editing?.primaryMuscle ?? Muscle.CHEST;
  late final Set<Muscle> _secondary = {...?widget.editing?.secondaryMuscles};
  late final Set<String> _equipment = {...?widget.editing?.equipment};
  late WeightMeaning? _meaning = widget.editing?.weightMeaning;
  bool _showError = false;

  @override
  void dispose() {
    _nameKo.dispose();
    _nameEn.dispose();
    super.dispose();
  }

  bool get _nameOk {
    final n = _nameKo.text.trim();
    return n.isNotEmpty && n.length <= 60;
  }

  Future<String?> _submit() async {
    if (!_nameOk || _nameEn.text.trim().length > 60) {
      setState(() => _showError = true);
      return null;
    }
    final en = _nameEn.text.trim();
    final input = ExerciseInput(
      id: widget.editing?.id ?? newId(),
      nameKo: _nameKo.text.trim(),
      nameEn: en.isEmpty ? null : en,
      type: _type,
      primaryMuscle: _primary,
      secondaryMuscles: _secondary.where((m) => m != _primary).toList(),
      equipment: [
        for (final c in equipmentCodes)
          if (_equipment.contains(c)) c,
      ],
      weightMeaning: _meaning,
    );
    final ctrl = ref.read(exerciseControllerProvider);
    if (widget.editing == null) {
      final e = await ctrl.createCustom(input);
      return e.id;
    }
    await ctrl.updateCustom(input);
    return input.id;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final label = Theme.of(context).textTheme.labelLarge;
    return FormSheet<String>(
      title: widget.editing == null
          ? l.exerciseAddCustom
          : l.exerciseEditCustom,
      submitLabel: widget.editing == null ? l.commonAdd : l.commonSave,
      submitKey: const Key('custom-save'),
      onSubmit: _submit,
      children: [
        TextField(
          key: const Key('custom-name-ko'),
          controller: _nameKo,
          maxLength: 60,
          decoration: InputDecoration(
            labelText: l.exerciseNameKo,
            errorText: _showError && !_nameOk ? l.exerciseNameInvalid : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        TextField(
          key: const Key('custom-name-en'),
          controller: _nameEn,
          maxLength: 60,
          decoration: InputDecoration(labelText: l.exerciseNameEn),
        ),
        Text(l.exerciseTypeLabel, style: label),
        Wrap(
          spacing: 8,
          children: [
            for (final t in loggableExerciseTypes)
              ChoiceChip(
                key: Key('custom-type-${t.name}'),
                label: Text(typeLabel(l, t)),
                selected: _type == t,
                onSelected: (_) => setState(() => _type = t),
              ),
          ],
        ),
        Text(l.exercisePrimaryMuscle, style: label),
        Wrap(
          spacing: 8,
          children: [
            for (final m in Muscle.values)
              ChoiceChip(
                key: Key('custom-primary-${m.name}'),
                label: Text(muscleLabel(l, m)),
                selected: _primary == m,
                onSelected: (_) => setState(() => _primary = m),
              ),
          ],
        ),
        Text(l.exerciseEquipment, style: label),
        Wrap(
          spacing: 8,
          children: [
            for (final c in equipmentCodes)
              FilterChip(
                key: Key('custom-equip-$c'),
                label: Text(equipmentLabel(l, c)),
                selected: _equipment.contains(c),
                onSelected: (v) => setState(
                  () => v ? _equipment.add(c) : _equipment.remove(c),
                ),
              ),
          ],
        ),
        Text(l.weightMeaningTitle, style: label),
        WeightMeaningChips(
          value: _meaning,
          onChanged: (m) => setState(() => _meaning = m),
        ),
        Text(l.exerciseSecondaryMuscles, style: label),
        Wrap(
          spacing: 8,
          children: [
            for (final m in Muscle.values.where((m) => m != _primary))
              FilterChip(
                key: Key('custom-secondary-${m.name}'),
                label: Text(muscleLabel(l, m)),
                selected: _secondary.contains(m),
                onSelected: (v) => setState(
                  () => v ? _secondary.add(m) : _secondary.remove(m),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
