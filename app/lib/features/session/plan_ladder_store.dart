// v1.2 W1: 맨몸 사다리 단계 표시('푸시업 · 2/3단계', 요약의 '다음엔 …')를 앱을 껐다 켜도 유지하려고
// 세션 시작 때의 단계 맵을 기기 저장소(SharedPreferences)에 둔다. 최근 [keep]개 세션만 남긴다.
// 서버 계획은 세션이 끝나면 다음 회차로 넘어가 '시작 때의 단계'를 잃기 때문에 서버에서 다시 받지 않는다.
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/program_dto.dart';

class PlanLadderStore {
  const PlanLadderStore._();
  static const prefsKey = 'plan_ladders_v1';
  static const keep = 20;

  static Future<Map<String, Object?>> _readAll() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(prefsKey);
      if (raw == null) return {};
      final d = jsonDecode(raw);
      return d is Map ? d.cast<String, Object?>() : {};
    } catch (_) {
      return {};
    }
  }

  /// 단계 맵(lift 키 → 단계)을 세션 id로 저장한다. 비어 있으면 저장하지 않는다.
  static Future<void> save(String sessionId, Map<String, PlannedLadder> ladders) async {
    if (ladders.isEmpty) return;
    try {
      final all = await _readAll();
      all.remove(sessionId);
      all[sessionId] = {for (final e in ladders.entries) e.key: e.value.toJson()};
      while (all.length > keep) {
        all.remove(all.keys.first);
      }
      final p = await SharedPreferences.getInstance();
      await p.setString(prefsKey, jsonEncode(all));
    } catch (_) {}
  }

  /// 저장된 단계 맵. 없거나 읽지 못하면 null.
  static Future<Map<String, PlannedLadder>?> load(String sessionId) async {
    final m = (await _readAll())[sessionId];
    if (m is! Map) return null;
    try {
      return {for (final e in m.entries) e.key as String: PlannedLadder.fromJson((e.value as Map).cast())};
    } catch (_) {
      return null;
    }
  }
}
