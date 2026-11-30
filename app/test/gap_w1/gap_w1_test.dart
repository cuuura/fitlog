// v1.2 W1: 세트 목표 5필드 DTO 왕복·구버전 호환, 사다리 단계 영속, 끝난 프로그램 결과 문구.
import 'package:drift/native.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/data/local/app_database.dart';
import 'package:fitlog/data/local/local_mappers.dart';
import 'package:fitlog/features/programs/finished_section.dart';
import 'package:fitlog/features/session/plan_ladder_store.dart';
import 'package:fitlog/features/session/session_controller.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Instance _finished(Map<String, Object?>? result) => Instance.fromJson({
  'id': 'i1',
  'programId': 'p1',
  'name': '끝난',
  'status': 'FINISHED',
  'skipPolicy': 'SHIFT',
  'startDate': '2026-09-01',
  'state': {'tm': {'squat': 120}, 'seq': 30, 'week': 1, 'cycle': 1},
  'finishedAt': '2026-11-25T03:00:00Z',
  'weeksDone': 12,
  'totalWeeks': 12,
  'result': ?result,
});

void main() {
  group('세트 목표 5필드', () {
    test('toJson·fromJson 왕복, 없으면 키 생략', () {
      const s = WorkoutSet(
        id: 's',
        position: 0,
        targetRpe: 8.5,
        targetDurationSec: 45,
        targetDurationMaxSec: 60,
        totalRepsMin: 50,
        totalRepsMax: 100,
      );
      final j = s.toJson();
      expect([j['targetRpe'], j['targetDurationSec'], j['targetDurationMaxSec'], j['totalRepsMin'], j['totalRepsMax']], [8.5, 45, 60, 50, 100]);
      final back = WorkoutSet.fromJson(j);
      expect((back.targetRpe, back.targetDurationSec, back.targetDurationMaxSec, back.totalRepsMin, back.totalRepsMax), (8.5, 45, 60, 50, 100));
      expect(back.isTimedTarget && back.isTotalReps, isTrue);

      final plain = const WorkoutSet(id: 's', position: 0).toJson();
      for (final k in ['targetRpe', 'targetDurationSec', 'targetDurationMaxSec', 'totalRepsMin', 'totalRepsMax']) {
        expect(plain.containsKey(k), isFalse, reason: k);
      }
    });

    test('구버전 서버 응답(키 없음)과 정수로 온 RPE 도 읽는다', () {
      final old = WorkoutSet.fromJson({'id': 's', 'position': 0});
      expect((old.targetRpe, old.targetDurationSec, old.totalRepsMin), (null, null, null));
      expect(WorkoutSet.fromJson({'id': 's', 'position': 0, 'targetRpe': 8}).targetRpe, 8.0);
    });

    test('다른 기기에서 받은 세트가 로컬에 목표를 채우고, 서버 값이 없으면 로컬 값을 지우지 않는다', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final at = DateTime.utc(2026, 11, 30);
      final pulled = WorkoutSet.fromJson({
        'id': 's1', 'position': 0, 'targetRpe': 8, 'targetDurationSec': 45, 'totalRepsMin': 50, 'totalRepsMax': 100,
      });
      await db.into(db.workoutSets).insertOnConflictUpdate(setCompanion(pulled, sessionExerciseId: 'e1', updatedAt: at));
      var row = await (db.select(db.workoutSets)..where((t) => t.id.equals('s1'))).getSingle();
      expect((row.targetRpe, row.targetDurationSec, row.totalRepsMin, row.totalRepsMax), (8.0, 45, 50, 100));
      expect(setOf(row).isTimedTarget, isTrue);

      // 구버전 서버가 같은 세트를 키 없이 돌려줘도 유지된다.
      final fromOldServer = WorkoutSet.fromJson({'id': 's1', 'position': 0, 'reps': 5});
      await db.into(db.workoutSets).insertOnConflictUpdate(setCompanion(fromOldServer, sessionExerciseId: 'e1', updatedAt: at));
      row = await (db.select(db.workoutSets)..where((t) => t.id.equals('s1'))).getSingle();
      expect((row.reps, row.targetRpe, row.targetDurationSec), (5, 8.0, 45));
    });
  });

  group('사다리 단계 영속', () {
    test('저장한 단계를 앱을 다시 켠 것처럼(새 컨테이너) 읽고, 최근 20개만 남긴다', () async {
      SharedPreferences.setMockInitialValues({});
      await PlanLadderStore.save('s1', {'push': const PlannedLadder(index: 1, count: 3)});
      await PlanLadderStore.save('empty', {});
      expect(await PlanLadderStore.load('empty'), isNull);

      final c = ProviderContainer();
      addTearDown(c.dispose);
      final got = await c.read(sessionLaddersProvider('s1').future);
      expect((got['push']!.index, got['push']!.count), (1, 3));
      expect(await c.read(sessionLaddersProvider('unknown').future), isEmpty);

      for (var i = 0; i < 25; i++) {
        await PlanLadderStore.save('x$i', {'push': PlannedLadder(index: i % 3, count: 3)});
      }
      expect(await PlanLadderStore.load('s1'), isNull);
      expect(await PlanLadderStore.load('x4'), isNull);
      expect((await PlanLadderStore.load('x24'))!['push']!.index, 0);
      expect((await PlanLadderStore.load('x5'))!['push']!.index, 2);
    });

    test('저장소가 깨져 있어도 빈 값으로 읽는다', () async {
      SharedPreferences.setMockInitialValues({PlanLadderStore.prefsKey: 'not json'});
      expect(await PlanLadderStore.load('s1'), isNull);
    });
  });

  group('끝난 프로그램 결과', () {
    final l = AppLocalizationsKo();

    test('Instance.result 파싱: 있으면 읽고 없거나 모르는 kind 도 관용', () {
      expect(_finished(null).result, isNull);
      final r = _finished({
        'sessionsDone': 24,
        'lifts': [
          {'key': 'squat', 'exerciseId': 'ex1', 'kind': 'TM', 'startKg': 100, 'endKg': 120.5},
          {'key': 'bench', 'kind': 'FUTURE_KIND', 'endKg': 80},
        ],
      }).result!;
      expect(r.sessionsDone, 24);
      expect((r.lifts[0].startKg, r.lifts[0].endKg), (100.0, 120.5));
      expect(r.lifts[1].startKg, isNull);
      expect(Instance.fromJson(_finished({'sessionsDone': 1, 'lifts': []}).toJson()).result!.sessionsDone, 1);
    });

    test('종목별 시작 → 끝 값 줄, 변화량, 시작 값이 없으면 끝 값만', () {
      final i = _finished({
        'sessionsDone': 24,
        'lifts': [
          {'key': 'squat', 'exerciseId': 'ex1', 'kind': 'TM', 'startKg': 100, 'endKg': 120},
          {'key': 'bench', 'exerciseId': 'ex2', 'kind': 'E1RM', 'startKg': 90, 'endKg': 90},
          {'key': 'row', 'kind': 'WORKING', 'endKg': 60},
        ],
      });
      final text = finishedLiftsText(l, i, {'ex1': '스쿼트', 'ex2': '벤치 프레스'})!;
      final lines = text.split('\n');
      expect(lines[0], '스쿼트 TM 100 → 120kg (+20)');
      expect(lines[1], '벤치 프레스 기준 1RM 90 → 90kg');
      expect(lines[2], 'row 작업 무게 60kg');
      expect(finishedPeriodText(l, i), contains('완료 24회'));
    });

    test('result 가 없으면(구버전 서버) 기존 끝 값 문구와 회차로 대체한다', () {
      final i = _finished(null);
      expect(finishedLiftsText(l, i, const {}), isNull);
      expect(finishedResultText(l, i), contains('squat 120'));
      expect(finishedPeriodText(l, i), contains('30회'));
    });
  });
}
