// 앱 전역 Provider를 테스트에서 고정하는 대역. 저장소·서버 없이 동작한다.
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/settings/settings_controller.dart';

class FixedAuthStatus extends AuthController {
  final AuthStatus initial;
  FixedAuthStatus(this.initial);
  @override
  AuthStatus build() => initial;
}

class FixedSettings extends SettingsController {
  final Settings initial;

  /// 있으면 [refreshFromServer]가 이 값으로 바꾼다(서버에만 값이 있는 새 기기 흉내). 없으면 아무것도 안 한다.
  final Settings? server;
  FixedSettings([this.initial = const Settings(), this.server]);
  @override
  Settings build() => initial;
  @override
  Future<void> refreshFromServer() async {
    if (server != null) state = server!;
  }
  @override
  Future<void> update(Settings next) async => state = next;
  /// 기구 4단계: 서버 호출 없이 상태만 바꾼다. 호출 기록은 [baseMachineCalls].
  final List<(String, String?)> baseMachineCalls = [];
  @override
  Future<void> setBaseMachine(String exerciseId, String? machineId) async {
    baseMachineCalls.add((exerciseId, machineId));
    final m = {...state.baseMachine};
    machineId == null ? m.remove(exerciseId) : m[exerciseId] = machineId;
    state = state.copyWith(baseMachine: m);
  }

  @override
  Future<void> setExerciseUnit(String exerciseId, WeightUnit unit) async {
    final m = {...state.exerciseUnits};
    unit == WeightUnit.KG ? m.remove(exerciseId) : m[exerciseId] = unit;
    state = state.copyWith(exerciseUnits: m);
  }
}
