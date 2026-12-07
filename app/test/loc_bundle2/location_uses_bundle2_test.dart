// contracts/v1.2/location-uses-bundle2-3.md 앱 행: 홈·시작 미리보기 장소 칩, '지난번' 같은 기구·같은 장소 우선,
// '이 헬스장' 배지(규칙 A), 장소 복제. (1-4 프로그램 시작 화면 카드는 다른 스레드 몫이라 여기엔 없다.)
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/monday_first.dart' show appLocalizationsDelegates;
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/settings/settings_controller.dart';
import 'package:fitlog/features/exercise_picker/exercise_picker_page.dart';
import 'package:fitlog/features/locations/location_detail.dart';
import 'package:fitlog/features/locations/locations_logic.dart';
import 'package:fitlog/features/programs/recommended_accessories.dart';
import 'package:fitlog/features/programs/slot_ui.dart';
import 'package:fitlog/features/session/machine_picker.dart' show isOnlineProvider;
import 'package:fitlog/features/session/previous_match.dart';
import 'package:fitlog/features/session/start_preview_sheet.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_env.dart';

GymMachine _m(String id, String name, {List<String> ex = const []}) =>
    GymMachine(id: id, name: name, exerciseIds: ex, position: 0);

List<GymLocation> _gyms() => [
  GymLocation(id: 'gA', name: '짐박스 강남', isDefault: true, machines: [_m('mA1', 'MAG 그립 머신', ex: [squat.id])]),
  GymLocation(id: 'gB', name: '회사 피트니스', machines: [_m('mB1', '케이블 스테이션', ex: [bench.id])]),
];

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await settle(t);
}

/// 끝난 세션: 장소·기구를 붙여 둔다.
Future<Session> _done(AppEnv env, DateTime start, double w, {String? loc, String? machine}) async {
  env.now = start;
  final s = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: loc);
  final se = await env.sessions.addExercise(
    s.id,
    squat.id,
    machineId: machine,
    machineName: machine == null ? null : 'M',
  );
  await env.sessions.addSet(se.id, WorkoutSet(id: 'w-${s.id}', position: 0, weightKg: w, reps: 5, completedAt: start));
  env.now = start.add(const Duration(hours: 1));
  await env.sessions.endSession(s.id);
  return s;
}

void main() {
  group('규칙 A', () {
    final e = exercise('x', '벤치', ExerciseType.BARBELL, Muscle.CHEST)..equipment;
    final withEq = Exercise(
      id: 'x',
      nameKo: '벤치',
      type: ExerciseType.BARBELL,
      primaryMuscle: Muscle.CHEST,
      equipment: const ['BARBELL', 'BENCH'],
      builtIn: true,
      updatedAt: DateTime.utc(2026),
    );
    test('기구 연결 → MACHINE, 장비 충족 → EQUIPMENT, 장소 장비 비어 있으면 null', () {
      final machineLoc = GymLocation(id: 'g', name: 'g', machines: [_m('m', 'm', ex: ['x'])]);
      expect(atLocationOf(withEq, machineLoc), AtLocation.MACHINE);
      final eqLoc = const GymLocation(id: 'g', name: 'g', equipment: ['BARBELL', 'BENCH', 'RACK']);
      expect(atLocationOf(withEq, eqLoc), AtLocation.EQUIPMENT);
      expect(atLocationOf(withEq, const GymLocation(id: 'g', name: 'g', equipment: ['BARBELL'])), isNull);
      expect(atLocationOf(withEq, const GymLocation(id: 'g', name: 'g')), isNull);
      expect(atLocationOf(withEq, null), isNull);
      expect(atLocationOf(e, eqLoc), isNull); // 종목 장비가 비면 모름
    });

    test('exerciseAvailableAt: 기구가 연결되면 장비가 모자라도 가능(규칙 A), 나머지는 전과 같다', () {
      final loc = GymLocation(id: 'g', name: 'g', equipment: const ['DUMBBELL'], machines: [_m('m', 'm', ex: ['x'])]);
      expect(exerciseAvailableAt(withEq, loc), isTrue);
      expect(exerciseAvailableAt(withEq, const GymLocation(id: 'g', name: 'g', equipment: ['DUMBBELL'])), isFalse);
      expect(exerciseAvailableAt(withEq, const GymLocation(id: 'g', name: 'g')), isTrue);
      expect(exerciseAvailableAt(withEq, null), isTrue);
    });

    test('DTO: atLocation·machineNames 를 읽고, 없거나 모르는 값은 null/빈 목록', () {
      final a = AccessoryRecommendation.fromJson({
        'exerciseId': 'e',
        'atLocation': 'MACHINE',
        'machineNames': ['MAG', 3, 'Hammer'],
      });
      expect(a.atLocation, AtLocation.MACHINE);
      expect(a.machineNames, ['MAG', 'Hammer']);
      expect(AccessoryRecommendation.fromJson({'exerciseId': 'e'}).atLocation, isNull);
      expect(SlotCandidate.fromJson({'exerciseId': 'e', 'atLocation': 'EQUIPMENT'}).atLocation, AtLocation.EQUIPMENT);
      expect(SlotCandidate.fromJson({'exerciseId': 'e', 'atLocation': 'WHAT'}).atLocation, isNull);
      expect(SlotCandidate.fromJson({'exerciseId': 'e'}).machineNames, isEmpty);
    });
  });

  group("'지난번' 후보: 같은 기구 → 같은 장소 → 아무 곳", () {
    late AppEnv env;
    setUp(() => env = AppEnv());

    test('다른 장소 최신 기록보다 같은 기구 기록이 먼저', () async {
      await _done(env, DateTime.utc(2026, 11, 1, 1), 80, loc: 'gA', machine: 'mA1');
      await _done(env, DateTime.utc(2026, 11, 10, 1), 100, loc: 'gB');
      final r = await lastSetsPreferred(env.sessions, squat.id, machineId: 'mA1', locationId: 'gB');
      expect(r!.sets.single.weightKg, 80);
    });

    test('기구 기록이 없으면 같은 장소, 그것도 없으면 아무 곳', () async {
      await _done(env, DateTime.utc(2026, 11, 1, 1), 70, loc: 'gB');
      await _done(env, DateTime.utc(2026, 11, 5, 1), 90, loc: 'gA');
      await _done(env, DateTime.utc(2026, 11, 10, 1), 100);
      final same = await lastSetsPreferred(env.sessions, squat.id, machineId: 'mX', locationId: 'gB');
      expect(same!.sets.single.weightKg, 70);
      expect(same.locationId, 'gB');
      final any = await lastSetsPreferred(env.sessions, squat.id, machineId: 'mX', locationId: 'gZ');
      expect(any!.sets.single.weightKg, 100);
    });

    test('다른 장소 표시: 둘 다 장소가 있고 다를 때만', () {
      LastSets l(String? loc) => LastSets(sessionId: 's', startedAt: DateTime.utc(2026), sets: const [], locationId: loc);
      expect(lastFromOtherLocation(l('gA'), 'gB'), isTrue);
      expect(lastFromOtherLocation(l('gA'), 'gA'), isFalse);
      expect(lastFromOtherLocation(l(null), 'gB'), isFalse);
      expect(lastFromOtherLocation(l('gA'), null), isFalse);
      expect(lastFromOtherLocation(null, 'gA'), isFalse);
    });

    testWidgets("운동 화면 '지난번' 칩: 같은 기구 기록 무게로 채우고, 다른 장소 기록이면 '다른 장소' 표시", (t) async {
      env.locations.items.addAll(_gyms());
      await _done(env, DateTime.utc(2026, 11, 1, 1), 80, loc: 'gA', machine: 'mA1');
      env.now = DateTime.utc(2026, 11, 12, 1);
      final s = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gB');
      final se = await env.sessions.addExercise(s.id, squat.id);
      await env.sessions.addSet(se.id, const WorkoutSet(id: 'cur', position: 0));
      await env.pump(t, initial: Routes.session, size: const Size(800, 1800));
      expect(find.text('지난번 80 kg (한쪽 30) × 5'), findsOneWidget);
      expect(find.byKey(const Key('fill-last-other-cur')), findsOneWidget);
      expect(find.text('다른 장소'), findsOneWidget);
    });

    testWidgets('같은 장소 기록이면 표시가 없다', (t) async {
      env.locations.items.addAll(_gyms());
      await _done(env, DateTime.utc(2026, 11, 1, 1), 80, loc: 'gA');
      env.now = DateTime.utc(2026, 11, 12, 1);
      final s = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
      final se = await env.sessions.addExercise(s.id, squat.id);
      await env.sessions.addSet(se.id, const WorkoutSet(id: 'cur', position: 0));
      await env.pump(t, initial: Routes.session, size: const Size(800, 1800));
      expect(find.text('지난번 80 kg (한쪽 30) × 5'), findsOneWidget);
      expect(find.byKey(const Key('fill-last-other-cur')), findsNothing);
    });
  });

  group('장소 칩', () {
    testWidgets('홈: 장소가 0개면 숨김, 있으면 현재 장소 이름, 누르면 현재 장소가 바뀐다', (t) async {
      final none = AppEnv();
      await none.pump(t);
      expect(find.byKey(const Key('place-chip')), findsNothing);

      final env = AppEnv(settings: const Settings(currentLocationId: 'gA'));
      env.locations.items.addAll(_gyms());
      await env.pump(t);
      expect(find.descendant(of: find.byKey(const Key('place-chip')), matching: find.text('짐박스 강남')), findsOneWidget);
      await _tap(t, 'place-chip');
      await _tap(t, 'switch-location-gB');
      expect(env.container.read(settingsProvider).currentLocationId, 'gB');
      expect(find.descendant(of: find.byKey(const Key('place-chip')), matching: find.text('회사 피트니스')), findsOneWidget);
    });

    testWidgets('시작 미리보기: 장소 칩으로 바꾸면 reload 로 즉시 갱신된다', (t) async {
      final env = AppEnv(settings: const Settings(currentLocationId: 'gA'));
      env.locations.items.addAll(_gyms());
      await env.pump(t);
      var calls = 0;
      StartPreviewData dataFor() {
        final loc = env.container.read(settingsProvider).currentLocationId;
        return StartPreviewData(title: '데이 A @ $loc', items: [PreviewExercise(name: '스쿼트', sets: const [PreviewSet(weightKg: 100)])]);
      }

      final ctx = t.element(find.byType(Scaffold).first);
      showStartPreview(
        ctx,
        data: dataFor(),
        askReadiness: false,
        reload: () async {
          calls++;
          return dataFor();
        },
      );
      await settle(t);
      expect(find.text('데이 A @ gA'), findsOneWidget);
      expect(find.byKey(const Key('muscle-map')), findsNothing); // 종목 정보가 없으면 지도 없음, 시트는 그대로
      final chip = find.descendant(of: find.byKey(const Key('start-preview')), matching: find.byKey(const Key('place-chip')));
      await t.tap(chip);
      await settle(t);
      await _tap(t, 'switch-location-gB');
      expect(calls, 1);
      expect(find.text('데이 A @ gB'), findsOneWidget);
    });

    testWidgets('시작 미리보기: 장소가 0개면 칩이 없다', (t) async {
      final env = AppEnv();
      await env.pump(t);
      final ctx = t.element(find.byType(Scaffold).first);
      showStartPreview(ctx, data: const StartPreviewData(title: 't'), askReadiness: false);
      await settle(t);
      expect(find.byKey(const Key('start-preview')), findsOneWidget);
      expect(find.byKey(const Key('place-chip')), findsNothing);
    });
  });

  group("'이 헬스장' 배지", () {
    testWidgets('보조 추천: MACHINE·EQUIPMENT 배지, 모르면 없음', (t) async {
      final env = AppEnv();
      env.programs.recommendations['i1'] = [
        const AccessoryRecommendation(exerciseId: 'a1', nameKo: '랫풀다운', muscle: 'LATS', reason: 'r', atLocation: AtLocation.MACHINE),
        const AccessoryRecommendation(exerciseId: 'a2', nameKo: '푸시업', muscle: 'CHEST', reason: 'r', atLocation: AtLocation.EQUIPMENT),
        const AccessoryRecommendation(exerciseId: 'a3', nameKo: '컬', muscle: 'BICEPS', reason: 'r'),
      ];
      await env.pump(t);
      await t.pumpWidget(
        ProviderScope(
          overrides: env.overrides,
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: Scaffold(body: RecommendedAccessories(instanceId: 'i1', onPick: (_) {})),
          ),
        ),
      );
      await settle(t);
      expect(find.byKey(const Key('at-location-machine-a1')), findsOneWidget);
      expect(find.text('이 헬스장'), findsOneWidget);
      expect(find.byKey(const Key('at-location-equipment-a2')), findsOneWidget);
      expect(find.text('장비 있음'), findsOneWidget);
      expect(find.byKey(const Key('at-location-machine-a3')), findsNothing);
      expect(find.byKey(const Key('at-location-equipment-a3')), findsNothing);
    });

    testWidgets('슬롯 후보 시트', (t) async {
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ko'),
          home: const Scaffold(
            body: SlotCandidateSheet(
              label: '가슴',
              items: [
                SlotCandidate(exerciseId: 'c1', nameKo: '체스트 프레스', atLocation: AtLocation.MACHINE),
                SlotCandidate(exerciseId: 'c2', nameKo: '덤벨 플라이'),
              ],
            ),
          ),
        ),
      );
      await settle(t);
      expect(find.byKey(const Key('at-location-machine-c1')), findsOneWidget);
      expect(find.byKey(const Key('at-location-machine-c2')), findsNothing);
    });

    testWidgets('종목 고르기: 기구가 연결된 종목에 배지, 장소가 없으면 없음', (t) async {
      final env = AppEnv(settings: const Settings(currentLocationId: 'gA'));
      env.locations.items.addAll(_gyms());
      await env.pump(t);
      env.router.push(Routes.pickExercise);
      await settle(t);
      expect(find.byType(ExercisePickerPage), findsOneWidget);
      expect(find.byKey(Key('at-location-machine-${squat.id}')), findsOneWidget);
      expect(find.byKey(Key('at-location-machine-${bench.id}')), findsNothing);
    });
  });

  group('장소 복제', () {
    testWidgets('⋮ 복제 → 이름 입력 → copy 호출 → 새 장소 상세로 이동', (t) async {
      final env = AppEnv(settings: const Settings(currentLocationId: 'gA'));
      env.locations.items.addAll(_gyms());
      await env.pump(t, extraOverrides: [isOnlineProvider.overrideWithValue(true)]);
      env.router.go(Routes.locations);
      await settle(t);
      await t.tap(find.text('짐박스 강남').first);
      await settle(t);
      expect(find.byType(LocationDetailPage), findsOneWidget);
      await _tap(t, 'location-menu');
      await _tap(t, 'location-copy');
      expect(find.byKey(const Key('location-copy-name')), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('location-copy-name'))).controller!.text, '짐박스 강남 복사본');
      await t.enterText(find.byKey(const Key('location-copy-name')), '본점 2호');
      await _tap(t, 'location-copy-submit');
      expect(env.locations.copies, [(id: 'gA', name: '본점 2호')]);
      expect(env.locations.items.map((e) => e.name), contains('본점 2호'));
      // 새 장소 상세(앱바 제목이 새 이름).
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('본점 2호')), findsOneWidget);
    });

    testWidgets('빈 이름이면 시트가 남고 호출하지 않는다', (t) async {
      final env = AppEnv();
      env.locations.items.addAll(_gyms());
      await env.pump(t, extraOverrides: [isOnlineProvider.overrideWithValue(true)]);
      env.router.go(Routes.locations);
      await settle(t);
      await t.tap(find.text('짐박스 강남').first);
      await settle(t);
      await _tap(t, 'location-menu');
      await _tap(t, 'location-copy');
      await t.enterText(find.byKey(const Key('location-copy-name')), '  ');
      await _tap(t, 'location-copy-submit');
      expect(env.locations.copies, isEmpty);
      expect(find.byKey(const Key('location-copy-name')), findsOneWidget);
    });

    testWidgets('오프라인이면 복제 항목이 비활성', (t) async {
      final env = AppEnv();
      env.locations.items.addAll(_gyms());
      await env.pump(t, extraOverrides: [isOnlineProvider.overrideWithValue(false)]);
      env.router.go(Routes.locations);
      await settle(t);
      await t.tap(find.text('짐박스 강남').first);
      await settle(t);
      await _tap(t, 'location-menu');
      expect(find.text('복제 (온라인에서만 가능)'), findsOneWidget);
      await t.tap(find.byKey(const Key('location-copy')), warnIfMissed: false);
      await settle(t);
      expect(find.byKey(const Key('location-copy-name')), findsNothing);
    });
  });
}
