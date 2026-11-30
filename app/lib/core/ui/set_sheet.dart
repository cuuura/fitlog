// 세트 시트: 세트 한 개를 고치는 바텀시트(showFormSheet 기반). 기본은 무게·횟수 두 줄(입력칸이 ± 버튼 한가운데),
// 워밍업 토글 칩, 접힌 "자세히"(최대 횟수·RIR + 호출 쪽이 넣는 추가 위젯), "아래 세트에도 같은 값 적용" 체크,
// 하단 휴지통(삭제) · 다음 세트 · 완료. 값은 입력하는 대로 [SetSheetEntry]의 컨트롤러에 바로 들어가고
// [onChanged]로 알린다(시트 안에 따로 저장 단계가 없다 — 저장은 화면의 저장 버튼).
// 키: `<keyPrefix>-w-<keyId>`(무게 칸), `-w-<코드>-<keyId>`, `-r-…`, `-rm-…`(최대 횟수), `-rir-<keyId>-<0~5>`,
// `-warmup-<keyId>`, `-remove-set-<keyId>`, `-set-next`, `-set-done`, `-set-details`, `-set-apply-below`.
import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../api/dto.dart';
import 'form_sheet.dart';
import 'weight_step.dart';

/// 시트가 읽고 쓰는 세트 한 개. 화면의 세트 초안 클래스가 이것을 구현한다(필드는 호출 쪽 것을 그대로 노출).
abstract class SetSheetEntry {
  /// 키에 쓰는 안정 값(순서를 바꿔도 그대로). 예) `0-2`.
  String get keyId;

  /// 무게(사용자 표시 단위), 횟수 입력 컨트롤러.
  TextEditingController get weight;
  TextEditingController get reps;

  /// 최대 횟수(범위 끝). null이면 자세히에 이 칸이 없다.
  TextEditingController? get repsMax;

  /// RIR(0~5 칩). null이면 칩이 없다. 5 넘는 값은 칩에 선택 표시가 없지만 값은 보존된다.
  TextEditingController? get rir;

  /// 워밍업 여부. 시트가 칩을 눌러 바꾼다.
  bool get warmup;
  set warmup(bool v);
}

/// 세트 시트를 연다. [initialIndex]번 세트부터 시작해 "다음 세트"로 이어서 고칠 수 있다. 시트가 닫히면 끝난다.
Future<void> showSetSheet(
  BuildContext context, {
  required int initialIndex,
  required int Function() count,
  required SetSheetEntry Function(int index) entryAt,
  required String Function(int index) titleOf,
  required String exerciseName,
  required WeightUnit unit,
  String keyPrefix = 'set',
  bool allowNegative = false,
  VoidCallback? onChanged,
  ValueChanged<int>? onIndexChanged,
  bool Function(int index)? canDelete,
  ValueChanged<int>? onDelete,
  List<Widget> Function(int index, VoidCallback refresh)? detailsBuilder,
  String? Function(int index)? detailsSummary,
}) {
  return showFormSheet<void>(
    context,
    builder: (_) => SetSheet(
      initialIndex: initialIndex,
      count: count,
      entryAt: entryAt,
      titleOf: titleOf,
      exerciseName: exerciseName,
      unit: unit,
      keyPrefix: keyPrefix,
      allowNegative: allowNegative,
      onChanged: onChanged,
      onIndexChanged: onIndexChanged,
      canDelete: canDelete,
      onDelete: onDelete,
      detailsBuilder: detailsBuilder,
      detailsSummary: detailsSummary,
    ),
  );
}

class SetSheet extends StatefulWidget {
  const SetSheet({
    super.key,
    required this.initialIndex,
    required this.count,
    required this.entryAt,
    required this.titleOf,
    required this.exerciseName,
    required this.unit,
    this.keyPrefix = 'set',
    this.allowNegative = false,
    this.onChanged,
    this.onIndexChanged,
    this.canDelete,
    this.onDelete,
    this.detailsBuilder,
    this.detailsSummary,
  });

  final int initialIndex;

  /// 지금 세트 수(삭제·추가 뒤에도 최신 값을 읽는다).
  final int Function() count;
  final SetSheetEntry Function(int index) entryAt;

  /// 제목(예: "1세트", "워밍업 1").
  final String Function(int index) titleOf;
  final String exerciseName;

  /// 종목의 무게 단위(kg/lb).
  final WeightUnit unit;
  final String keyPrefix;

  /// 무게에 음수를 허용(맨몸 종목의 보조 무게).
  final bool allowNegative;

  /// 값·워밍업이 바뀔 때마다(호출 화면이 setState로 표를 갱신).
  final VoidCallback? onChanged;

  /// "다음 세트"로 현재 세트가 바뀔 때(표의 선택 줄 갱신용).
  final ValueChanged<int>? onIndexChanged;

  /// 휴지통 사용 가능 여부(기본 가능). [onDelete]가 null이면 휴지통이 없다.
  final bool Function(int index)? canDelete;

  /// 휴지통: 호출 쪽이 지우고 되돌리기 스낵바를 띄운다. 불린 뒤 시트는 닫힌다.
  final ValueChanged<int>? onDelete;

  /// "자세히"에 넣을 추가 위젯(기록 수정의 RPE·세트 종류·메모 등). 값을 바꾸면 [refresh]로 요약을 새로 그린다.
  final List<Widget> Function(int index, VoidCallback refresh)? detailsBuilder;

  /// 접힌 요약에 이어 붙일 추가 문구(예: "RPE 8"). 비면 붙이지 않는다.
  final String? Function(int index)? detailsSummary;

  @override
  State<SetSheet> createState() => _SetSheetState();
}

class _SetSheetState extends State<SetSheet> {
  late int _index = widget.initialIndex;
  bool _applyBelow = false;
  bool _expanded = false;

  SetSheetEntry get _e => widget.entryAt(_index);

  String _key(String id) => '${widget.keyPrefix}-$id-${_e.keyId}';

  /// 뒤 세트 중 같은 종류(워밍업/본 세트)에 지금 값을 복사한다.
  void _copyBelow() {
    final src = _e;
    for (var j = _index + 1; j < widget.count(); j++) {
      final d = widget.entryAt(j);
      if (d.warmup != src.warmup) continue;
      d.weight.text = src.weight.text;
      d.reps.text = src.reps.text;
      if (d.repsMax != null && src.repsMax != null) {
        d.repsMax!.text = src.repsMax!.text;
      }
      if (d.rir != null && src.rir != null) d.rir!.text = src.rir!.text;
    }
  }

  void _changed() {
    if (_applyBelow) _copyBelow();
    setState(() {});
    widget.onChanged?.call();
  }

  void _go(int i) {
    setState(() => _index = i);
    widget.onIndexChanged?.call(i);
  }

  String _summary(AppLocalizations l) {
    final e = _e;
    final max = int.tryParse(e.repsMax?.text.trim() ?? '');
    final rir = int.tryParse(e.rir?.text.trim() ?? '');
    final parts = [
      if (max != null) l.setSheetMaxReps(max),
      if (rir != null) l.setSheetRir(rir),
      ?widget.detailsSummary?.call(_index),
    ].where((s) => s.isNotEmpty);
    return parts.isEmpty ? l.setSheetDetailsNone : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final e = _e;
    final count = widget.count();
    final hasNext = _index + 1 < count;
    final canDelete =
        widget.onDelete != null && (widget.canDelete?.call(_index) ?? true);
    final unitName = widget.unit == WeightUnit.KG ? 'kg' : 'lb';
    const gap = SizedBox(height: 12);

    final details = <Widget>[
      if (e.repsMax != null) ...[
        Text(l.setSheetMaxRepsLabel, style: theme.textTheme.labelMedium),
        const SizedBox(height: 4),
        RepsStepField(
          centered: true,
          fieldKey: Key(_key('rm')),
          stepKey: (c) => Key(_key('rm-$c')),
          controller: e.repsMax!,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            suffixText: l.setSheetRepsUnit,
          ),
          onChanged: (_) => _changed(),
        ),
        gap,
      ],
      if (e.rir != null) ...[
        Text(l.schedFieldRir, style: theme.textTheme.labelMedium),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            for (var n = 0; n <= 5; n++)
              ChoiceChip(
                key: Key('${widget.keyPrefix}-rir-${e.keyId}-$n'),
                label: Text('$n'),
                selected: e.rir!.text.trim() == '$n',
                // 선택한 칩을 다시 누르면 비운다.
                onSelected: (v) {
                  e.rir!.text = v ? '$n' : '';
                  _changed();
                },
              ),
          ],
        ),
        gap,
      ],
      ...?widget.detailsBuilder?.call(_index, () {
        setState(() {});
        widget.onChanged?.call();
      }),
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: KeyedSubtree(
        key: ValueKey(e.keyId),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.titleOf(_index), style: theme.textTheme.titleLarge),
            Text(
              widget.exerciseName,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l.schedFieldWeight(unitName),
                      style: theme.textTheme.labelMedium,
                    ),
                    const SizedBox(height: 4),
                    WeightStepField(
                      centered: true,
                      fieldKey: Key(_key('w')),
                      stepKey: (c) => Key(_key('w-$c')),
                      controller: e.weight,
                      unit: widget.unit,
                      allowNegative: widget.allowNegative,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => _changed(),
                    ),
                    gap,
                    Text(l.schedFieldReps, style: theme.textTheme.labelMedium),
                    const SizedBox(height: 4),
                    RepsStepField(
                      centered: true,
                      fieldKey: Key(_key('r')),
                      stepKey: (c) => Key(_key('r-$c')),
                      controller: e.reps,
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        suffixText: l.setSheetRepsUnit,
                      ),
                      onChanged: (_) => _changed(),
                    ),
                    gap,
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilterChip(
                        key: Key(_key('warmup')),
                        label: Text(l.schedWarmup),
                        selected: e.warmup,
                        onSelected: (v) {
                          e.warmup = v;
                          _changed();
                        },
                      ),
                    ),
                    if (details.isNotEmpty) ...[
                      InkWell(
                        key: Key('${widget.keyPrefix}-set-details'),
                        onTap: () => setState(() => _expanded = !_expanded),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Row(
                            children: [
                              Text(
                                l.setSheetDetails,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(width: 12),
                              if (!_expanded)
                                Expanded(
                                  child: Text(
                                    _summary(l),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                )
                              else
                                const Spacer(),
                              Icon(
                                _expanded
                                    ? Icons.expand_less
                                    : Icons.expand_more,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_expanded) ...[const SizedBox(height: 4), ...details],
                    ],
                    if (hasNext)
                      CheckboxListTile(
                        key: Key('${widget.keyPrefix}-set-apply-below'),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        dense: true,
                        value: _applyBelow,
                        title: Text(l.setSheetApplyBelow),
                        onChanged: (v) {
                          _applyBelow = v ?? false;
                          _changed();
                        },
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (widget.onDelete != null)
                  IconButton(
                    key: Key(_key('remove-set')),
                    tooltip: l.schedRemoveSet,
                    onPressed: canDelete
                        ? () {
                            final i = _index;
                            Navigator.pop(context);
                            widget.onDelete!(i);
                          }
                        : null,
                    icon: const Icon(Icons.delete_outline),
                  ),
                const Spacer(),
                TextButton(
                  key: Key('${widget.keyPrefix}-set-next'),
                  onPressed: hasNext ? () => _go(_index + 1) : null,
                  child: Text(l.setSheetNext),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: Key('${widget.keyPrefix}-set-done'),
                  onPressed: () => Navigator.pop(context),
                  child: Text(l.setSheetDone),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
