// LOG-5 밴드·유산소·시간 세트 입력(contracts/v1.1/analysis.md §5). SetRow가 종류에 따라 이 위젯들에 맡긴다.
//  - BAND: 밴드 강도 칩(XL~XH) + 횟수
//  - CARDIO: 시간(분:초) + 거리(km, 선택). 무게·횟수 칸 없음. 휴식 타이머는 기본 끔.
//  - 맨몸 시간 세트(플랭크 등): 시간만.
// 볼륨·e1RM 계산에서는 제외된다(무게×횟수가 없으므로 0).
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/dto.dart';
import '../../l10n/gen/app_localizations.dart';

enum SetKind { weightReps, band, cardio, timeOnly }

/// 종목에 '시간 기록' 유형 필드가 없어 이름으로 짐작한다(플랭크·행·월싯 등). 사용자는 세부 설정에서 바꿀 수 있다.
bool looksTimedBodyweight(String name) {
  final n = name.toLowerCase();
  const hints = ['plank', '플랭크', 'dead hang', '데드 행', '매달리기', 'wall sit', '월싯', '월 싯', 'hollow hold', 'l-sit', '엘시트'];
  return hints.any(n.contains);
}

/// 세트를 입력하는 방식. [timed]는 맨몸 종목을 시간 세트로 기록 중인지.
SetKind setKindOf(ExerciseType type, {bool timed = false}) => switch (type) {
  ExerciseType.BAND => SetKind.band,
  ExerciseType.CARDIO => SetKind.cardio,
  ExerciseType.BODYWEIGHT when timed => SetKind.timeOnly,
  _ => SetKind.weightReps,
};

/// 이 세트가 시간 세트로 보이는가(이미 시간이 기록돼 있고 횟수가 없다).
bool setHasDurationOnly(WorkoutSet s) => s.durationSec != null && s.reps == null;

// ---------- 시간·거리 변환 ----------

/// "12:30"→750, "1:05:00"→3900. 콜론이 없으면 초로 본다("90"→90). 비었거나 잘못되면 null.
int? parseDuration(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  final parts = t.split(':');
  if (parts.length > 3) return null;
  final nums = <int>[];
  for (final p in parts) {
    final v = int.tryParse(p.trim());
    if (v == null || v < 0) return null;
    nums.add(v);
  }
  if (nums.length > 1 && nums.skip(1).any((v) => v > 59)) return null;
  var total = 0;
  for (final v in nums) {
    total = total * 60 + v;
  }
  return total > 86400 ? null : total;
}

/// 750→"12:30", 3900→"1:05:00", 45→"0:45".
String formatDuration(int sec) {
  final h = sec ~/ 3600;
  final m = (sec % 3600) ~/ 60;
  final s = sec % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// 미터 → km 문구("2.5"). 불필요한 0은 뺀다.
String kmText(double? meters) {
  if (meters == null) return '';
  final km = meters / 1000;
  final s = km.toStringAsFixed(3);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

/// "2.5"/"2,5" → 미터. 비었으면 null, 잘못됐거나 음수·너무 크면 [invalid]를 돌려 호출 쪽이 오류를 보이게 한다.
({double? meters, bool valid}) parseKm(String text) {
  final t = text.trim().replaceAll(',', '.');
  if (t.isEmpty) return (meters: null, valid: true);
  final v = double.tryParse(t);
  if (v == null || v < 0 || v > 1000) return (meters: null, valid: false);
  return (meters: (v * 1000).roundToDouble(), valid: true);
}

/// 접힌 줄 두 칸(무게 열·횟수 열)에 보일 문구. 보통 세트면 null(기존 표시).
({String weight, String reps})? compactOverride(SetKind kind, WorkoutSet s) {
  switch (kind) {
    case SetKind.weightReps:
      return null;
    case SetKind.band:
      return (weight: s.bandLevel ?? '–', reps: s.reps?.toString() ?? '–');
    case SetKind.cardio:
      return (
        weight: s.durationSec == null ? '–' : formatDuration(s.durationSec!),
        reps: s.distanceM == null ? '–' : '${kmText(s.distanceM)}km',
      );
    case SetKind.timeOnly:
      return (weight: s.durationSec == null ? '–' : formatDuration(s.durationSec!), reps: '');
  }
}

/// 밴드 강도 코드.
const bandLevels = ['XL', 'L', 'M', 'H', 'XH'];

String bandLevelName(AppLocalizations l, String code) => switch (code) {
  'XL' => l.bandXl,
  'L' => l.bandL,
  'M' => l.bandM,
  'H' => l.bandH,
  'XH' => l.bandXh,
  _ => code,
};

// ---------- 위젯 ----------

/// 밴드 강도 칩. 선택한 칩을 다시 누르면 해제.
class BandLevelChips extends StatelessWidget {
  const BandLevelChips({super.key, required this.setId, required this.level, required this.onChanged});
  final String setId;
  final String? level;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.bandLevelLabel, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 4),
        Wrap(
          key: Key('band-$setId'),
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final code in bandLevels)
              ChoiceChip(
                key: Key('band-$setId-$code'),
                label: Text('$code ${bandLevelName(l, code)}'),
                selected: level == code,
                onSelected: (_) => onChanged(level == code ? null : code),
              ),
          ],
        ),
      ],
    );
  }
}

/// 시간 입력(분:초). 모델 값과 다를 때만 입력창을 갱신해 타이핑 중 덮어쓰지 않는다.
class DurationField extends StatefulWidget {
  const DurationField({super.key, required this.fieldKey, required this.seconds, required this.onChanged});
  final Key fieldKey;
  final int? seconds;
  final ValueChanged<int?> onChanged;

  @override
  State<DurationField> createState() => _DurationFieldState();
}

class _DurationFieldState extends State<DurationField> {
  late final _c = TextEditingController(text: widget.seconds == null ? '' : formatDuration(widget.seconds!));
  bool _bad = false;

  @override
  void didUpdateWidget(DurationField old) {
    super.didUpdateWidget(old);
    if (!_bad && parseDuration(_c.text) != widget.seconds) {
      _c.text = widget.seconds == null ? '' : formatDuration(widget.seconds!);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _changed(String t) {
    final v = parseDuration(t);
    final bad = t.trim().isNotEmpty && v == null;
    if (bad != _bad) setState(() => _bad = bad);
    if (!bad) widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return TextField(
      key: widget.fieldKey,
      controller: _c,
      keyboardType: TextInputType.datetime,
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9:]'))],
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.bold,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      onChanged: _changed,
      decoration: InputDecoration(
        isDense: true,
        labelText: l.cardioTime,
        helperText: l.cardioTimeHelp,
        errorText: _bad ? l.cardioTimeInvalid : null,
        border: const OutlineInputBorder(),
      ),
    );
  }
}

/// 거리 입력(km, 선택). 저장은 미터.
class DistanceField extends StatefulWidget {
  const DistanceField({super.key, required this.fieldKey, required this.meters, required this.onChanged});
  final Key fieldKey;
  final double? meters;
  final ValueChanged<double?> onChanged;

  @override
  State<DistanceField> createState() => _DistanceFieldState();
}

class _DistanceFieldState extends State<DistanceField> {
  late final _c = TextEditingController(text: kmText(widget.meters));
  bool _bad = false;

  @override
  void didUpdateWidget(DistanceField old) {
    super.didUpdateWidget(old);
    if (!_bad && parseKm(_c.text).meters != widget.meters) _c.text = kmText(widget.meters);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _changed(String t) {
    final r = parseKm(t);
    if (r.valid == _bad) setState(() => _bad = !r.valid);
    if (r.valid) widget.onChanged(r.meters);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return TextField(
      key: widget.fieldKey,
      controller: _c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      textAlign: TextAlign.center,
      onChanged: _changed,
      decoration: InputDecoration(
        isDense: true,
        labelText: l.cardioDistance,
        suffixText: 'km',
        errorText: _bad ? l.cardioDistanceInvalid : null,
        border: const OutlineInputBorder(),
      ),
    );
  }
}

/// v1.2 3차 시간 세트: 시작/정지 타이머. 정지하면 흐른 초를 [onStopped]로 돌려준다(직접 입력은 [DurationField]).
/// [targetSec]가 있으면 목표 초를 같이 보인다.
class TimedSetTimer extends StatefulWidget {
  const TimedSetTimer({super.key, required this.setId, required this.seconds, required this.onStopped, this.targetSec});
  final String setId;

  /// 이미 기록된 초(없으면 null).
  final int? seconds;
  final int? targetSec;
  final ValueChanged<int> onStopped;

  @override
  State<TimedSetTimer> createState() => _TimedSetTimerState();
}

class _TimedSetTimerState extends State<TimedSetTimer> {
  Timer? _ticker;
  int _elapsed = 0;

  bool get _running => _ticker != null;

  void _start() {
    setState(() => _elapsed = 0);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsed++);
    });
    setState(() {});
  }

  void _stop() {
    _ticker?.cancel();
    _ticker = null;
    final sec = _elapsed;
    setState(() {});
    if (sec > 0) widget.onStopped(sec);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final shown = _running ? _elapsed : (widget.seconds ?? 0);
    final reached = widget.targetSec != null && shown >= widget.targetSec!;
    return Row(
      children: [
        Expanded(
          child: Text(
            formatDuration(shown),
            key: Key('timed-elapsed-${widget.setId}'),
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.bold,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: reached ? theme.colorScheme.primary : null,
            ),
          ),
        ),
        FilledButton.icon(
          key: Key(_running ? 'timed-stop-${widget.setId}' : 'timed-start-${widget.setId}'),
          style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
          onPressed: _running ? _stop : _start,
          icon: Icon(_running ? Icons.stop : Icons.play_arrow),
          label: Text(_running ? l.timedStop : l.timedStart),
        ),
      ],
    );
  }
}
