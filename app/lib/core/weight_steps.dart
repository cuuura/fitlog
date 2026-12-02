// 종목별 중량 단계: 입력 초안 검증과 유효 무게 계산(순수 Dart).
// 계약 contracts/v1.2/prescription-guard.md 1-1. 서버 검증과 같은 규칙을 앱에서 미리 보여 준다.
import 'api/analysis_dto.dart' show ListStatus;
import 'api/dto.dart';
import 'units.dart';

const weightStepMaxSegments = 10;
const weightStepMaxValues = 60;
const weightStepMaxNumber = 1000.0;

/// 검증 오류 종류. 문구는 화면이 l10n으로 붙인다.
enum WeightStepIssueCode {
  /// 필수 숫자가 비었거나 숫자가 아님.
  number,

  /// 0~1000 밖이거나 소수 둘째 자리 초과.
  range,

  /// 증량 단위(step)가 0 이하.
  stepPositive,

  /// min > max.
  minMax,

  /// 구간이 1~10개가 아님.
  segmentCount,

  /// 구간 from >= to.
  segmentFromTo,

  /// 구간이 겹치거나 오름차순이 아님.
  segmentOrder,

  /// 목록이 1~60개가 아님.
  valueCount,

  /// 목록 값이 0 이하.
  valuePositive,
}

class WeightStepIssue {
  const WeightStepIssue(this.code, {this.index});
  final WeightStepIssueCode code;

  /// 구간·목록의 몇 번째(0부터). 전체 오류면 null.
  final int? index;

  @override
  bool operator ==(Object other) => other is WeightStepIssue && other.code == code && other.index == index;
  @override
  int get hashCode => Object.hash(code, index);
  @override
  String toString() => 'WeightStepIssue($code, $index)';
}

/// 입력 중인 구간. 비었거나 숫자가 아닌 칸은 null, [bad]는 숫자가 아닌 글자가 들어 있다는 뜻.
class WeightStepSegmentDraft {
  const WeightStepSegmentDraft({this.from, this.to, this.step, this.bad = false});
  final double? from;
  final double? to;
  final double? step;
  final bool bad;
}

/// 입력 중인 프로필(칸이 비어 있을 수 있다). [bad]는 숫자가 아닌 글자가 있다는 뜻.
class WeightStepDraft {
  const WeightStepDraft({
    this.unit = WeightUnit.KG,
    this.mode = WeightStepMode.STEP,
    this.step,
    this.min,
    this.max,
    this.segments = const [],
    this.values = const [],
    this.bad = false,
  });
  final WeightUnit unit;
  final WeightStepMode mode;
  final double? step;
  final double? min;
  final double? max;
  final List<WeightStepSegmentDraft> segments;
  final List<double> values;
  final bool bad;

  factory WeightStepDraft.fromProfile(WeightStepProfile p) => WeightStepDraft(
    unit: p.unit,
    mode: p.mode,
    step: p.step,
    min: p.min,
    max: p.max,
    segments: [for (final s in p.segments) WeightStepSegmentDraft(from: s.from, to: s.to, step: s.step)],
    values: p.values,
  );

  /// 검증을 통과한 초안만 프로필로. 현재 모드에 안 쓰는 값은 버린다.
  WeightStepProfile toProfile() => WeightStepProfile(
    unit: unit,
    mode: mode,
    step: mode == WeightStepMode.STEP ? step : null,
    min: mode == WeightStepMode.LIST ? null : min,
    max: mode == WeightStepMode.LIST ? null : max,
    segments: mode == WeightStepMode.SEGMENTS
        ? [for (final s in segments) WeightStepSegment(from: s.from!, to: s.to!, step: s.step!)]
        : const [],
    values: mode == WeightStepMode.LIST ? values : const [],
  );
}

bool _twoDecimals(double v) => ((v * 100).round() / 100 - v).abs() < 1e-9;

bool _inRange(double v) => v >= 0 && v <= weightStepMaxNumber && _twoDecimals(v);

/// 초안을 계약 1-1대로 검증한다. 오류가 없으면 빈 목록.
List<WeightStepIssue> validateWeightStep(WeightStepDraft d) {
  final out = <WeightStepIssue>[];
  if (d.bad) out.add(const WeightStepIssue(WeightStepIssueCode.number));

  void rangeCheck(double? v, {int? index}) {
    if (v != null && !_inRange(v)) out.add(WeightStepIssue(WeightStepIssueCode.range, index: index));
  }

  switch (d.mode) {
    case WeightStepMode.STEP:
      final s = d.step;
      if (s == null) {
        if (!d.bad) out.add(const WeightStepIssue(WeightStepIssueCode.number));
      } else if (s <= 0) {
        out.add(const WeightStepIssue(WeightStepIssueCode.stepPositive));
      } else {
        rangeCheck(s);
      }
    case WeightStepMode.SEGMENTS:
      if (d.segments.isEmpty || d.segments.length > weightStepMaxSegments) {
        out.add(const WeightStepIssue(WeightStepIssueCode.segmentCount));
      }
      WeightStepSegmentDraft? prev;
      for (var i = 0; i < d.segments.length; i++) {
        final g = d.segments[i];
        if (g.bad || g.from == null || g.to == null || g.step == null) {
          out.add(WeightStepIssue(WeightStepIssueCode.number, index: i));
          prev = null;
          continue;
        }
        rangeCheck(g.from, index: i);
        rangeCheck(g.to, index: i);
        rangeCheck(g.step, index: i);
        if (g.step! <= 0) out.add(WeightStepIssue(WeightStepIssueCode.stepPositive, index: i));
        if (g.from! >= g.to!) {
          out.add(WeightStepIssue(WeightStepIssueCode.segmentFromTo, index: i));
        } else if (prev != null && g.from! <= prev.to!) {
          out.add(WeightStepIssue(WeightStepIssueCode.segmentOrder, index: i));
        }
        prev = g;
      }
    case WeightStepMode.LIST:
      if (d.values.isEmpty || d.values.length > weightStepMaxValues) {
        out.add(const WeightStepIssue(WeightStepIssueCode.valueCount));
      }
      for (var i = 0; i < d.values.length; i++) {
        final v = d.values[i];
        if (v <= 0) {
          out.add(WeightStepIssue(WeightStepIssueCode.valuePositive, index: i));
        } else {
          rangeCheck(v, index: i);
        }
      }
  }
  if (d.mode != WeightStepMode.LIST) {
    rangeCheck(d.min);
    rangeCheck(d.max);
    if (d.min != null && d.max != null && d.min! > d.max!) {
      out.add(const WeightStepIssue(WeightStepIssueCode.minMax));
    }
  }
  return out;
}

double _r2(double v) => (v * 100).round() / 100;

/// 프로필 단위 기준의 유효 무게(오름차순, 중복 없음). 최대 [limit]개까지만 만든다(끝없는 STEP 대비).
/// STEP은 min이 없으면 step의 배수(0 제외), max가 없으면 [limit]개에서 멈춘다.
/// 검증되지 않은 프로필(step<=0 등)은 빈 목록.
List<double> validWeights(WeightStepProfile p, {int limit = 500}) {
  final out = <double>[];
  switch (p.mode) {
    case WeightStepMode.STEP:
      final s = p.step;
      if (s == null || s <= 0) return const [];
      final base = p.min ?? 0.0;
      var k = p.min == null ? 1 : 0;
      while (out.length < limit) {
        final v = _r2(base + k * s);
        if (p.max != null && v > p.max! + 1e-9) break;
        out.add(v);
        k++;
      }
    case WeightStepMode.SEGMENTS:
      final set = <double>{};
      for (final g in p.segments) {
        if (g.step <= 0 || g.from > g.to) continue;
        for (var k = 0; k < 100000; k++) {
          final v = _r2(g.from + k * g.step);
          if (v > g.to + 1e-9) break;
          if (p.max != null && v > p.max! + 1e-9) break;
          if (p.min != null && v < p.min! - 1e-9) continue;
          set.add(v);
        }
      }
      out.addAll((set.toList()..sort()).take(limit));
    case WeightStepMode.LIST:
      final set = <double>{
        for (final v in p.values)
          if (v > 0) _r2(v),
      };
      out.addAll((set.toList()..sort()).take(limit));
  }
  return out;
}

/// 오프라인 덤벨 내림(계약 gym-registration-fixes 2절): 장소 덤벨 목록 [list]로 [kg]를 내린다.
/// - [status]가 COMPLETE(또는 모름=예전 응답)면 목록 전체로 내림(목록 최솟값보다 가벼우면 최솟값, 지금과 같음).
/// - PARTIAL·UNKNOWN 이면 목록 **최솟값~최댓값 안**의 무게만 목록으로 내리고, 범위 밖이면 null(목록을 쓰지 않는다 = 예전 기본 동작).
/// 목록이 비었으면 null. 이미 목록에 있으면 원래 kg 를 돌려준다.
double? floorToDumbbellsKg(List<double> list, ListStatus? status, double kg) {
  if (list.isEmpty) return null;
  final sorted = [...list]..sort();
  final partial = status == ListStatus.PARTIAL || status == ListStatus.UNKNOWN;
  if (partial && (kg < sorted.first - 1e-9 || kg > sorted.last + 1e-9)) return null;
  double picked = sorted.first;
  for (final w in sorted) {
    if (w <= kg + 1e-9) picked = w;
  }
  return (picked - kg).abs() < 1e-6 ? kg : picked;
}

String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : _r2(v).toString();

/// 미리보기 줄. 값이 [head]개 이하면 전부, 넘으면 앞 (head-3)개 + " …" + 끝 3개.
/// 상한 없는 STEP은 끝이 없으니 앞쪽 + " …"만. 예) "15 · 20 · 25 … 50 · 60 · 70". 값이 없으면 빈 문자열.
String weightStepPreview(WeightStepProfile p, {int head = 12}) {
  final all = validWeights(p);
  if (all.isEmpty) return '';
  if (all.length <= head) return all.map(_fmt).join(' · ');
  final first = all.take(head - 3).map(_fmt).join(' · ');
  if (p.mode == WeightStepMode.STEP && p.max == null) return '$first …';
  final last = all.skip(all.length - 3).map(_fmt).join(' · ');
  return '$first … $last';
}

String _segmentPreview(WeightStepSegment g) {
  final vals = <double>[];
  for (var k = 0; k < 100000; k++) {
    final v = _r2(g.from + k * g.step);
    if (v > g.to + 1e-9) break;
    vals.add(v);
  }
  if (vals.length <= 3) return vals.map(_fmt).join(' · ');
  return '${vals.take(2).map(_fmt).join(' · ')} … ${_fmt(vals.last)}';
}

/// 기구 목록용 한 줄 미리보기(단위 없음). 구간 모드는 구간마다 "앞 두 개 … 끝"을 " | "로 잇는다.
/// 예) "15 · 20 … 50 | 60 · 70 … 170". 다른 모드는 [weightStepPreview]와 같다. 값이 없으면 빈 문자열.
String weightStepCompactPreview(WeightStepProfile p) {
  if (p.mode == WeightStepMode.SEGMENTS) {
    final parts = [
      for (final g in p.segments)
        if (g.step > 0 && g.from <= g.to) _segmentPreview(g),
    ];
    return parts.join(' | ');
  }
  return weightStepPreview(p);
}

/// kg 무게 [kg]를 프로필이 허용하는 유효 무게로 **내린다**(서버의 처방 단계 내림과 같은 규칙, 오프라인용).
/// 이미 유효하면 그대로(부동소수 오차를 만들지 않으려고 원래 kg를 돌려준다). 가장 작은 유효 무게보다 낮으면 그 값으로.
/// 프로필이 비었거나 검증되지 않으면(유효 무게 없음) null — 호출 쪽은 무게를 바꾸지 않는다.
double? floorToStepKg(WeightStepProfile p, double kg) {
  final v = Units.toDisplay(kg, p.unit); // 프로필 단위 숫자
  double picked;
  switch (p.mode) {
    case WeightStepMode.STEP:
      final s = p.step;
      if (s == null || s <= 0) return null;
      final base = p.min ?? 0.0;
      var k = ((v - base) / s + 1e-9).floor();
      if (p.min == null && k < 1) k = 1; // min 이 없으면 0 은 유효 무게가 아니다
      if (k < 0) k = 0;
      var w = _r2(base + k * s);
      if (p.max != null && w > p.max! + 1e-9) {
        // 상한 위로는 상한 이하의 가장 큰 배수.
        var kk = ((p.max! - base) / s + 1e-9).floor();
        if (p.min == null && kk < 1) kk = 1;
        w = _r2(base + kk * s);
      }
      picked = w;
    case WeightStepMode.SEGMENTS:
    case WeightStepMode.LIST:
      final all = validWeights(p);
      if (all.isEmpty) return null;
      picked = all.first;
      for (final w in all) {
        if (w <= v + 1e-9) picked = w;
      }
  }
  if ((picked - v).abs() < 1e-6) return kg;
  return Units.fromDisplay(picked, p.unit);
}
