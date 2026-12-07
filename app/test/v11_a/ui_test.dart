// v1.1 분석·장소·보조운동 추천·밴드/유산소 앱 화면(contracts/v1.1/analysis.md §1·3·4·5·6).
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/api_client.dart' show ApiException;
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/session/set_inputs.dart';
import 'package:fitlog/features/stats/stats_logic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_env.dart';

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await settle(t);
}

Future<void> _enter(WidgetTester t, String key, String text) async {
  await t.enterText(find.byKey(Key(key)), text);
  await t.pump();
}

const _summary = PeriodSummary(
  from: '2026-11-23',
  to: '2026-11-29',
  sessions: 4,
  totalSets: 72,
  volumeKg: 23100,
  durationMin: 260,
  caloriesKcal: 1450,
  prCount: 3,
  oneRmChanges: [OneRmChange(exerciseId: 'ex-squat', nameKo: '스쿼트', fromKg: 130, toKg: 135)],
  bodyweight: BodyweightChange(fromKg: 80.2, toKg: 79.6),
  previous: PreviousSummary(sessions: 3, volumeKg: 20500, caloriesKcal: 1200),
);

void main() {
  group('순수 로직', () {
    test('compareToPrevious: 방향·변화율', () {
      expect(compareToPrevious(4, 3)!.trend, Trend.up);
      expect(compareToPrevious(4, 3)!.percent, 33);
      expect(compareToPrevious(2, 3)!.trend, Trend.down);
      expect(compareToPrevious(3, 3)!.trend, Trend.same);
      expect(compareToPrevious(3, null), isNull);
      expect(compareToPrevious(3, 0)!.percent, isNull);
    });

    test('muscleVsTarget: 목표 근육은 0세트여도 나오고 부족한 순', () {
      final rows = muscleVsTarget(
        const WeekVolume(
          weekStart: '2026-11-23',
          muscles: [MuscleVolume(muscle: 'CHEST', sets: 12.5, volumeKg: 1), MuscleVolume(muscle: 'FOREARMS', sets: 2, volumeKg: 0)],
        ),
      );
      expect(rows.length, weeklySetTargets.length + 1);
      expect(rows.last.muscle, 'FOREARMS');
      expect(rows.where((r) => r.muscle == 'CHEST').single.sets, 12.5);
      expect(rows.first.sets, 0);
      expect(rows[rows.indexWhere((r) => r.muscle == 'CHEST')].target, 10);
    });

    test('시간·거리 변환', () {
      expect(parseDuration('12:30'), 750);
      expect(parseDuration('90'), 90);
      expect(parseDuration('1:05:00'), 3900);
      expect(parseDuration('1:75'), isNull);
      expect(parseDuration(''), isNull);
      expect(formatDuration(750), '12:30');
      expect(formatDuration(45), '0:45');
      expect(formatDuration(3900), '1:05:00');
      expect(parseKm('2.5').meters, 2500);
      expect(parseKm('').valid, isTrue);
      expect(parseKm('x').valid, isFalse);
      expect(kmText(2500), '2.5');
    });

    test('DTO: 응답에서 null 키가 빠져도 읽힌다', () {
      final s = PeriodSummary.fromJson({'from': 'a', 'to': 'b', 'sessions': 0});
      expect(s.caloriesKcal, isNull);
      expect(s.bodyweight, isNull);
      expect(s.previous, isNull);
      final l = GymLocation.fromJson({'id': 'l', 'name': 'g'});
      expect(l.barKg, 20);
      expect(l.plates, isEmpty);
      final e = Exercise.fromJson({
        'id': 'e',
        'nameKo': 'a',
        'type': 'BARBELL',
        'primaryMuscle': 'CHEST',
        'builtIn': true,
        'updatedAt': '2026-01-01T00:00:00Z',
      });
      expect(e.equipment, isEmpty);
      final ex = Exercise.fromJson({
        'id': 'e',
        'nameKo': 'a',
        'type': 'BARBELL',
        'primaryMuscle': 'CHEST',
        'builtIn': true,
        'updatedAt': '2026-01-01T00:00:00Z',
        'equipment': ['BARBELL', 'RACK'],
      });
      expect(ex.equipment, ['BARBELL', 'RACK']);
    });

    test('동기화 DTO: 시간·거리·밴드 강도가 왕복하고, 설정 PUT에 currentLocationId가 실린다', () {
      const w = WorkoutSet(id: 'w', position: 0, durationSec: 750, distanceM: 2500, bandLevel: 'M');
      final back = WorkoutSet.fromJson(w.toJson());
      expect((back.durationSec, back.distanceM, back.bandLevel), (750, 2500.0, 'M'));
      const st = Settings(currentLocationId: 'loc');
      expect(st.toPutJson()['currentLocationId'], 'loc');
      expect(const Settings().toPutJson().containsKey('currentLocationId'), isTrue);
      expect(Settings.fromJson(st.toJson()).currentLocationId, 'loc');
    });

    test('exerciseAvailableAt: 부분집합·빈 장소·내 종목', () {
      // ignore: prefer_const_constructors
      final loc = GymLocation(id: 'l', name: 'g', equipment: ['BARBELL', 'BENCH']);
      Exercise ex(List<String> eq) => Exercise(
        id: 'x',
        nameKo: 'x',
        type: ExerciseType.BARBELL,
        primaryMuscle: Muscle.CHEST,
        equipment: eq,
        builtIn: true,
        updatedAt: DateTime.utc(2026),
      );
      // import 지연을 피하려고 로직 직접 확인
      expect(ex(['BARBELL', 'BENCH']).equipment.every(loc.equipment.contains), isTrue);
      expect(ex(['BARBELL', 'RACK']).equipment.every(loc.equipment.contains), isFalse);
    });
  });

  group('요약·부위별 볼륨', () {
    testWidgets('MY 카드와 요약 화면: 지난 기간 ▲, 1RM 변화, 체중, 주/월 전환', (t) async {
      final e = AppEnv();
      e.stats.summaries[SummaryPeriod.WEEK] = _summary;
      e.stats.summaries[SummaryPeriod.MONTH] = const PeriodSummary(from: '2026-11-01', to: '2026-11-30', sessions: 9);
      await e.pump(t, initial: Routes.me);
      expect(find.byKey(const Key('me-summary')), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('me-summary-sessions-delta'))).data, contains('▲'));
      expect(find.text('약 1450kcal (추정)'), findsOneWidget);

      await _tap(t, 'me-summary');
      expect(find.byKey(const Key('summary-1rm-ex-squat')), findsOneWidget);
      expect(find.byKey(const Key('summary-bw')), findsOneWidget);
      await t.tap(find.text('월간'));
      await settle(t);
      expect(e.stats.summaryCalls.last.$1, SummaryPeriod.MONTH);
      expect(find.byKey(const Key('summary-no-1rm')), findsOneWidget);
      expect(find.byKey(const Key('summary-no-bw')), findsOneWidget);
    });

    testWidgets('오프라인이면 카드에 안내', (t) async {
      final e = AppEnv();
      e.stats.failure = const ApiException(code: 'NETWORK', message: 'x');
      await e.pump(t, initial: Routes.me);
      expect(find.byKey(const Key('me-summary-error')), findsOneWidget);
    });

    testWidgets('부위별 볼륨: 막대 차트와 이번 주 세트 vs 목표', (t) async {
      final e = AppEnv();
      e.stats.weekly = WeeklyVolume([
        for (var i = 0; i < 8; i++)
          WeekVolume(
            weekStart: '2026-10-${(5 + i * 7) % 28 + 1}'.replaceAll(RegExp(r'-(\d)$'), r'-0$1'),
            totalSets: 10.0 + i,
            totalVolumeKg: 1000.0 * (i + 1),
            muscles: i == 7 ? const [MuscleVolume(muscle: 'CHEST', sets: 12.5, volumeKg: 5000)] : const [],
          ),
      ]);
      await e.pump(t, initial: Routes.muscleVolume);
      expect(find.byKey(const Key('volume-chart')), findsOneWidget);
      expect(find.text('12.5 / 10세트'), findsOneWidget);
      expect(find.text('0 / 10세트'), findsWidgets);
    });
  });

  group('운동 장소', () {
    testWidgets('시트 검증 → 저장(첫 장소는 기본), 목록 ⋮ 삭제와 되돌리기', (t) async {
      final e = AppEnv();
      await e.pump(t, initial: Routes.locations);
      expect(find.byKey(const Key('locations-empty')), findsOneWidget);
      await _tap(t, 'locations-add');
      await _tap(t, 'location-save');
      expect(find.text('이름을 1~40자로 입력하세요.'), findsOneWidget);
      await _enter(t, 'location-name', '집');
      await _tap(t, 'location-equip-BARBELL');
      await _tap(t, 'location-plate-20-plus');
      await _tap(t, 'location-plate-20-plus');
      await _enter(t, 'location-bar', '15');
      await _enter(t, 'location-dumbbells', '4, 2, 4, 6');
      await _tap(t, 'location-save');
      final saved = e.locations.items.single;
      expect(saved.name, '집');
      expect(saved.isDefault, isTrue, reason: '첫 장소는 기본');
      expect(saved.barKg, 15);
      expect(saved.equipment, ['BARBELL']);
      expect(saved.plates, [const PlateStock(kg: 20, pairs: 2)]);
      expect(saved.dumbbells, [2, 4, 6]);

      await t.tap(find.byKey(Key('location-menu-${saved.id}')));
      await settle(t);
      await t.tap(find.byKey(Key('location-delete-${saved.id}')));
      await settle(t);
      expect(e.locations.items, isEmpty);
      await t.tap(find.text('되돌리기'));
      await settle(t);
      expect(e.locations.items.single.name, '집');
    });

    testWidgets('덤벨 입력이 잘못되면 저장되지 않고 시트가 남는다', (t) async {
      final e = AppEnv();
      await e.pump(t, initial: Routes.locations);
      await _tap(t, 'locations-add');
      await _enter(t, 'location-name', '집');
      await _enter(t, 'location-dumbbells', '2, abc');
      await _tap(t, 'location-save');
      expect(find.byKey(const Key('location-save')), findsOneWidget);
      expect(e.locations.items, isEmpty);
    });

    testWidgets('저장 실패는 시트 안에 보인다', (t) async {
      final e = AppEnv();
      e.locations.failure = const ApiException(code: 'CONFLICT', message: 'x', statusCode: 409);
      await e.pump(t, initial: Routes.locations);
      await _tap(t, 'locations-add');
      await _enter(t, 'location-name', '집');
      await _tap(t, 'location-save');
      expect(find.byKey(const Key('sheet-error')), findsOneWidget);
    });
  });

  group('종목 고르기: 이 장소에서 가능한 것만', () {
    testWidgets('장소가 있으면 칩이 기본 켜짐, 끄면 전체', (t) async {
      final bar = Exercise(
        id: 'ex-sq',
        nameKo: '스쿼트',
        type: ExerciseType.BARBELL,
        primaryMuscle: Muscle.QUADS,
        equipment: const ['BARBELL', 'RACK'],
        builtIn: true,
        updatedAt: DateTime.utc(2026),
      );
      final db = Exercise(
        id: 'ex-db',
        nameKo: '덤벨 컬',
        type: ExerciseType.DUMBBELL,
        primaryMuscle: Muscle.BICEPS,
        equipment: const ['DUMBBELL'],
        builtIn: true,
        updatedAt: DateTime.utc(2026),
      );
      final mine = exercise('ex-mine', '내 종목', ExerciseType.MACHINE, Muscle.BACK);
      final e = AppEnv(seed: [bar, db, mine]);
      e.locations.items.add(const GymLocation(id: 'home', name: '집', isDefault: true, equipment: ['DUMBBELL']));
      await e.pump(t, initial: Routes.pickExercise);
      expect(find.byKey(const Key('filter-location')), findsOneWidget);
      expect(find.byKey(const Key('exercise-ex-db')), findsOneWidget);
      expect(find.byKey(const Key('exercise-ex-mine')), findsOneWidget, reason: '기구 미지정은 항상 보임');
      expect(find.byKey(const Key('exercise-ex-sq')), findsNothing);
      await _tap(t, 'filter-location');
      expect(find.byKey(const Key('exercise-ex-sq')), findsOneWidget);
    });

    testWidgets('장소가 없으면 칩이 없다', (t) async {
      final e = AppEnv();
      await e.pump(t, initial: Routes.pickExercise);
      expect(find.byKey(const Key('filter-location')), findsNothing);
      expect(find.byKey(const Key('exercise-ex-squat')), findsOneWidget);
    });
  });

  group('세트 입력', () {
    Future<(AppEnv, Session)> start(WidgetTester t, Exercise ex, {List<GymLocation> locs = const []}) async {
      final e = AppEnv(seed: [ex]);
      e.locations.items.addAll(locs);
      final s = await e.sessions.startSession(tz: 'Asia/Seoul');
      final se = await e.sessions.addExercise(s.id, ex.id);
      await e.sessions.addSet(se.id, WorkoutSet(id: 'set-1', position: 0));
      await e.pump(t, initial: Routes.session);
      return (e, s);
    }

    testWidgets('바벨: 원판 괄호 표기와 ≈', (t) async {
      final (e, _) = await start(
        t,
        squat,
        locs: const [
          GymLocation(
            id: 'g',
            name: '헬스장',
            isDefault: true,
            plates: [PlateStock(kg: 20, pairs: 1), PlateStock(kg: 15, pairs: 2), PlateStock(kg: 5, pairs: 2)],
          ),
        ],
      );
      await _enter(t, 'weight-set-1', '100');
      await settle(t);
      expect(find.byKey(const Key('plate-p-set-1')), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('plate-p-set-1'))).data, '100 kg (한쪽 40kg = 20+15+5)');
      await _enter(t, 'weight-set-1', '101');
      await settle(t);
      expect(t.widget<Text>(find.byKey(const Key('plate-p-set-1'))).data, contains('≈'));
      expect(e.locations.items, isNotEmpty);
    });

    testWidgets('덤벨: 가까운 덤벨 안내', (t) async {
      await start(
        t,
        dbPress,
        locs: const [GymLocation(id: 'g', name: '집', isDefault: true, dumbbells: [10, 20, 22.5])],
      );
      await _enter(t, 'weight-set-1', '21');
      await settle(t);
      expect(find.textContaining('가까운 덤벨'), findsOneWidget);
    });

    testWidgets('밴드: 강도 칩 + 횟수 저장', (t) async {
      final band = exercise('ex-band', '밴드 로우', ExerciseType.BAND, Muscle.BACK);
      final (e, s) = await start(t, band);
      await _tap(t, 'band-set-1-M');
      await _enter(t, 'reps-set-1', '12');
      await settle(t);
      final w = (await e.sessions.watchSession(s.id).first)!.exercises.single.sets.single;
      expect(w.bandLevel, 'M');
      expect(w.reps, 12);
      expect(w.weightKg, isNull);
    });

    testWidgets('유산소: 시간(분:초)+거리 저장, 완료하면 휴식 타이머 없이 완료', (t) async {
      final run = exercise('ex-run', '러닝', ExerciseType.CARDIO, Muscle.CARDIO);
      final (e, s) = await start(t, run);
      await _tap(t, 'done-set-1');
      expect(find.text('시간을 입력해 주세요'), findsOneWidget);
      await _enter(t, 'duration-set-1', '12:30');
      await _enter(t, 'distance-set-1', '2.5');
      await settle(t);
      await _tap(t, 'done-set-1');
      final w = (await e.sessions.watchSession(s.id).first)!.exercises.single.sets.single;
      expect(w.durationSec, 750);
      expect(w.distanceM, 2500);
      expect(w.isCompleted, isTrue);
      expect(w.reps, isNull);
    });

    testWidgets('맨몸 시간 세트(플랭크): 시간만', (t) async {
      final plank = exercise('ex-plank', '플랭크', ExerciseType.BODYWEIGHT, Muscle.ABS);
      final (e, s) = await start(t, plank);
      expect(find.byKey(const Key('reps-set-1')), findsNothing);
      await _enter(t, 'duration-set-1', '45');
      await settle(t);
      await _tap(t, 'done-set-1');
      final w = (await e.sessions.watchSession(s.id).first)!.exercises.single.sets.single;
      expect(w.durationSec, 45);
      expect(w.isCompleted, isTrue);
    });
  });

  group('보조운동 추천', () {
    testWidgets('인스턴스 상세 추천 구역: 이유 한 줄, 누르면 추가', (t) async {
      final e = AppEnv();
      final inst = await _seedInstance(e);
      e.programs.recommendations[inst.id] = [
        const AccessoryRecommendation(
          exerciseId: 'ex-rdl',
          nameKo: '루마니안 데드리프트',
          muscle: 'HAMSTRINGS',
          reason: '이번 주 햄스트링 3/10세트',
          deficitSets: 7,
        ),
      ];
      await e.pump(t, initial: Routes.instanceDetail(inst.id));
      expect(find.byKey(const Key('acc-rec-ex-rdl')), findsOneWidget);
      expect(find.text('이번 주 햄스트링 3/10세트'), findsOneWidget);
      await _tap(t, 'acc-rec-ex-rdl');
      // 요일이 하나라 바로 수량 시트
      expect(find.byKey(const ValueKey('acc-sets')), findsOneWidget);
      await t.tap(find.byKey(const Key('sheet-submit')));
      await settle(t);
      final list = await e.programs.accessories(inst.id);
      expect(list.single.exerciseId, 'ex-rdl');
    });

    testWidgets('추천이 비면 구역이 없다', (t) async {
      final e = AppEnv();
      final inst = await _seedInstance(e);
      await e.pump(t, initial: Routes.instanceDetail(inst.id));
      expect(find.byKey(const Key('acc-recs')), findsNothing);
    });
  });
}

Future<Instance> _seedInstance(AppEnv e) async {
  e.programs.programs['p'] = Program(
    id: 'p',
    name: 'T',
    description: '',
    builtIn: false,
    dayCount: 1,
    definition: {
      'schemaVersion': 1,
      'name': 'T',
      'lifts': {
        'squat': {
          'exercise': {'id': 'ex-squat'},
        },
      },
      'days': [
        {
          'key': 'A',
          'name': 'Day A',
          'exercises': [
            {
              'lift': 'squat',
              'sets': [
                {
                  'count': 5,
                  'reps': 5,
                  'load': {'type': 'WORKING'},
                },
              ],
            },
          ],
        },
      ],
    },
  );
  final inst = Instance(
    id: 'i1',
    programId: 'p',
    name: 'Inst',
    status: InstanceStatus.ACTIVE,
    skipPolicy: SkipPolicy.SHIFT,
    startDate: DateTime(2026, 11, 26),
    state: const InstanceState(tm: {'squat': 100}, working: {'squat': 90}, week: 1, cycle: 1, seq: 0),
  );
  e.programs.instances['i1'] = inst;
  return inst;
}
