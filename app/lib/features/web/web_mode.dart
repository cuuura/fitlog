// 웹 여부와 넓은 화면 기준. 테스트에서는 [isWebProvider]를 덮어써서 웹 셸을 확인한다.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 웹 셸·웹 레이아웃을 쓸지. 기본은 [kIsWeb].
final isWebProvider = Provider<bool>((_) => kIsWeb);

/// 이 너비 이상이면 왼쪽 내비·여러 칸 레이아웃을 쓴다.
const webWideBreakpoint = 1000.0;

/// 웹이고 화면 폭이 넓으면 true.
bool useWideWeb(BuildContext context, WidgetRef ref) =>
    ref.watch(isWebProvider) && MediaQuery.sizeOf(context).width >= webWideBreakpoint;
