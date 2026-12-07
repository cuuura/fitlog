// v1.2 3차 잔여: 운동 알림을 누르면 앱이 떠 있을 때도, 꺼져 있다가 알림으로 열릴 때도 항상 홈(오늘 탭)으로 연다.
// 플러그인 initialize(응답 콜백)는 휴식 타이머 알림이 소유하므로, 그쪽이 이 인터페이스를 구현해 탭을 알려 준다.
import 'package:go_router/go_router.dart';

import '../routes.dart';

/// 운동 알림 payload(reminder_scheduler.dart의 LocalReminderScheduler.payload와 같은 값).
const reminderNotificationPayload = 'reminder';

/// 휴식 타이머 알림(진행 중·종료·10초 전) payload. 누르면 진행 중 세션 화면으로 간다.
const restTimerNotificationPayload = 'rest_timer';

/// 알림 본문 탭을 알려 주는 쪽. 액션 버튼(+30초 등)은 해당하지 않는다.
abstract interface class NotificationTapSource {
  /// 플러그인을 초기화하고 [handler]를 등록한다.
  /// 알림을 눌러 앱이 시작(콜드 스타트)됐다면 그 알림의 payload로 [handler]를 한 번 바로 부른다.
  Future<void> listen(void Function(String? payload) handler);
}

/// 탭된 알림이 운동 알림이면 홈(오늘 탭)으로 보낸다.
/// 휴식 타이머 알림이면 진행 중 세션이 있고 세션 화면이 아직 맨 위가 아닐 때만 세션 화면을 연다.
/// 그 밖의 알림은 아무것도 하지 않는다.
void routeNotificationTap(GoRouter router, String? payload, {bool sessionActive = false}) {
  if (payload == reminderNotificationPayload) {
    router.go(Routes.home);
  } else if (payload == restTimerNotificationPayload && sessionActive) {
    final path = router.state.uri.path;
    // 세션 화면이거나 그 위의 하위 화면(종목 고르기 등)이면 이미 세션 안이다.
    if (path == Routes.session || path.startsWith('${Routes.session}/')) return;
    router.push(Routes.session);
  }
}
