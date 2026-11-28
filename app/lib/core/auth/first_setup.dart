// 첫 설정 화면(키·체중·3대 1RM) 표시 조건(body-strength.md §6): 로그인(동의 포함) 직후 한 번.
// 로그인한 세션에서만 '대기' 표시가 서고(토큰 복원으로는 서지 않는다), 계정마다 본 적이 있으면 로컬 플래그로 막는다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FirstSetupPending extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}

final firstSetupPendingProvider = NotifierProvider<FirstSetupPending, bool>(FirstSetupPending.new);

String _key(String userId) => 'firstSetup.seen.$userId';

Future<bool> firstSetupSeen(String userId) async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_key(userId)) ?? false;
  } catch (_) {
    return false;
  }
}

Future<void> markFirstSetupSeen(String userId) async {
  try {
    await (await SharedPreferences.getInstance()).setBool(_key(userId), true);
  } catch (_) {}
}
