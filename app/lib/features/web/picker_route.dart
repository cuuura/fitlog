// 종목 선택 라우트: 넓은 웹에서는 현재 화면 위에 큰 대화상자로, 그 밖에는 기존처럼 전체 화면으로 연다.
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../exercise_picker/exercise_picker_page.dart';
import 'web_mode.dart';

/// 진행 중 운동에 종목을 추가할 때 push 의 extra 로 넘긴다(추천 종목 표시).
const pickerRecommendExtra = 'recommend';

Page<void> pickExercisePage(BuildContext context, GoRouterState state, {required bool web}) {
  final recommend = state.extra == pickerRecommendExtra;
  if (web && MediaQuery.sizeOf(context).width >= webWideBreakpoint) {
    return _PickerDialogPage(key: state.pageKey, name: state.name, arguments: state.extra, recommend: recommend);
  }
  return MaterialPage<void>(
    key: state.pageKey,
    name: state.name,
    arguments: state.extra,
    child: ExercisePickerPage(recommend: recommend),
  );
}

class _PickerDialogPage extends Page<String> {
  const _PickerDialogPage({super.key, super.name, super.arguments, this.recommend = false});
  final bool recommend;

  @override
  Route<String> createRoute(BuildContext context) => DialogRoute<String>(
    context: context,
    settings: this,
    barrierDismissible: true,
    builder: (c) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 960, maxHeight: MediaQuery.sizeOf(c).height * 0.85),
        child: ExercisePickerPage(recommend: recommend),
      ),
    ),
  );
}
