// v1.2 3차 잔여: 운동 알림을 누르면 앱이 떠 있을 때도, 꺼져 있다가 알림으로 열릴 때도 항상 홈(오늘 탭)으로 연다.
// 플러그인 initialize(응답 콜백)는 휴식 타이머 알림이 소유하므로, 그쪽이 이 인터페이스를 구현해 탭을 알려 준다.
import 'package:go_router/go_router.dart';

import '../routes.dart';

/// 운동 알림 payload(reminder_scheduler.dart의 LocalReminderScheduler.payload와 같은 값).
const reminderNotificationPayload = 'reminder';

/// 알림 본문 탭을 알려 주는 쪽. 액션 버튼(+30초 등)은 해당하지 않는다.
abstract interface class NotificationTapSource {
  /// 플러그인을 초기화하고 [handler]를 등록한다.
  /// 알림을 눌러 앱이 시작(콜드 스타트)됐다면 그 알림의 payload로 [handler]를 한 번 바로 부른다.
  Future<void> listen(void Function(String? payload) handler);
}

/// 탭된 알림이 운동 알림이면 홈(오늘 탭)으로 보낸다. 운동 알림이 아니면 아무것도 하지 않는다.
void routeNotificationTap(GoRouter router, String? payload) {
  if (payload == reminderNotificationPayload) router.go(Routes.home);
}
