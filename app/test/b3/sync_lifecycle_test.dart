import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/data/sync/sync_lifecycle.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixed_providers.dart';
import 'fake_server.dart';

class _CountingSettings extends FixedSettings {
  int refreshes = 0;
  @override
  Future<void> refreshFromServer() async => refreshes++;
}

void main() {
  testWidgets('앱 시작·포그라운드 복귀·네트워크 복구에서 syncNow', (tester) async {
    final spy = SpySync();
    final settings = _CountingSettings();
    final net = StreamController<List<ConnectivityResult>>();
    addTearDown(net.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncServiceProvider.overrideWithValue(spy),
          settingsProvider.overrideWith(() => settings),
          exerciseRepositoryProvider.overrideWithValue(MemoryExerciseRepository()),
          connectivityStreamProvider.overrideWithValue(net.stream),
          authControllerProvider.overrideWith(() => FixedAuthStatus(AuthStatus.signedIn)),
        ],
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: SyncLifecycle(child: SizedBox()),
        ),
      ),
    );
    await tester.pump();
    expect(spy.syncNows, 1, reason: '앱 시작');
    expect(settings.refreshes, 1, reason: '앱 시작 시 설정 갱신');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(spy.syncNows, 2, reason: '포그라운드 복귀');
    expect(settings.refreshes, 2, reason: '복귀 시 설정 갱신');

    net.add([ConnectivityResult.none]);
    await tester.pump();
    expect(spy.syncNows, 2);
    net.add([ConnectivityResult.wifi]);
    await tester.pump();
    expect(spy.syncNows, 3, reason: '네트워크 복구');
    expect(settings.refreshes, 3, reason: '네트워크 복구 시 설정 갱신');
  });
}
