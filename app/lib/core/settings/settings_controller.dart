// B1 소유. ACC-3 설정과 BDY-5 프로필(키·성별·생년). 다른 WP는 읽기만 한다:
//   final settings = ref.watch(settingsProvider);   // 항상 값이 있음(기본값부터 시작)
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_providers.dart';
import '../api/dto.dart';
import '../auth/auth_controller.dart';

const settingsCacheKey = 'settings.v1';

/// 시작 시 캐시(shared_preferences)에서 즉시 읽고, 로그인되면 서버 값으로 갱신한다.
/// [update]는 낙관적으로 반영하고 서버 저장이 실패하면 되돌린 뒤 예외를 던진다.
class SettingsController extends Notifier<Settings> {
  int _rev = 0;
  Future<void> _queue = Future.value();

  @override
  Settings build() {
    Future.microtask(_loadCache);
    ref.listen<AuthStatus>(authControllerProvider, (prev, next) {
      if (next == AuthStatus.signedIn && prev != AuthStatus.signedIn) {
        unawaited(refreshFromServer());
      } else if (next == AuthStatus.signedOut && prev != null && prev != AuthStatus.unknown) {
        _reset();
      }
    }, fireImmediately: true);
    return const Settings();
  }

  Future<void> _loadCache() async {
    final rev = _rev;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(settingsCacheKey);
      if (raw == null || !ref.mounted || rev != _rev) return;
      state = Settings.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
    } catch (_) {}
  }

  Future<void> _saveCache(Settings s) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(settingsCacheKey, jsonEncode(s.toJson()));
    } catch (_) {}
  }

  Future<void> _reset() async {
    _rev++;
    state = const Settings();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(settingsCacheKey);
    } catch (_) {}
  }

  /// 서버 값으로 갱신. 그 사이 사용자가 바꾼 값이 있으면 덮어쓰지 않는다. 실패는 무시한다(캐시 유지).
  Future<void> refreshFromServer() async {
    // 저장 중인 사용자 변경이 있으면 끝난 뒤에 읽는다(서버의 옛 값이 낙관적 값을 덮지 않게).
    await _queue;
    final rev = _rev;
    try {
      final s = await ref.read(apiClientProvider).getSettings();
      if (!ref.mounted || rev != _rev) return;
      _rev++; // 아직 안 끝난 캐시 로드가 서버 값을 덮어쓰지 않게 한다.
      state = s;
      await _saveCache(s);
    } catch (_) {}
  }

  /// 낙관적 갱신. 서버 저장 실패 시 이전 값으로 되돌리고 예외([ApiException] 등)를 다시 던진다.
  Future<void> update(Settings next) {
    final prev = state;
    final rev = ++_rev;
    state = next;
    // 요청 순서를 지키려고 직렬화한다.
    final run = _queue.then((_) async {
      await _saveCache(next);
      try {
        await ref.read(apiClientProvider).putSettings(next);
      } catch (_) {
        if (ref.mounted && _rev == rev) {
          state = prev;
          await _saveCache(prev);
        }
        rethrow;
      }
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// 운동별 단위 낙관적 변경 + merge-patch PUT. 실패하면 그 키만 이전 값으로 되돌리고 예외를 다시 던진다.
  Future<void> setExerciseUnit(String exerciseId, WeightUnit unit) {
    final before = state.exerciseUnits[exerciseId];
    if ((before ?? WeightUnit.KG) == unit) return Future.value();
    Settings withUnit(WeightUnit? u) {
      final m = {...state.exerciseUnits};
      if (u == null || u == WeightUnit.KG) {
        m.remove(exerciseId);
      } else {
        m[exerciseId] = u;
      }
      return state.copyWith(exerciseUnits: m);
    }

    _rev++;
    state = withUnit(unit);
    final saved = state;
    final run = _queue.then((_) async {
      await _saveCache(saved);
      try {
        await ref.read(apiClientProvider).putExerciseUnit(exerciseId, unit == WeightUnit.KG ? null : unit);
      } catch (_) {
        if (ref.mounted) {
          state = withUnit(before);
          await _saveCache(state);
        }
        rethrow;
      }
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// 종목별 중량 단계 저장(merge-patch). [profile]이 null이면 지운다.
  /// 서버 저장이 성공한 뒤에 로컬 상태·캐시를 갱신한다. 실패하면 예외를 던지고 상태는 그대로다.
  Future<void> setExerciseWeightStep(String exerciseId, WeightStepProfile? profile) {
    final run = _queue.then((_) async {
      await ref.read(apiClientProvider).putExerciseWeightStep(exerciseId, profile);
      if (!ref.mounted) return;
      _rev++;
      final m = {...state.exerciseWeightSteps};
      if (profile == null) {
        m.remove(exerciseId);
      } else {
        m[exerciseId] = profile;
      }
      state = state.copyWith(exerciseWeightSteps: m);
      await _saveCache(state);
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// v1.2 기구 4단계: 종목의 기준 기구 지정(merge-patch). [machineId]가 null이면 지정을 푼다.
  /// 서버 저장이 성공한 뒤에 로컬 상태·캐시를 갱신한다. 실패하면 예외를 던지고 상태는 그대로다.
  Future<void> setBaseMachine(String exerciseId, String? machineId) {
    final run = _queue.then((_) async {
      await ref.read(apiClientProvider).putBaseMachine(exerciseId, machineId);
      if (!ref.mounted) return;
      _rev++;
      final m = {...state.baseMachine};
      if (machineId == null) {
        m.remove(exerciseId);
      } else {
        m[exerciseId] = machineId;
      }
      state = state.copyWith(baseMachine: m);
      await _saveCache(state);
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// 종목별 무게 의미 덮어쓰기 저장(merge-patch). [meaning]은 'PER_HAND'|'ASSISTED'|'NORMAL', null이면 덮어쓰기를 지운다.
  /// 서버 저장이 성공한 뒤에 로컬 상태·캐시를 갱신한다. 실패하면 예외를 던지고 상태는 그대로다.
  Future<void> setExerciseWeightMeaning(String exerciseId, String? meaning) {
    final run = _queue.then((_) async {
      await ref.read(apiClientProvider).putExerciseWeightMeaning(exerciseId, meaning);
      if (!ref.mounted) return;
      _rev++;
      final m = {...state.exerciseWeightMeanings};
      if (meaning == null) {
        m.remove(exerciseId);
      } else {
        m[exerciseId] = meaning;
      }
      state = state.copyWith(exerciseWeightMeanings: m);
      await _saveCache(state);
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }
}

final settingsProvider = NotifierProvider<SettingsController, Settings>(SettingsController.new);

/// 종목의 중량 단계 프로필. 없으면 null(기존 반올림).
final exerciseWeightStepProvider = Provider.family<WeightStepProfile?, String?>(
  (ref, exerciseId) =>
      exerciseId == null ? null : ref.watch(settingsProvider.select((s) => s.exerciseWeightSteps[exerciseId])),
);

/// 운동의 표시 단위. id가 없거나 설정에 없으면 KG. 저장·전송은 항상 kg.
final exerciseUnitProvider = Provider.family<WeightUnit, String?>(
  (ref, exerciseId) =>
      exerciseId == null ? WeightUnit.KG : ref.watch(settingsProvider.select((s) => s.exerciseUnits[exerciseId] ?? WeightUnit.KG)),
);
