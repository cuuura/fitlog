// PRG-10 '원판 표기' 설정. 기기에만 저장한다(shared_preferences). 기본 켬.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const plateDisplayKey = 'plateDisplay.v1';

class PlateDisplayController extends Notifier<bool> {
  @override
  bool build() {
    Future.microtask(_load);
    return true;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getBool(plateDisplayKey);
      if (v != null && ref.mounted) state = v;
    } catch (_) {}
  }

  Future<void> set(bool on) async {
    state = on;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(plateDisplayKey, on);
    } catch (_) {}
  }
}

final plateDisplayProvider = NotifierProvider<PlateDisplayController, bool>(PlateDisplayController.new);
