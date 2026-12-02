// contracts/v1.2/location-uses-bundle1.md 앱 행(3-2, 4, 6절): 기록 목록·상세의 장소 표시, 장소 필터, 기록 수정에서 장소·기구 고치기,
// 운동 중 '기구 지정 안 함'은 장소를 바꿔도 되살리지 않기, 웹 기록 표 장소·기구 열/필터/CSV.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/clock.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/core/theme.dart';
import 'package:fitlog/data/memory/memory_repositories.dart';
import 'package:fitlog/data/providers.dart';
import 'package:fitlog/features/history/session_location_label.dart';
import 'package:fitlog/features/session/session_controller.dart';
import 'package:fitlog/features/web/table/web_history_table.dart';
import 'package:fitlog/features/web/table/web_table_logic.dart';
import 'package:fitlog/features/export/export_saver.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_env.dart';
import '../support/fixed_providers.dart';

GymMachine _m(String id, String name, {List<String> ex = const []}) => GymMachine(id: id, name: name, exerciseIds: ex, position: 0);

List<GymLocation> _gyms() => [
  GymLocation(id: 'gA', name: '짐박스 강남', isDefault: true, machines: [_m('mA1', 'MAG 그립 머신', ex: [squat.id])]),
  GymLocation(id: 'gB', name: '회사 피트니스', machines: [_m('mB1', '케이블 스테이션', ex: [squat.id])]),
];

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await settle(t);
}

class _Saver implements ExportSaver {
  final saved = <String>[];
  @override
  Future<void> save({required String fileName, required String content, required String mimeType}) async => saved.add(content);
}

void main() {
  final l = AppLocalizationsKo();

  group('장소 표시 문구', () {
    final gyms = _gyms();
    test('내 장소면 이름, 지워진 장소는 이름(삭제됨), 이름을 모르면 삭제된 장소', () {
      expect(sessionLocationLabel(l, locationId: 'gA', locations: gyms), (text: '짐박스 강남', deleted: false));
      expect(
        sessionLocationLabel(l, locationId: 'gX', serverName: '옛 짐', serverDeleted: true, locations: gyms),
        (text: '옛 짐(삭제됨)', deleted: true),
      );
      expect(sessionLocationLabel(l, locationId: 'gX', locations: gyms), (text: '삭제된 장소', deleted: true));
      expect(sessionLocationLabel(l, locationId: null, locations: gyms), isNull);
      // 장소 목록을 못 읽었으면 지워졌는지 모른다: 서버가 준 이름만.
      expect(sessionLocationLabel(l, locationId: 'gX', locations: const []), isNull);
      expect(sessionLocationLabel(l, locationId: 'gX', serverName: '짐', locations: const []), (text: '짐', deleted: false));
    });

    test('서버 요약·상세 JSON 의 장소 필드를 읽는다', () {
      final sum = SessionSummary.fromJson({
        'id': 's',
        'startedAt': '2026-11-20T01:00:00Z',
        'tz': 'Asia/Seoul',
        'exerciseCount': 1,
        'setCount': 2,
        'totalVolumeKg': 10,
        'locationId': 'gA',
        'locationName': '짐박스 강남',
        'locationDeleted': true,
      });
      expect((sum.locationId, sum.locationName, sum.locationDeleted), ('gA', '짐박스 강남', true));
      final s = Session.fromJson({
        'id': 's',
        'startedAt': '2026-11-20T01:00:00Z',
        'tz': 'Asia/Seoul',
        'locationId': 'gA',
        'locationName': '옛 짐',
        'locationDeleted': true,
      });
      expect((s.locationName, s.locationDeleted), ('옛 짐', true));
      // 읽기 전용 필드는 보내지 않는다.
      expect(s.toJson().containsKey('locationName'), isFalse);
    });
  });

  group('기록 목록·상세·필터', () {
    late AppEnv env;
    late String s1, s2, s3;

    Future<String> done(DateTime at, String? loc) async {
      final s = await finishedSession(env, at, lifts: [(squat.id, [(60, 5)])]);
      if (loc != null) await env.sessions.setSessionLocation(s.id, loc);
      return s.id;
    }

    setUp(() async {
      env = AppEnv(settings: const Settings(currentLocationId: 'gA'));
      env.locations.items.addAll(_gyms());
      s1 = await done(DateTime.utc(2026, 11, 20, 1), 'gA');
      s2 = await done(DateTime.utc(2026, 11, 21, 1), 'gX'); // 지워진 장소
      s3 = await done(DateTime.utc(2026, 11, 22, 1), null);
    });

    testWidgets('목록 행에 📍 장소 이름, 지워진 장소는 "삭제된 장소", 장소 없는 세션은 줄이 없다', (t) async {
      await env.pump(t, initial: Routes.history);
      expect(find.descendant(of: find.byKey(Key('history-$s1')), matching: find.text('📍 짐박스 강남')), findsOneWidget);
      expect(find.descendant(of: find.byKey(Key('history-$s2')), matching: find.text('📍 삭제된 장소')), findsOneWidget);
      expect(find.descendant(of: find.byKey(Key('history-$s3')), matching: find.byKey(const Key('session-location-line'))), findsNothing);
    });

    testWidgets('장소 필터 칩: 전체 / 각 장소 / 장소 없음(로컬 DB)', (t) async {
      await env.pump(t, initial: Routes.history);
      expect(find.byKey(const Key('hist-loc-all')), findsOneWidget);
      expect(find.byKey(const Key('hist-loc-gA')), findsOneWidget);
      expect(find.byKey(const Key('hist-loc-gB')), findsOneWidget);
      expect(find.byKey(const Key('hist-loc-none')), findsOneWidget);
      for (final id in [s1, s2, s3]) {
        expect(find.byKey(Key('history-$id')), findsOneWidget);
      }
      await _tap(t, 'hist-loc-gA');
      expect(find.byKey(Key('history-$s1')), findsOneWidget);
      expect(find.byKey(Key('history-$s2')), findsNothing);
      expect(find.byKey(Key('history-$s3')), findsNothing);
      await _tap(t, 'hist-loc-none');
      expect(find.byKey(Key('history-$s3')), findsOneWidget);
      expect(find.byKey(Key('history-$s1')), findsNothing);
      await _tap(t, 'hist-loc-all');
      expect(find.byKey(Key('history-$s1')), findsOneWidget);
      expect(find.byKey(Key('history-$s2')), findsOneWidget);
    });

    testWidgets('세션 상세 머리에 📍 장소 이름', (t) async {
      await env.pump(t, initial: Routes.sessionDetail(s1));
      expect(find.text('📍 짐박스 강남'), findsOneWidget);
    });

    test('저장소 장소 필터: 장소 id / none', () async {
      expect((await env.sessions.watchRecentSessions(locationFilter: 'gA').first).map((s) => s.id), [s1]);
      expect((await env.sessions.watchRecentSessions(locationFilter: 'none').first).map((s) => s.id), [s3]);
      expect((await env.sessions.watchRecentSessions().first), hasLength(3));
    });
  });

  group('기록 수정', () {
    late AppEnv env;
    late String sid;

    setUp(() async {
      env = AppEnv(settings: const Settings(currentLocationId: 'gA'));
      env.locations.items.addAll(_gyms());
      final s = await finishedSession(env, DateTime.utc(2026, 11, 20, 1), lifts: [(squat.id, [(60, 5), (62.5, 5)])]);
      sid = s.id;
      await env.sessions.setSessionLocation(sid, 'gA');
      final se = (await env.sessions.watchSession(sid).first)!.exercises.single;
      await env.sessions.setExerciseMachine(se.id, machineId: 'mA1', machineName: 'MAG 그립 머신');
    });

    Future<Session> cur() async => (await env.sessions.watchSession(sid).first)!;

    testWidgets('장소 줄 → 시트에서 다른 장소: locationId 가 바뀌고 무게·기구는 그대로, 보내는 JSON 에 키가 있다', (t) async {
      await env.pump(t, initial: Routes.sessionEdit(sid));
      expect(find.descendant(of: find.byKey(const Key('edit-location')), matching: find.text('짐박스 강남')), findsOneWidget);
      await _tap(t, 'edit-location');
      await _tap(t, 'edit-location-gB');
      await _tap(t, 'edit-location-submit');
      final s = await cur();
      expect(s.locationId, 'gB');
      expect(s.exercises.single.sets.map((w) => w.weightKg), [60, 62.5]);
      expect(s.exercises.single.machineId, 'mA1');
      expect(s.toJson()['locationId'], 'gB');
      // 다른 헬스장 기구는 그대로 두고 칩에 표시한다.
      expect(
        find.descendant(
          of: find.byKey(Key('edit-ex-machine-chip-${s.exercises.single.id}')),
          matching: find.textContaining('다른 헬스장'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('"장소 없음"을 고르면 locationId 가 null 이고 키는 그대로 보낸다', (t) async {
      await env.pump(t, initial: Routes.sessionEdit(sid));
      await _tap(t, 'edit-location');
      await _tap(t, 'edit-location-none');
      await _tap(t, 'edit-location-submit');
      final s = await cur();
      expect(s.locationId, isNull);
      expect(s.toJson().containsKey('locationId'), isTrue);
      expect(s.exercises.single.sets.map((w) => w.weightKg), [60, 62.5]);
      expect(find.descendant(of: find.byKey(const Key('edit-location')), matching: find.text('장소 없음')), findsOneWidget);
    });

    testWidgets('종목 기구 칩 → 그 세션 장소의 기구를 고르면 기구만 바뀌고 무게는 그대로', (t) async {
      await env.pump(t, initial: Routes.sessionEdit(sid));
      final se = (await cur()).exercises.single;
      await env.sessions.setSessionLocation(sid, 'gB');
      await settle(t);
      await _tap(t, 'edit-ex-machine-chip-${se.id}');
      await _tap(t, 'machine-pick-mB1');
      await _tap(t, 'machine-pick-submit');
      final s = await cur();
      expect(s.exercises.single.machineId, 'mB1');
      expect(s.exercises.single.machineName, '케이블 스테이션');
      expect(s.exercises.single.sets.map((w) => w.weightKg), [60, 62.5]);
      expect(s.locationId, 'gB');
    });
  });

  group('기구 지정 안 함은 장소를 바꿔도 되살리지 않는다', () {
    late AppEnv env;

    Future<void> seed() async {
      env.locations.items.addAll(_gyms());
      final s = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
      final se = await env.sessions.addExercise(s.id, squat.id, machineId: 'mA1', machineName: 'MAG 그립 머신');
      await env.sessions.addSet(se.id, WorkoutSet(id: 'w0', position: 0, weightKg: 60, reps: 10));
    }

    setUp(() => env = AppEnv(settings: const Settings(currentLocationId: 'gA')));

    Future<Session> active() async => (await env.sessions.watchActiveSession().first)!;

    testWidgets('명시적으로 고른 카드는 장소를 바꿔도 비어 있다(대조: 안 고르면 자동 선택)', (t) async {
      await seed();
      await env.pump(t, initial: Routes.session);
      final se = (await active()).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-none');
      await _tap(t, 'machine-pick-submit');
      expect((await active()).exercises.single.machineId, isNull);
      await _tap(t, 'session-location-chip');
      await _tap(t, 'switch-location-gB');
      final s = await active();
      expect(s.locationId, 'gB');
      // 회사 피트니스에는 연결 기구가 하나뿐이지만 사용자가 '지정 안 함'을 골랐으므로 그대로 비어 있다.
      expect(s.exercises.single.machineId, isNull);
      expect(env.container.read(explicitNoMachineProvider), contains(se.id));
    });

    testWidgets('기구를 다시 고르면 표시가 풀린다', (t) async {
      await seed();
      await env.pump(t, initial: Routes.session);
      final se = (await active()).exercises.single;
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-none');
      await _tap(t, 'machine-pick-submit');
      await _tap(t, 'machine-chip-${se.id}');
      await _tap(t, 'machine-pick-mA1');
      await _tap(t, 'machine-pick-submit');
      expect(env.container.read(explicitNoMachineProvider), isNot(contains(se.id)));
      expect((await active()).exercises.single.machineId, 'mA1');
    });
  });

  group('웹 기록 표: 장소·기구 열', () {
    Session sess(String id, DateTime at, {String? loc, String? locName, bool deleted = false, String? machine}) => Session(
      id: id,
      startedAt: at,
      endedAt: at.add(const Duration(hours: 1)),
      tz: 'Asia/Seoul',
      locationId: loc,
      locationName: locName,
      locationDeleted: deleted,
      exercises: [
        SessionExercise(
          id: 'se-$id',
          exerciseId: 'bench',
          position: 0,
          machineName: machine,
          sets: [WorkoutSet(id: 'w$id', position: 0, weightKg: 60, reps: 5, completedAt: at)],
        ),
      ],
    );

    List<TableSetRow> rows() => buildTableRows(
      [
        sess('a', DateTime.utc(2026, 11, 1), loc: 'gA', machine: '스미스'),
        sess('b', DateTime.utc(2026, 11, 2), loc: 'gX', locName: '옛 짐', deleted: true),
        sess('c', DateTime.utc(2026, 11, 3)),
      ],
      formula: E1rmFormula.EPLEY,
      exerciseName: (_) => '벤치프레스',
      exerciseType: (_) => ExerciseType.BARBELL,
      locationText: (s) => switch (s.locationId) {
        'gA' => '짐박스 강남',
        'gX' => '옛 짐(삭제됨)',
        _ => '',
      },
    );

    test('행에 장소·기구 글자, 장소 거르기(장소 id / 없음)', () {
      final r = rows();
      final today = DateTime(2026, 12, 1);
      const all = TablePeriod.all;
      expect(r.map((e) => e.locationText), ['짐박스 강남', '옛 짐(삭제됨)', '']);
      expect(r.map((e) => e.machineName), ['스미스', '', '']);
      expect(filterRows(r, const TableFilter(period: all, locationKey: 'gA'), today).map((e) => e.sessionId), ['a']);
      expect(filterRows(r, const TableFilter(period: all, locationKey: noLocationKey), today).map((e) => e.sessionId), ['c']);
      expect(filterRows(r, const TableFilter(period: all), today), hasLength(3));
    });

    test('CSV: 세션 다음에 장소, 종목 다음에 기구 열', () {
      final csv = buildTableCsv(
        rows(),
        headers: ['날짜', '세션', '장소', '종목', '기구'],
        sessionLabel: (_) => '자유 운동',
        unitOf: (_) => WeightUnit.KG,
        prLabel: 'PR',
        warmupLabel: 'W',
      );
      expect(csv, contains('2026-11-01,자유 운동,짐박스 강남,벤치프레스,스미스,1,60,kg,5,'));
      expect(csv, contains('2026-11-02,자유 운동,옛 짐(삭제됨),벤치프레스,,1,'));
      expect(csv, contains('2026-11-03,자유 운동,,벤치프레스,,1,'));
    });

    testWidgets('표에 장소·기구 열과 장소 필터, CSV 머리', (t) async {
      t.view.physicalSize = const Size(1800, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final locs = MemoryLocationRepository()..items.addAll(_gyms());
      final saver = _Saver();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 1)),
            settingsProvider.overrideWith(() => FixedSettings(const Settings())),
            sessionRepositoryProvider.overrideWithValue(MemorySessionRepository()),
            locationRepositoryProvider.overrideWithValue(locs),
            exerciseRepositoryProvider.overrideWithValue(
              MemoryExerciseRepository(seed: [exercise('bench', '벤치프레스', ExerciseType.BARBELL, Muscle.CHEST)]),
            ),
            exportSaverProvider.overrideWithValue(saver),
            webTableSessionsProvider.overrideWith(
              (ref) => Stream.value([
                sess('a', DateTime.utc(2026, 11, 25), loc: 'gA', machine: '스미스'),
                sess('c', DateTime.utc(2026, 11, 26)),
              ]),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: const Scaffold(body: WebHistoryTable()),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('web-table-sort-location')), findsOneWidget);
      expect(find.byKey(const Key('web-table-sort-machine')), findsOneWidget);
      expect(find.text('짐박스 강남'), findsOneWidget);
      expect(find.text('스미스'), findsOneWidget);
      expect(find.text('세트 2개'), findsOneWidget);
      await t.tap(find.byKey(const Key('web-table-location')));
      await t.pumpAndSettle();
      await t.tap(find.text('장소 없음').last);
      await t.pumpAndSettle();
      expect(find.text('세트 1개'), findsOneWidget);
      await t.tap(find.byKey(const Key('web-table-csv')));
      await t.pumpAndSettle();
      expect(saver.saved.single, contains('날짜,세션·프로그램,장소,종목,기구,'));
    });
  });
}
