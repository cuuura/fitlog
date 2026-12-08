// 첫 설정 화면(body-strength.md §6): 키·체중·3대 1RM(실측)을 선택 입력. 건너뛰기 가능, 계정마다 한 번.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart' show OneRmMeasurement;
import '../../core/auth/auth_controller.dart';
import '../../core/auth/first_setup.dart';
import '../../core/big3.dart';
import '../../core/clock.dart';
import '../../core/ids.dart';
import '../../core/one_rm_calc.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/ui/bottom_action_bar.dart';
import '../../core/ui/unsaved_guard.dart';
import '../../core/units.dart';
import '../../data/providers.dart';
import '../../l10n/gen/app_localizations.dart';
import '../web/web_mode.dart';

String firstSetupUserId(WidgetRef ref) => ref.read(authControllerProvider.notifier).me?.id ?? 'anon';

class FirstSetupPage extends ConsumerStatefulWidget {
  const FirstSetupPage({super.key});

  @override
  ConsumerState<FirstSetupPage> createState() => _FirstSetupPageState();
}

class _FirstSetupPageState extends ConsumerState<FirstSetupPage> {
  final _height = TextEditingController();
  final _weight = TextEditingController();
  final _lifts = [for (final _ in big3Lifts) TextEditingController()];
  Sex? _sex;
  bool _busy = false;
  bool _invalid = false;
  bool _failed = false;

  late final String _userId = firstSetupUserId(ref);

  bool get _dirty => _height.text.isNotEmpty || _weight.text.isNotEmpty || _sex != null || _lifts.any((c) => c.text.isNotEmpty);

  @override
  void dispose() {
    _height.dispose();
    _weight.dispose();
    for (final c in _lifts) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _finish() async {
    await markFirstSetupSeen(_userId);
    if (mounted) context.pop();
  }

  double? _num(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

  Future<void> _save() async {
    // 값 읽기: 빈 칸은 건너뛰고, 있는데 범위 밖이면 저장하지 않는다.
    final h = _num(_height);
    final w = _num(_weight) == null ? null : Units.fromDisplay(_num(_weight)!, WeightUnit.KG);
    final ones = [
      for (var i = 0; i < 3; i++)
        _num(_lifts[i]) == null ? null : Units.fromDisplay(_num(_lifts[i])!, ref.read(exerciseUnitProvider(big3Lifts[i].id)))
    ];
    bool bad(TextEditingController c, double? v, double lo, double hi) => c.text.trim().isNotEmpty && (v == null || v < lo || v > hi);
    final invalid =
        bad(_height, h, 50, 260) ||
        bad(_weight, w, bodyWeightMinKg, bodyWeightMaxKg) ||
        [for (var i = 0; i < 3; i++) bad(_lifts[i], ones[i], oneRmMinKg, oneRmMaxKg)].any((b) => b);
    if (invalid) {
      setState(() => _invalid = true);
      return;
    }
    setState(() {
      _invalid = false;
      _failed = false;
      _busy = true;
    });
    try {
      final now = ref.read(clockProvider)();
      final cur = ref.read(settingsProvider);
      if (h != null || _sex != null) {
        await ref.read(settingsProvider.notifier).update(
          cur.copyWith(heightCm: h == null ? null : () => h, sex: _sex == null ? null : () => _sex),
        );
      }
      if (w != null) {
        await ref.read(bodyRepositoryProvider).add(BodyMeasurement(id: newId(), measuredAt: now, weightKg: w));
      }
      for (var i = 0; i < 3; i++) {
        final kg = ones[i];
        if (kg != null) {
          await ref
              .read(recordsRepositoryProvider)
              .addOneRm(big3Lifts[i].id, OneRmMeasurement(id: newId(), weightKg: kg, measuredAt: now));
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
      return;
    }
    await _finish();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final formatters = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    const kb = TextInputType.numberWithOptions(decimal: true);
    Widget field(String key, TextEditingController c, String label) => TextField(
      key: Key(key),
      controller: c,
      keyboardType: kb,
      inputFormatters: formatters,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(labelText: label),
    );
    final wide = useWideWeb(context, ref);
    final error = _invalid ? l.firstSetupInvalid : (_failed ? l.commonError : null);
    final skip = TextButton(key: const Key('first-setup-skip'), onPressed: _busy ? null : _finish, child: Text(l.firstSetupSkip));
    final save = FilledButton(
      key: const Key('first-setup-save'),
      onPressed: _busy ? null : (_dirty ? _save : _finish),
      child: Text(l.firstSetupSave),
    );
    final sexChips = Wrap(
      spacing: 8,
      children: [
        for (final (v, label) in <(Sex?, String)>[
          (null, l.profileSexUnset),
          (Sex.MALE, l.profileSexMale),
          (Sex.FEMALE, l.profileSexFemale),
        ])
          ChoiceChip(
            key: Key('first-setup-sex-${v?.name ?? 'none'}'),
            label: Text(label),
            selected: _sex == v,
            onSelected: (_) => setState(() => _sex = v),
          ),
      ],
    );
    String liftLabel(int i) =>
        '${big3Lifts[i].shortName(l)} (${ref.watch(exerciseUnitProvider(big3Lifts[i].id)) == WeightUnit.KG ? 'kg' : 'lb'})';
    if (wide) {
      final textTheme = Theme.of(context).textTheme;
      return UnsavedGuard(
        dirty: _dirty && !_busy,
        child: Scaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Card(
                  key: const Key('first-setup-card'),
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(l.firstSetupTitle, style: textTheme.titleLarge)),
                            skip,
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(l.firstSetupIntro),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(child: field('first-setup-height', _height, l.firstSetupHeight)),
                            const SizedBox(width: 12),
                            Expanded(child: field('first-setup-weight', _weight, l.firstSetupWeight('kg'))),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Align(alignment: Alignment.centerLeft, child: sexChips),
                        const SizedBox(height: 24),
                        Text(l.firstSetupOneRmTitle, style: textTheme.titleSmall),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            for (var i = 0; i < 3; i++) ...[
                              if (i > 0) const SizedBox(width: 12),
                              Expanded(child: field('first-setup-${big3Lifts[i].key}', _lifts[i], liftLabel(i))),
                            ],
                          ],
                        ),
                        if (error != null) ...[
                          const SizedBox(height: 12),
                          Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                        ],
                        const SizedBox(height: 24),
                        Align(alignment: Alignment.centerRight, child: save),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return UnsavedGuard(
      dirty: _dirty && !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.firstSetupTitle),
          automaticallyImplyLeading: false,
          actions: [
            TextButton(
              key: const Key('first-setup-skip'),
              onPressed: _busy ? null : _finish,
              child: Text(l.firstSetupSkip),
            ),
          ],
        ),
        bottomNavigationBar: BottomActionBar(
          error: _invalid ? l.firstSetupInvalid : (_failed ? l.commonError : null),
          child: FilledButton(
            key: const Key('first-setup-save'),
            onPressed: _busy ? null : (_dirty ? _save : _finish),
            child: Text(l.firstSetupSave),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(l.firstSetupIntro),
            const SizedBox(height: 16),
            field('first-setup-height', _height, l.firstSetupHeight),
            const SizedBox(height: 12),
            field('first-setup-weight', _weight, l.firstSetupWeight('kg')),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final (v, label) in <(Sex?, String)>[
                  (null, l.profileSexUnset),
                  (Sex.MALE, l.profileSexMale),
                  (Sex.FEMALE, l.profileSexFemale),
                ])
                  ChoiceChip(
                    key: Key('first-setup-sex-${v?.name ?? 'none'}'),
                    label: Text(label),
                    selected: _sex == v,
                    onSelected: (_) => setState(() => _sex = v),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Text(l.firstSetupOneRmTitle, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            for (var i = 0; i < 3; i++) ...[
              field('first-setup-${big3Lifts[i].key}', _lifts[i], '${big3Lifts[i].shortName(l)} (${ref.watch(exerciseUnitProvider(big3Lifts[i].id)) == WeightUnit.KG ? 'kg' : 'lb'})'),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}
