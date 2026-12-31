// 회차 비교의 세트별 그래프 보기: 전체(무게 막대 + 횟수 숫자)·횟수·무게.
// 마지막에 고른 보기를 기기에만 기억한다(shared_preferences). 기본은 전체.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum CompareChartMode { all, reps, weight }

const compareChartModeKey = 'compareChartMode.v1';

class CompareChartModeController extends Notifier<CompareChartMode> {
  @override
  CompareChartMode build() {
    Future.microtask(_load);
    return CompareChartMode.all;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(compareChartModeKey);
      if (v == null || !ref.mounted) return;
      for (final m in CompareChartMode.values) {
        if (m.name == v) state = m;
      }
    } catch (_) {}
  }

  Future<void> set(CompareChartMode mode) async {
    state = mode;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(compareChartModeKey, mode.name);
    } catch (_) {}
  }
}

final compareChartModeProvider =
    NotifierProvider<CompareChartModeController, CompareChartMode>(CompareChartModeController.new);
