// 즉시 가감 버튼 묶음: 왼쪽에 −큰값…−작은값, 오른쪽에 +작은값…+큰값. 누르면 바로 그만큼 더하고 뺀다.
// 무게(표시 단위 숫자)와 횟수가 함께 쓴다. 단위 글자는 붙이지 않는다("−5", "+0.5").
//
// 키(테스트·위치 찾기): [keyOf]에 코드를 넘겨 만든다. 코드는 m5 · m1 · m0.5 · p0.5 · p1 · p5
// (m = 빼기, p = 더하기, 뒤는 가감 크기). 예) 세트 무게 `weight-p5-<setId>`, 횟수 `reps-m1-<setId>`.
import 'package:material_ui/material_ui.dart';

/// 무게 가감 크기(표시 단위).
const List<double> kWeightQuickSteps = [0.5, 1, 5];

/// 횟수 가감 크기.
const List<double> kRepsQuickSteps = [1, 5];

String quickStepNum(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// 버튼 코드: [minus]면 `m<크기>`, 아니면 `p<크기>`.
String quickStepCode(double size, {required bool minus}) => '${minus ? 'm' : 'p'}${quickStepNum(size)}';

class QuickStepButtons extends StatelessWidget {
  const QuickStepButtons({
    super.key,
    required this.steps,
    required this.onStep,
    this.keyOf,
    this.big = false,
  });

  /// 가감 크기들. 왼쪽은 큰 것부터 −, 오른쪽은 작은 것부터 +.
  final List<double> steps;

  /// 부호 있는 변화량으로 부른다.
  final void Function(double delta) onStep;

  /// 코드(m5 · p0.5 …)로 버튼 키를 만든다.
  final Key? Function(String code)? keyOf;

  /// 큰 입력 패널용(터치 영역 44).
  final bool big;

  Widget _button(double size, {required bool minus}) {
    final h = big ? 44.0 : 40.0;
    final text = '${minus ? '−' : '+'}${quickStepNum(size)}';
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: OutlinedButton(
        key: keyOf?.call(quickStepCode(size, minus: minus)),
        style: OutlinedButton.styleFrom(
          minimumSize: Size(44, h),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
        ),
        onPressed: () => onStep(minus ? -size : size),
        child: Text(text, maxLines: 1, softWrap: false),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [...steps]..sort();
    // 글자가 매우 크면 줄이 바뀌도록 Wrap: 좁아도 넘치지 않는다.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      runSpacing: 4,
      children: [
        Wrap(children: [for (final s in sorted.reversed) _button(s, minus: true)]),
        Wrap(children: [for (final s in sorted) _button(s, minus: false)]),
      ],
    );
  }
}
