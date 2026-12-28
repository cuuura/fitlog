// 다른 종목의 1RM에서 이 종목 1RM을 유추하는 바텀시트(계약 v1.2 start-weight-inference.md §4).
// 키: 후보 `infer-cand-<exerciseId>`, 비율 칸 `infer-ratio`, 빠른 선택 `infer-pct-<n>`, 미리 보기 `infer-preview`,
// 빈 목록 `infer-empty`, 다시 시도 `infer-retry`, 적용 `sheet-submit`.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../core/api/program_dto.dart';
import '../../core/theme.dart';
import '../../core/ui/form_sheet.dart';
import '../../core/units.dart';
import '../../domain/repositories.dart';
import '../../l10n/gen/app_localizations.dart';
import '../exercise_picker/exercise_labels.dart';

/// 시트에서 고른 결과. [oneRmKg]는 유추 1RM, 나머지는 근거 문구용.
typedef InferredOneRm = ({String baseName, double baseKg, int percent, double oneRmKg});

Future<InferredOneRm?> showInferSheet(
  BuildContext context, {
  required ProgramRepository repository,
  required Map<String, Exercise> exercises,
  required String exerciseId,
  required WeightUnit unit,
}) => showFormSheet<InferredOneRm>(
  context,
  builder: (_) => _InferSheet(repository: repository, exercises: exercises, exerciseId: exerciseId, unit: unit),
);

class _InferSheet extends StatefulWidget {
  const _InferSheet({required this.repository, required this.exercises, required this.exerciseId, required this.unit});

  final ProgramRepository repository;
  final Map<String, Exercise> exercises;
  final String exerciseId;
  final WeightUnit unit;

  @override
  State<_InferSheet> createState() => _InferSheetState();
}

class _InferSheetState extends State<_InferSheet> {
  static const _quick = [50, 60, 70, 80, 90, 100];

  late Future<List<InferenceCandidate>> _load = _fetch();
  final _ratio = TextEditingController();
  final _previewKey = GlobalKey();
  InferenceCandidate? _picked;

  Future<List<InferenceCandidate>> _fetch() => widget.repository.inferenceCandidates(widget.exerciseId);

  @override
  void dispose() {
    _ratio.dispose();
    super.dispose();
  }

  String _name(String exerciseId) {
    final e = widget.exercises[exerciseId];
    return e == null ? AppLocalizations.of(context).progInferUnknownExercise : exerciseDisplayName(context, e);
  }

  int? get _percent {
    final p = int.tryParse(_ratio.text);
    return p == null || p < 1 || p > 300 ? null : p;
  }

  /// 0.5 kg로 반올림한 뒤, 1RM 칸과 같게 표시 단위 0.5 눈금에 맞춘다(미리 보기와 칸의 값이 같아야 한다).
  double _inferredKg(InferenceCandidate c, int percent) {
    final kg = (c.oneRmKg * percent / 100 * 2).roundToDouble() / 2;
    final shown = (Units.toDisplay(kg, widget.unit) * 2).roundToDouble() / 2;
    return Units.fromDisplay(shown, widget.unit);
  }

  InferredOneRm? _result() {
    final c = _picked;
    final p = _percent;
    if (c == null || p == null) return null;
    final kg = _inferredKg(c, p);
    return kg <= 0 ? null : (baseName: _name(c.exerciseId), baseKg: c.oneRmKg, percent: p, oneRmKg: kg);
  }

  void _pick(InferenceCandidate c) {
    final suggested = c.suggestedRatio;
    setState(() {
      _picked = c;
      _ratio.text = suggested == null ? '' : '${(suggested * 100).round()}';
    });
    // 목록이 길면 비율 칸이 화면 아래에 있어 보이게 올린다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _previewKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 1, duration: const Duration(milliseconds: 200));
    });
  }

  String _sourceLabel(AppLocalizations l, OneRmSource source) => switch (source) {
    OneRmSource.MEASURED => l.recordsSrcMeasured,
    OneRmSource.CALCULATED => l.recordsSrcCalculated,
    OneRmSource.ESTIMATED => l.recordsSrcEstimated,
    OneRmSource.INFERRED => l.recordsSrcInferred,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FutureBuilder<List<InferenceCandidate>>(
      future: _load,
      builder: (context, snap) => FormSheet<InferredOneRm>(
        title: l.progInferTitle,
        submitLabel: l.progInferApply,
        enabled: _result() != null,
        onSubmit: () async => _result(),
        children: _children(context, l, snap),
      ),
    );
  }

  List<Widget> _children(BuildContext context, AppLocalizations l, AsyncSnapshot<List<InferenceCandidate>> snap) {
    final theme = Theme.of(context);
    final c = AppColors.of(context);
    if (snap.connectionState != ConnectionState.done) {
      return const [Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))];
    }
    if (snap.hasError) {
      return [
        Text(l.commonError, style: theme.textTheme.bodyMedium?.copyWith(color: c.fail)),
        OutlinedButton(
          key: const Key('infer-retry'),
          onPressed: () => setState(() {
            _load = _fetch();
          }),
          child: Text(l.commonRetry),
        ),
      ];
    }
    final list = snap.data!;
    if (list.isEmpty) return [Text(l.progInferEmpty, key: const Key('infer-empty'))];
    final picked = _picked;
    final percent = _percent;
    final result = _result();
    return [
      Text(l.progInferPick, style: theme.textTheme.bodySmall?.copyWith(color: c.fg2)),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final cand in list)
            ListTile(
              key: Key('infer-cand-${cand.exerciseId}'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              selected: identical(cand, picked),
              title: Text(_name(cand.exerciseId)),
              subtitle: Text('1RM ${Units.format(cand.oneRmKg, widget.unit)} · ${_sourceLabel(l, cand.oneRmSource)}'),
              trailing: identical(cand, picked) ? const Icon(Icons.check) : null,
              onTap: () => _pick(cand),
            ),
        ],
      ),
      if (picked != null) ...[
        TextField(
          key: const Key('infer-ratio'),
          controller: _ratio,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: l.progInferRatio,
            suffixText: '%',
            border: const OutlineInputBorder(),
            errorText: _ratio.text.isNotEmpty && percent == null ? l.progInferRatioInvalid : null,
          ),
        ),
        if (picked.suggestedRatio == null)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final n in _quick)
                ChoiceChip(
                  key: Key('infer-pct-$n'),
                  label: Text('$n%'),
                  selected: percent == n,
                  onSelected: (_) => setState(() => _ratio.text = '$n'),
                ),
            ],
          ),
        SizedBox(
          key: _previewKey,
          child: result == null
              ? null
              : Text(
                  l.progInferPreview(
                    result.baseName,
                    Units.format(result.baseKg, widget.unit),
                    result.percent,
                    Units.format(result.oneRmKg, widget.unit),
                  ),
                  key: const Key('infer-preview'),
                  style: theme.textTheme.bodyMedium,
                ),
        ),
      ],
    ];
  }
}
