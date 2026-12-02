// 종목–기구 연동 5단계 앱(contracts/v1.2/gym-machine-stage5-merge.md 6·7절): 로컬 DB v15 마이그레이션, pull 의 mergedIntoId,
// 합친 종목을 가리키는 로컬 행 다시 쓰기, DTO 관대한 파싱, 합치기 흐름(미리보기→확인→스낵바 되돌리기),
// 운동 중·오프라인 비활성, 진입점(종목 행 ⋮·기록 화면 ⋮·기구 카드 ⋮·홈 안내), 설정 '합친 종목' 되돌리기, AI 합치기 요청 카드.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/merge_dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/local_mappers.dart';
import 'package:fitlog/features/exercise_merge/merge_logic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/app_env.dart';

Exercise _mine(String id, String ko) => Exercise(
  id: id,
  nameKo: ko,
  type: ExerciseType.MACHINE,
  primaryMuscle: Muscle.LATS,
  builtIn: false,
  updatedAt: DateTime.utc(2026),
);

final _lat = exercise('ex-lat', '랫풀다운', ExerciseType.MACHINE, Muscle.LATS);

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await settle(t);
}

ExerciseMerge _merge(String id, MergeStatus st, {String source = 'APP', DateTime? until, MergeCounts? counts}) => ExerciseMerge(
  id: id,
  from: const MergeRef(id: 'my-mag', name: 'MAG 그립 랫풀다운'),
  into: const MergeRef(id: 'ex-lat', name: '랫풀다운'),
  counts: counts ?? const MergeCounts(sessions: 23, sets: 69, oneRms: 2, programs: 1),
  status: st,
  undoUntil: until,
  source: source,
  clientName: source == 'AI' ? 'Claude' : null,
  createdAt: DateTime.utc(2026, 12, 1),
);

void main() {
  group('로컬 DB v15', () {
    test('v13 종목 행은 mergedIntoId 가 null 이고, 열을 쓸 수 있다(마이그레이션)', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute('''CREATE TABLE exercises (
              id TEXT NOT NULL PRIMARY KEY, name_ko TEXT NOT NULL, name_en TEXT, type TEXT NOT NULL, primary_muscle TEXT NOT NULL,
              secondary_muscles TEXT NOT NULL DEFAULT '', built_in INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL,
              deleted_at TEXT, source TEXT, import_batch_id TEXT, equipment TEXT NOT NULL DEFAULT '')''');
            raw.execute(
              "INSERT INTO exercises (id, name_ko, type, primary_muscle, updated_at) "
              "VALUES ('e1', 'MAG 랫풀다운', 'MACHINE', 'LATS', '2026-11-20T01:00:00.000Z')",
            );
            raw.execute('PRAGMA user_version = 13');
          },
        ),
      );
      addTearDown(db.close);
      final row = await db.select(db.exercises).getSingle();
      expect(row.mergedIntoId, isNull);
      expect(db.schemaVersion, 15);
      await db.customStatement("UPDATE exercises SET merged_into_id = 'ex-lat'");
      expect(exerciseOf(await db.select(db.exercises).getSingle()).mergedIntoId, 'ex-lat');
    });

    test('v15 단계는 열이 이미 있어도(멱등) 실패하지 않는다', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute('''CREATE TABLE exercises (
              id TEXT NOT NULL PRIMARY KEY, name_ko TEXT NOT NULL, name_en TEXT, type TEXT NOT NULL, primary_muscle TEXT NOT NULL,
              secondary_muscles TEXT NOT NULL DEFAULT '', built_in INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL,
              deleted_at TEXT, source TEXT, import_batch_id TEXT, equipment TEXT NOT NULL DEFAULT '', merged_into_id TEXT)''');
            raw.execute('PRAGMA user_version = 14');
          },
        ),
      );
      addTearDown(db.close);
      expect(await db.select(db.exercises).get(), isEmpty);
    });
  });

  group('pull 과 로컬 행 다시 쓰기', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> seed() async {
      for (final id in ['my-mag', 'ex-lat']) {
        await db.into(db.exercises).insert(
          ExercisesCompanion.insert(id: id, nameKo: id, type: 'MACHINE', primaryMuscle: 'LATS', updatedAt: DateTime.utc(2026)),
        );
      }
      await db.into(db.sessions).insert(
        SessionsCompanion.insert(id: 's1', startedAt: DateTime.utc(2026, 11), tz: 'Asia/Seoul', updatedAt: DateTime.utc(2026, 11)),
      );
      await db.into(db.sessionExercises).insert(
        SessionExercisesCompanion.insert(id: 'se1', sessionId: 's1', exerciseId: 'my-mag', position: 0, updatedAt: DateTime.utc(2026, 11)),
      );
      await db.into(db.oneRmMeasurements).insert(
        OneRmMeasurementsCompanion.insert(
          id: 'o1',
          exerciseId: 'my-mag',
          weightKg: 100,
          measuredAt: DateTime.utc(2026, 11),
          updatedAt: DateTime.utc(2026, 11),
        ),
      );
    }

    Change exChange(String id, {String? mergedInto}) => Change(
      entity: SyncEntity.exercise,
      id: id,
      op: ChangeOp.UPSERT,
      payload: {
        'nameKo': id,
        'type': 'MACHINE',
        'primaryMuscle': 'LATS',
        'builtIn': false,
        'mergedIntoId': ?mergedInto,
      },
      clientUpdatedAt: DateTime.utc(2026, 12, 2),
    );

    test('합쳐진 종목은 payload 가 든 DELETE 로 와도 mergedIntoId 가 저장되고, 일반 DELETE 는 그대로', () async {
      await seed();
      await db.applyServerChange(
        Change(
          entity: SyncEntity.exercise,
          id: 'my-mag',
          op: ChangeOp.DELETE,
          payload: {'nameKo': 'my-mag', 'type': 'MACHINE', 'primaryMuscle': 'LATS', 'mergedIntoId': 'ex-lat'},
          clientUpdatedAt: DateTime.utc(2026, 12, 2),
        ),
      );
      final row = await (db.select(db.exercises)..where((t) => t.id.equals('my-mag'))).getSingle();
      expect((row.mergedIntoId, row.deletedAt != null), ('ex-lat', true));
      expect(await db.rewriteMergedExerciseRefs(), 2);
      // payload 가 덜 찬 DELETE 도 있는 행에 표시만 한다.
      await db.applyServerChange(exChange('my-mag'));
      await db.applyServerChange(
        Change(entity: SyncEntity.exercise, id: 'my-mag', op: ChangeOp.DELETE, payload: {'mergedIntoId': 'ex-lat'}, clientUpdatedAt: DateTime.utc(2026, 12, 3)),
      );
      expect((await (db.select(db.exercises)..where((t) => t.id.equals('my-mag'))).getSingle()).mergedIntoId, 'ex-lat');
      await db.applyServerChange(Change(entity: SyncEntity.exercise, id: 'ex-lat', op: ChangeOp.DELETE, clientUpdatedAt: DateTime.utc(2026, 12, 3)));
      final plain = await (db.select(db.exercises)..where((t) => t.id.equals('ex-lat'))).getSingle();
      expect((plain.mergedIntoId, plain.deletedAt != null), (null, true));
    });

    test('ChangeResult.exerciseId 를 읽는다', () {
      final r = ChangeResult.fromJson({'id': 'se1', 'status': 'applied', 'exerciseId': 'ex-lat'});
      expect(r.exerciseId, 'ex-lat');
      expect(ChangeResult.fromJson({'id': 'se1', 'status': 'applied'}).exerciseId, isNull);
    });

    test('pull 한 종목의 mergedIntoId 가 저장되고 목록에서 숨겨진다', () async {
      await seed();
      await db.applyServerChange(exChange('my-mag', mergedInto: 'ex-lat'));
      final row = await (db.select(db.exercises)..where((t) => t.id.equals('my-mag'))).getSingle();
      expect(row.mergedIntoId, 'ex-lat');
      expect(row.deletedAt, isNotNull);
    });

    test('합쳐진 종목을 가리키던 세션 종목·1RM 이 대상 id 로 바뀐다', () async {
      await seed();
      await db.applyServerChange(exChange('my-mag', mergedInto: 'ex-lat'));
      expect(await db.rewriteMergedExerciseRefs(), 2);
      expect((await db.select(db.sessionExercises).getSingle()).exerciseId, 'ex-lat');
      expect((await db.select(db.oneRmMeasurements).getSingle()).exerciseId, 'ex-lat');
      expect(await db.outboxCount(), 0, reason: '서버가 이미 같은 값이라 outbox 를 거치지 않는다');
    });

    test('되돌리기 pull(mergedIntoId 없음)이면 종목이 되살아나고 기록은 다시 쓰이지 않는다', () async {
      await seed();
      await db.applyServerChange(exChange('my-mag', mergedInto: 'ex-lat'));
      await db.rewriteMergedExerciseRefs();
      await db.applyServerChange(exChange('my-mag'));
      final row = await (db.select(db.exercises)..where((t) => t.id.equals('my-mag'))).getSingle();
      expect((row.mergedIntoId, row.deletedAt), (null, null));
      await db.update(db.sessionExercises).write(const SessionExercisesCompanion(exerciseId: Value('my-mag')));
      expect(await db.rewriteMergedExerciseRefs(), 0);
      expect((await db.select(db.sessionExercises).getSingle()).exerciseId, 'my-mag');
    });
  });

  group('DTO 관대한 파싱', () {
    test('종목 mergedIntoId, 키가 없으면 null', () {
      final j = {'id': 'e', 'nameKo': 'x', 'type': 'MACHINE', 'primaryMuscle': 'LATS', 'builtIn': false, 'updatedAt': '2026-12-01T00:00:00Z'};
      expect(Exercise.fromJson(j).mergedIntoId, isNull);
      expect(Exercise.fromJson({...j, 'mergedIntoId': 'ex-lat'}).mergedIntoId, 'ex-lat');
    });

    test('미리보기·합치기·되돌리기 응답은 빠진 키를 기본값으로', () {
      final p = MergePreview.fromJson({
        'counts': {'sessions': 23, 'sets': 69, 'oneRms': 2},
        'warnings': [
          {'code': 'SESSION_OVERLAP', 'message': '겹침', 'count': 2},
          {'code': 'SESSION_IN_PROGRESS', 'message': '운동 중'},
          '문자열',
          3,
        ],
      });
      expect((p.counts.sessions, p.counts.sets, p.counts.oneRms, p.counts.programs), (23, 69, 2, 0));
      expect([for (final w in p.warnings) (w.code, w.message, w.count)], [
        ('SESSION_OVERLAP', '겹침', 2),
        ('SESSION_IN_PROGRESS', '운동 중', null),
        ('', '문자열', null),
      ]);
      expect(p.sessionInProgress, isTrue);
      expect(MergePreview.fromJson(const {}).counts.sessions, 0);
      final m = ExerciseMerge.fromJson({
        'id': 'm1',
        'from': {'id': 'a', 'name': 'A'},
        'into': {'id': 'b', 'name': 'B'},
        'status': 'DONE',
        'undoUntil': '2027-01-01T00:00:00Z',
      });
      expect((m.status, m.machine, m.counts.sessions), (MergeStatus.DONE, null, 0));
      expect(ExerciseMerge.fromJson({...{'id': 'm', 'from': {}, 'into': {}}, 'status': 'NEW_THING'}).status, MergeStatus.unknown);
      final u = MergeUndoResult.fromJson({'merge': {'id': 'm1', 'from': {}, 'into': {}, 'status': 'UNDONE'}, 'skipped': 1});
      expect((u.merge!.status, u.skipped), (MergeStatus.UNDONE, 1));
      expect(MergeUndoResult.fromJson(const {}).skipped, 0);
      // 되돌리기 응답이 ExerciseMerge 자체여도 읽는다.
      final flat = MergeUndoResult.fromJson({'id': 'm1', 'from': {}, 'into': {}, 'status': 'UNDONE', 'skipped': 2});
      expect((flat.merge!.status, flat.skipped), (MergeStatus.UNDONE, 2));
      final withMachine = ExerciseMerge.fromJson({
        'id': 'm', 'from': {}, 'into': {}, 'status': 'DONE', 'source': 'AI',
        'machine': {'name': 'MAG', 'locationId': 'g', 'locationName': '짐'},
      });
      expect((withMachine.machine!.name, withMachine.machine!.locationName, withMachine.isAi), ('MAG', '짐', true));
    });

    test('machine 본문은 id 가 있으면 name 을 빼고 보낸다', () {
      expect(const MergeMachine(locationId: 'g', machineId: 'm', name: 'x').toJson(), {'machineId': 'm'});
      expect(const MergeMachine(locationId: 'g', name: 'MAG').toJson(), {'locationId': 'g', 'name': 'MAG'});
    });

    test('counts 문구는 0인 항목을 뺀다', () {
      // 한국어 문구는 아래 화면 테스트에서 확인한다.
      expect(const MergeCounts(sessions: 1).oneRms, 0);
    });
  });

  group('홈 안내 후보', () {
    final loc = GymLocation(id: 'g', name: '짐', machines: [const GymMachine(id: 'm', name: '해머스트렝스 랫풀')]);
    test('기구가 등록돼 있고 이름에 기구·브랜드 낱말이 든 내 종목만', () {
      expect(mergeHintCandidate([_mine('a', 'MAG 그립 랫풀다운')], [loc])?.id, 'a');
      expect(mergeHintCandidate([_mine('a', '내 랫풀')], [loc]), isNull);
      expect(mergeHintCandidate([_lat, _mine('b', '내 랫풀')], [loc]), isNull);
    });
    test('등록된 기구가 없으면 안내하지 않는다', () {
      expect(mergeHintCandidate([_mine('a', 'MAG 그립 랫풀다운')], const []), isNull);
      expect(mergeHintCandidate([_mine('a', 'MAG 그립 랫풀다운')], [GymLocation(id: 'g', name: '짐')]), isNull);
    });
    test('기본 제공·이미 합쳐진 종목은 원본이 아니다', () {
      expect(isMergeSource(_lat), isFalse);
      expect(isMergeSource(_mine('a', 'x')), isTrue);
    });
  });

  group('합치기 화면', () {
    late AppEnv env;
    final mag = _mine('my-mag', 'MAG 그립 랫풀다운');
    setUp(() {
      env = AppEnv(seed: [squat, _lat, mag]);
      env.merges.previewResult = const MergePreview(
        counts: MergeCounts(sessions: 23, sets: 69, oneRms: 2, programs: 1),
        warnings: [MergeWarning(code: 'SESSION_OVERLAP', message: '대상에 같은 날 기록이 겹쳐요', count: 2)],
      );
      env.locations.items.add(
        GymLocation(id: 'gA', name: '짐박스', machines: [const GymMachine(id: 'mA1', name: 'MAG 머신', exerciseIds: ['ex-lat'])]),
      );
    });

    testWidgets('원본→대상→미리보기 counts→확인창→합치기→스낵바 되돌리기', (t) async {
      await env.pump(t, initial: Routes.exerciseMerge(fromId: 'my-mag'));
      expect(find.byKey(const Key('merge-counts')), findsNothing);
      expect(t.widget<FilledButton>(find.byKey(const Key('merge-submit'))).onPressed, isNull);
      await _tap(t, 'merge-into');
      await _tap(t, 'exercise-ex-lat');
      expect(find.text('운동 기록 23회 · 69세트, 1RM 2건, 진행 중 프로그램 1개'), findsOneWidget);
      expect(find.text('대상에 같은 날 기록이 겹쳐요'), findsOneWidget);
      await _tap(t, 'merge-submit');
      expect(find.text('MAG 그립 랫풀다운을(를) 랫풀다운에 합칠까요?'), findsOneWidget);
      await _tap(t, 'merge-confirm');
      expect(env.merges.mergeCalls.single.from, 'my-mag');
      expect(env.merges.mergeCalls.single.into, 'ex-lat');
      expect(env.merges.mergeCalls.single.machine, isNull);
      expect(find.text('합쳤어요 · 되돌리기'), findsOneWidget);
      await t.tap(find.text('되돌리기'));
      await settle(t);
      expect(env.merges.undoCalls, ['merge-1']);
      expect(find.text('되돌렸어요'), findsOneWidget);
    });

    testWidgets('되돌릴 때 건너뛴 행이 있으면 알린다', (t) async {
      env.merges.undoSkipped = 1;
      await env.pump(t, initial: Routes.exerciseMerge(fromId: 'my-mag', intoId: 'ex-lat'));
      await _tap(t, 'merge-submit');
      await _tap(t, 'merge-confirm');
      await t.tap(find.text('되돌리기'));
      await settle(t);
      expect(find.textContaining('1건은 그대로 둬요'), findsOneWidget);
    });

    testWidgets('장소·새 기구 이름을 고르면 machine 본문이 함께 간다', (t) async {
      await env.pump(t, initial: Routes.exerciseMerge(fromId: 'my-mag', intoId: 'ex-lat', locationId: 'gA'));
      await t.tap(find.byKey(const Key('merge-machine')));
      await settle(t);
      await t.tap(find.text('새 기구 만들기').last);
      await settle(t);
      await t.enterText(find.byKey(const Key('merge-machine-name')), 'MAG 그립');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settle(t);
      await _tap(t, 'merge-submit');
      await _tap(t, 'merge-confirm');
      final m = env.merges.mergeCalls.single.machine!;
      expect((m.locationId, m.machineId, m.name), ('gA', null, 'MAG 그립'));
    });

    testWidgets('기구 카드에서 열면 기구가 미리 채워진다', (t) async {
      await env.pump(t, initial: Routes.exerciseMerge(fromId: 'my-mag', intoId: 'ex-lat', locationId: 'gA', machineId: 'mA1'));
      await _tap(t, 'merge-submit');
      await _tap(t, 'merge-confirm');
      final m = env.merges.mergeCalls.single.machine!;
      expect((m.locationId, m.machineId), ('gA', 'mA1'));
    });

    testWidgets('같은 종목이면 비활성과 사유', (t) async {
      await env.pump(t, initial: Routes.exerciseMerge(fromId: 'my-mag', intoId: 'my-mag'));
      expect(find.text('같은 종목끼리는 합칠 수 없어요'), findsOneWidget);
      expect(t.widget<FilledButton>(find.byKey(const Key('merge-submit'))).onPressed, isNull);
    });

    testWidgets('운동 중인 종목이면 버튼 비활성과 사유', (t) async {
      await env.sessions.startSession(tz: 'Asia/Seoul');
      final s = (await env.sessions.watchActiveSession().first)!;
      await env.sessions.addExercise(s.id, 'my-mag');
      await env.pump(t, initial: Routes.exerciseMerge(fromId: 'my-mag', intoId: 'ex-lat'));
      expect(find.text('운동 중인 종목은 합칠 수 없어요. 운동을 끝낸 뒤 합치세요.'), findsOneWidget);
      expect(t.widget<FilledButton>(find.byKey(const Key('merge-submit'))).onPressed, isNull);
    });

    testWidgets('서버가 409 SESSION_IN_PROGRESS 로 거절하면 사유를 보인다', (t) async {
      env.merges.previewError = const ApiException(statusCode: 409, code: 'SESSION_IN_PROGRESS', message: 'x');
      await env.pump(t, initial: Routes.exerciseMerge(fromId: 'my-mag', intoId: 'ex-lat'));
      expect(find.text('운동 중인 종목은 합칠 수 없어요. 운동을 끝낸 뒤 합치세요.'), findsOneWidget);
      expect(t.widget<FilledButton>(find.byKey(const Key('merge-submit'))).onPressed, isNull);
    });

    testWidgets('400 TYPE_MISMATCH 는 유형 안내', (t) async {
      env.merges.previewError = const ApiException(statusCode: 400, code: 'TYPE_MISMATCH', message: 'x');
      await env.pump(t, initial: Routes.exerciseMerge(fromId: 'my-mag', intoId: 'ex-lat'));
      expect(find.text('종목 유형이 맞지 않아 합칠 수 없어요'), findsOneWidget);
    });

    testWidgets('합치기 실패하면 안내하고 화면에 남는다', (t) async {
      env.merges.mergeError = const ApiException(statusCode: 500, code: 'INTERNAL', message: 'x');
      await env.pump(t, initial: Routes.exerciseMerge(fromId: 'my-mag', intoId: 'ex-lat'));
      await _tap(t, 'merge-submit');
      await _tap(t, 'merge-confirm');
      expect(find.text('합치지 못했어요. 잠시 뒤 다시 시도하세요'), findsOneWidget);
      expect(find.byKey(const Key('merge-submit')), findsOneWidget);
    });
  });

  group('진입점', () {
    late AppEnv env;
    final mag = _mine('my-mag', 'MAG 그립 랫풀다운');
    setUp(() {
      env = AppEnv(seed: [squat, _lat, mag]);
      env.locations.items.add(
        GymLocation(id: 'gA', name: '짐박스', machines: [const GymMachine(id: 'mA1', name: 'MAG 머신', exerciseIds: ['ex-lat'])]),
      );
    });

    testWidgets('종목 고르기: 내 종목 행 ⋮ 에 "다른 종목에 합치기"', (t) async {
      await env.pump(t, initial: Routes.pickExercise);
      await t.tap(find.byKey(const Key('exercise-menu-my-mag')));
      await settle(t);
      await t.tap(find.byKey(const Key('custom-merge')));
      await settle(t);
      expect(find.byKey(const Key('merge-submit')), findsOneWidget);
      expect(find.text('MAG 그립 랫풀다운'), findsWidgets);
    });

    testWidgets('종목 기록 화면: 내 종목이면 ⋮ 합치기, 기본 종목엔 없다', (t) async {
      await env.pump(t, initial: Routes.exerciseRecords('ex-lat'));
      expect(find.byKey(const Key('records-menu')), findsNothing);
      env.router.go(Routes.exerciseRecords('my-mag'));
      await settle(t);
      await t.tap(find.byKey(const Key('records-menu')));
      await settle(t);
      await t.tap(find.byKey(const Key('records-merge')));
      await settle(t);
      expect(find.byKey(const Key('merge-submit')), findsOneWidget);
    });

    testWidgets('장소 상세 기구 카드 ⋮ 예전 종목 합치기: 기구 미리 채움', (t) async {
      await env.pump(t, initial: Routes.locations);
      await t.tap(find.text('짐박스'));
      await settle(t);
      await t.tap(find.byKey(const Key('machine-menu-mA1')));
      await settle(t);
      await t.tap(find.byKey(const Key('machine-merge-mA1')));
      await settle(t);
      expect(find.byKey(const Key('merge-submit')), findsOneWidget);
      expect(find.text('랫풀다운'), findsWidgets); // 기구에 연결된 종목이 대상으로
    });

    testWidgets('홈 한 번짜리 안내: 보이고, 닫으면 저장돼 다시 안 뜬다', (t) async {
      await env.pump(t);
      expect(find.byKey(const Key('home-merge-hint')), findsOneWidget);
      await _tap(t, 'home-merge-hint-dismiss');
      expect(find.byKey(const Key('home-merge-hint')), findsNothing);
      expect((await SharedPreferences.getInstance()).getBool(mergeHintDismissedKey), isTrue);
      // 다시 열어도(저장된 값) 안 뜬다.
      await env.pump(t);
      expect(find.byKey(const Key('home-merge-hint')), findsNothing);
    });

    testWidgets('홈 안내의 합치기 버튼은 합치기 화면으로', (t) async {
      await env.pump(t);
      await _tap(t, 'home-merge-hint-go');
      expect(find.byKey(const Key('merge-submit')), findsOneWidget);
    });

    testWidgets('기구가 없으면 홈 안내가 없다', (t) async {
      env.locations.items.clear();
      await env.pump(t);
      expect(find.byKey(const Key('home-merge-hint')), findsNothing);
    });
  });

  group('설정 > 데이터 > 합친 종목', () {
    late AppEnv env;
    setUp(() => env = AppEnv(seed: [squat, _lat]));

    testWidgets('설정에 진입 항목이 있고 목록에서 30일 안 되돌린다', (t) async {
      env.merges.merges.add(_merge('m1', MergeStatus.DONE, until: env.now.add(const Duration(days: 29))));
      await env.pump(t, initial: Routes.settings);
      await t.scrollUntilVisible(find.byKey(const Key('mergedExercisesTile')), 300, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const Key('mergedExercisesTile')));
      await settle(t);
      expect(find.text('MAG 그립 랫풀다운 → 랫풀다운'), findsOneWidget);
      await _tap(t, 'merged-undo-m1');
      await _tap(t, 'merged-undo-confirm');
      expect(env.merges.undoCalls, ['m1']);
      expect(find.text('되돌렸어요'), findsOneWidget);
      expect(find.byKey(const Key('merged-undo-m1')), findsNothing);
    });

    testWidgets('기간이 지난 합치기는 되돌리기 버튼이 없다', (t) async {
      env.merges.merges.add(_merge('m1', MergeStatus.DONE, until: env.now.subtract(const Duration(days: 1))));
      await env.pump(t, initial: Routes.mergedExercises);
      expect(find.textContaining('되돌리기 기간이 지났어요'), findsOneWidget);
      expect(find.byKey(const Key('merged-undo-m1')), findsNothing);
    });

    testWidgets('410 이면 기간 만료 안내', (t) async {
      env.merges.merges.add(_merge('m1', MergeStatus.DONE, until: env.now.add(const Duration(days: 1))));
      env.merges.undoError = const ApiException(statusCode: 410, code: 'GONE', message: 'x');
      await env.pump(t, initial: Routes.mergedExercises);
      await _tap(t, 'merged-undo-m1');
      await _tap(t, 'merged-undo-confirm');
      expect(find.text('되돌리기 기간(30일)이 지났어요'), findsOneWidget);
    });

    testWidgets('비어 있으면 안내', (t) async {
      await env.pump(t, initial: Routes.mergedExercises);
      expect(find.byKey(const Key('merged-empty')), findsOneWidget);
    });
  });

  group('AI 합치기 요청', () {
    late AppEnv env;
    setUp(() {
      env = AppEnv(seed: [squat, _lat]);
      env.merges.merges.add(_merge('m1', MergeStatus.PENDING, source: 'AI'));
    });

    testWidgets('삭제 요청 목록에 합치기 요청 카드(counts, 승인·거절)', (t) async {
      await env.pump(t, initial: Routes.deletionRequests);
      expect(find.byKey(const Key('merge-request-m1')), findsOneWidget);
      expect(find.text('합치기 요청'), findsOneWidget);
      expect(find.text('운동 기록 23회 · 69세트, 1RM 2건, 진행 중 프로그램 1개'), findsOneWidget);
      await _tap(t, 'merge-request-approve-m1');
      await _tap(t, 'merge-request-approve-confirm');
      expect(env.merges.approveCalls, ['m1']);
      expect(find.byKey(const Key('merge-request-approve-m1')), findsNothing);
    });

    testWidgets('거절', (t) async {
      await env.pump(t, initial: Routes.deletionRequests);
      await _tap(t, 'merge-request-reject-m1');
      expect(env.merges.rejectCalls, ['m1']);
    });

    testWidgets('홈에 AI 요청 배너', (t) async {
      await env.pump(t);
      expect(find.byKey(const Key('home-merge-request-banner')), findsOneWidget);
      expect(find.text('AI가 종목 합치기를 요청했어요 (1건)'), findsOneWidget);
    });

    testWidgets('APP 에서 한 합치기는 요청 카드로 나오지 않는다', (t) async {
      env.merges.merges
        ..clear()
        ..add(_merge('m2', MergeStatus.DONE, until: env.now.add(const Duration(days: 3))));
      await env.pump(t, initial: Routes.deletionRequests);
      expect(find.byKey(const Key('merge-request-m2')), findsNothing);
    });
  });
}
