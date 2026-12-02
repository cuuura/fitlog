// 운동 중 화면 '보기' 설정: 목록(기본) / 한 종목씩. 기기에만 저장한다(shared_preferences).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const sessionViewModeKey = 'sessionViewMode.v1';

enum SessionViewMode { list, single }

class SessionViewModeController extends Notifier<SessionViewMode> {
  bool _touched = false;

  @override
  SessionViewMode build() {
    Future.microtask(_load);
    return SessionViewMode.list;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(sessionViewModeKey);
      if (_touched || !ref.mounted) return;
      if (v == SessionViewMode.single.name) state = SessionViewMode.single;
    } catch (_) {}
  }

  Future<void> set(SessionViewMode mode) async {
    _touched = true;
    state = mode;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(sessionViewModeKey, mode.name);
    } catch (_) {}
  }
}

final sessionViewModeProvider =
    NotifierProvider<SessionViewModeController, SessionViewMode>(SessionViewModeController.new);
