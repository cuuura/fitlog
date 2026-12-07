// 루트 화면(진행 중 세션 등)에서 종목 기록 화면을 연다.
// '/exercises/:id/records' 는 기록 탭(셸) 안의 경로라 context.push 하면 세션 화면 아래 셸 내비게이터에 쌓여 보이지 않는다.
// 그래서 루트 내비게이터에 직접 올려, 뒤로 가면 세션으로 돌아오게 한다.
import 'package:material_ui/material_ui.dart';

import 'exercise_records_page.dart';

Future<void> openExerciseRecordsOnRoot(BuildContext context, String exerciseId) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => ExerciseRecordsPage(exerciseId: exerciseId, onRootNavigator: true)),
    );
