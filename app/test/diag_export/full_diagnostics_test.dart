import 'dart:convert';

import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/auth/auth_controller.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/domain/repositories.dart';
import 'package:fitlog/features/export/export_saver.dart';
import 'package:fitlog/features/settings/full_diagnostics.dart';
import 'package:fitlog/features/settings/settings_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../b1/helpers.dart';

class _Saver implements ExportSaver {
  final saved = <({String fileName, String content, String mimeType})>[];
  @override
  Future<void> save({required String fileName, required String content, required String mimeType}) async =>
      saved.add((fileName: fileName, content: content, mimeType: mimeType));
}

Instance _inst(String id, InstanceStatus status, {String name = '5x5'}) => Instance(
  id: id,
  programId: 'p-$id',
  name: name,
  status: status,
  skipPolicy: SkipPolicy.SHIFT,
  startDate: DateTime(2026, 12, 7),
  state: const InstanceState(),
  definition: const {
    'days': [
      {'key': 'A', 'weekday': 'MON'},
      {'key': 'B'},
    ],
  },
);

PlannedWorkout _pw(String inst, int seq) => PlannedWorkout(
  instanceId: inst,
  planSeq: seq,
  dayIndex: 0,
  dayKey: 'A',
  dayName: 'A',
  week: 1,
  cycle: 1,
  exercises: const [],
);

void main() {
  test('전체 진단 정보: 앱·서버·동기화·프로그램 전부를 담고 프로그램별 중복 필드는 뺀다', () {
    final m = buildFullDiagnostics(
      now: DateTime(2026, 12, 8, 7, 30),
      apiBaseUrl: 'http://x',
      platform: 'android',
      locale: 'ko',
      serverVersion: 'abc123',
      sync: const SyncStatus(pending: 2, lastError: 'boom'),
      instances: [
        InstanceDiagInput(instance: _inst('i1', InstanceStatus.ACTIVE), plan: [for (var n = 1; n <= 10; n++) _pw('i1', n)]),
        InstanceDiagInput(instance: _inst('i2', InstanceStatus.PAUSED), error: 'plan: 500'),
      ],
    );
    final back = jsonDecode(fullDiagnosticsJson(m)) as Map<String, dynamic>;
    expect(back['kind'], 'fitlog-diagnostics');
    expect(back['app']['apiBaseUrl'], 'http://x');
    expect(back['app']['platform'], 'android');
    expect(back['server']['version'], 'abc123');
    expect(back['sync']['pending'], 2);
    expect(back['activeSession'], isNull);
    expect(back['instanceCount'], 2);
    final list = back['instances'] as List;
    expect(list[0]['instance']['id'], 'i1');
    expect(list[0]['instance']['weekdays'], ['MON', null]);
    expect((list[0]['plan'] as List).length, 8);
    expect((list[0] as Map).containsKey('apiBaseUrl'), isFalse);
    expect((list[0] as Map).containsKey('copiedAt'), isFalse);
    expect(list[1]['instance']['status'], 'PAUSED');
    expect(list[1]['error'], 'plan: 500');
    expect(back.containsKey('instancesError'), isFalse);
  });

  group('설정 화면 "진단 정보 내보내기"', () {
    setUp(() => SharedPreferences.setMockInitialValues({settingsCacheKey: jsonEncode(const Settings().toJson())}));

    Future<(MemoryProgramRepository, _Saver)> pump(WidgetTester tester) async {
      final repo = MemoryProgramRepository();
      repo.instances['i1'] = _inst('i1', InstanceStatus.ACTIVE, name: 'Balanced');
      repo.instances['i2'] = _inst('i2', InstanceStatus.PAUSED);
      repo.instances['i3'] = _inst('i3', InstanceStatus.FINISHED);
      repo.plans['i1'] = [_pw('i1', 1), _pw('i1', 2)];
      final saver = _Saver();
      final c = authContainer(
        adapter: FakeAdapter((o) => errorBody(500, 'X')),
        extra: [
          authControllerProvider.overrideWith(() => FixedAuth(AuthStatus.signedOut)),
          programRepositoryProvider.overrideWithValue(repo),
          sessionRepositoryProvider.overrideWithValue(MemorySessionRepository(now: () => DateTime.utc(2026, 12, 17))),
          exportSaverProvider.overrideWithValue(saver),
          serverVersionReaderProvider.overrideWithValue(() async => 'sha-1'),
        ],
      );
      await tester.pumpWidget(containerApp(c, const SettingsPage()));
      await tester.pump();
      final tile = find.byKey(const Key('diagExportTile'));
      await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(tile);
      await tester.pump();
      await tester.tap(tile);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      return (repo, saver);
    }

    testWidgets('진행 중·멈춘 프로그램만 모아 파일로 내보낸다', (tester) async {
      final (_, saver) = await pump(tester);
      expect(find.byKey(const Key('diagExportReady')), findsOneWidget);
      expect(find.textContaining('프로그램 2개'), findsOneWidget);
      await tester.tap(find.byKey(const Key('diagExportShare')));
      await tester.pumpAndSettle();
      expect(saver.saved, hasLength(1));
      expect(saver.saved.single.fileName, matches(RegExp(r'^fitlog-diagnostics-\d{8}-\d{4}\.json$')));
      final back = jsonDecode(saver.saved.single.content) as Map<String, dynamic>;
      expect(back['server']['version'], 'sha-1');
      expect([for (final i in back['instances'] as List) i['instance']['id']], ['i1', 'i2']);
      expect((back['instances'][0]['plan'] as List).length, 2);
      // 토큰·계정 정보가 들어갈 자리가 없다.
      final text = saver.saved.single.content.toLowerCase();
      for (final w in ['token', 'password', 'email', 'username', 'authorization']) {
        expect(text.contains(w), isFalse, reason: w);
      }
      expect(find.byKey(const Key('diagExportShare')), findsNothing); // 닫혔다
    });

    testWidgets('복사하면 클립보드에 들어가고 안내가 뜬다', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      await pump(tester);
      await tester.tap(find.byKey(const Key('diagExportCopy')));
      await tester.pumpAndSettle();
      expect(copied, contains('"fitlog-diagnostics"'));
      expect(find.text('진단 정보를 복사했어요'), findsOneWidget);
    });

    testWidgets('360x780, 글자 1.3배에서 넘치지 않는다', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await pump(tester);
      expect(find.byKey(const Key('diagExportReady')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
