// 휴식 종료 알림음 설정(기기에만 저장). 소리 종류와 "무음·진동 모드에서도 울리기"(알람 스트림).
// 안드로이드 알림 채널은 한 번 만들면 소리를 바꿀 수 없어서, 선택마다 채널 id를 따로 쓴다([restDoneChannelId]).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'rest_timer_notifier.dart';

enum RestSound {
  device,
  beep,
  bell,
  chime,
  silent;

  /// res/raw 파일 이름(확장자 없음). 기기 기본·소리 없음은 null.
  String? get rawName => switch (this) {
    RestSound.beep => 'rest_beep',
    RestSound.bell => 'rest_bell',
    RestSound.chime => 'rest_chime',
    _ => null,
  };
}

const restSoundKey = 'restSound.v1';
const restSoundAlarmKey = 'restSoundAlarm.v1';

/// 예전(소리 선택 도입 전) 채널 id. 시작할 때 지운다.
const legacyRestDoneChannelId = 'rest_timer_done';
const restDoneChannelPrefix = 'rest_done_';

/// 종료 알림 채널(표시만, 소리·진동 없음). 소리·진동은 앱이 직접 낸다.
const restDoneQuietChannelId = 'rest_done_quiet';

class RestSoundSettings {
  final RestSound sound;

  /// 알람 스트림으로 재생(무음·진동 모드에서도 울림).
  final bool alarmStream;
  const RestSoundSettings({this.sound = RestSound.device, this.alarmStream = true});

  RestSoundSettings copyWith({RestSound? sound, bool? alarmStream}) =>
      RestSoundSettings(sound: sound ?? this.sound, alarmStream: alarmStream ?? this.alarmStream);

  String get channelId => restDoneChannelId(sound, alarmStream);

  @override
  bool operator ==(Object other) => other is RestSoundSettings && other.sound == sound && other.alarmStream == alarmStream;
  @override
  int get hashCode => Object.hash(sound, alarmStream);
}

String restDoneChannelId(RestSound sound, bool alarmStream) => '$restDoneChannelPrefix${sound.name}_${alarmStream ? 'alarm' : 'notif'}';

Future<RestSoundSettings> loadRestSoundSettings() async {
  try {
    final p = await SharedPreferences.getInstance();
    final name = p.getString(restSoundKey);
    final sound = RestSound.values.where((s) => s.name == name).firstOrNull ?? RestSound.device;
    return RestSoundSettings(sound: sound, alarmStream: p.getBool(restSoundAlarmKey) ?? true);
  } catch (_) {
    return const RestSoundSettings();
  }
}

Future<void> saveRestSoundSettings(RestSoundSettings s) async {
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString(restSoundKey, s.sound.name);
    await p.setBool(restSoundAlarmKey, s.alarmStream);
  } catch (_) {}
}

/// 설정 화면이 알림 쪽에 부탁하는 일. 알림 구현이 이 인터페이스도 구현하면 쓰고, 아니면 아무것도 하지 않는다.
abstract interface class RestSoundService {
  /// 설정이 바뀌었다: 더 쓰지 않는 종료 알림 채널을 지운다.
  Future<void> applySoundSettings(RestSoundSettings s);

  /// 고른 소리로 지금 바로 종료 알림을 띄운다(미리 듣기).
  Future<void> previewSound(RestSoundSettings s);
}

class _NoopSoundService implements RestSoundService {
  @override
  Future<void> applySoundSettings(RestSoundSettings s) async {}
  @override
  Future<void> previewSound(RestSoundSettings s) async {}
}

final restSoundServiceProvider = Provider<RestSoundService>((ref) {
  final n = ref.watch(restTimerNotifierProvider);
  return n is RestSoundService ? n as RestSoundService : _NoopSoundService();
});

class RestSoundController extends Notifier<RestSoundSettings> {
  @override
  RestSoundSettings build() {
    Future.microtask(_load);
    return const RestSoundSettings();
  }

  Future<void> _load() async {
    final s = await loadRestSoundSettings();
    if (ref.mounted && state == const RestSoundSettings()) state = s;
  }

  Future<void> _set(RestSoundSettings s) async {
    state = s;
    await saveRestSoundSettings(s);
    try {
      await ref.read(restSoundServiceProvider).applySoundSettings(s);
    } catch (_) {}
  }

  Future<void> setSound(RestSound v) => _set(state.copyWith(sound: v));
  Future<void> setAlarmStream(bool v) => _set(state.copyWith(alarmStream: v));

  Future<void> preview() async {
    try {
      await ref.read(restSoundServiceProvider).previewSound(state);
    } catch (_) {}
  }
}

final restSoundProvider = NotifierProvider<RestSoundController, RestSoundSettings>(RestSoundController.new);
