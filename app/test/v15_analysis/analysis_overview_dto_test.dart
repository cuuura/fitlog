// analysis-overview.md §1 응답을 DTO 로 읽고, 코드·숫자를 문장으로 조합한다. 모르는 코드·빠진 필드에도 죽지 않는다.
import 'package:fitlog/core/api/analysis_web_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/features/analysis/overview/josa.dart';
import 'package:fitlog/features/analysis/overview/overview_text.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_analysis.dart';

final ko = lookupAppLocalizations(const Locale('ko'));
final en = lookupAppLocalizations(const Locale('en'));

DecisionItem item(Map<String, Object?> j) => DecisionItem.fromJson(j);

void main() {
  test('기록이 적은 상태: 유추 3대·종목·몸·흐름을 읽는다', () {
    final d = AnalysisOverview.fromJson(overviewJson());
    expect(d.program!.weekNo, 3);
    expect(d.decision.headline, DecisionHeadline.justStarted);
    expect(d.decision.items.map((i) => i.key), [
      DecisionKey.volume,
      DecisionKey.deload,
      DecisionKey.intensity,
      DecisionKey.exercise,
      DecisionKey.days,
    ], reason: '서버 순서 그대로');
    final bench = d.strength.lifts[1];
    expect(bench.source, StrengthSource.inferred);
    expect(bench.derived, isTrue);
    expect(bench.status, ProgressStatus.first, reason: "'NEW'");
    expect(bench.forecast!.kind, ForecastKind.plan);
    expect(d.exercises.last.baseline, isNull);
    expect(d.musclesBasis, MusclesBasis.plan);
    expect(d.body.status, BodyStatus.losingMostlyFat);
    expect(d.body.compositionTo!.fatKg, 22.7);
    expect(d.flow.weeks[7].light, isTrue);
    expect(d.flow.nextLightWeekNo, 8);
  });

  test('빈 응답·모르는 코드·빠진 필드', () {
    final e = AnalysisOverview.fromJson({});
    expect(e.program, isNull);
    expect(e.strength.totalKg, isNull);
    expect(e.decision.items, isEmpty);
    expect(e.body.status, BodyStatus.unknown);
    final u = AnalysisOverview.fromJson({
      'decision': {
        'headline': 'MOON',
        'items': [
          {'key': 'SLEEP', 'action': 'NAP', 'reason': 'DREAM'},
        ],
      },
      'strength': {
        'lifts': [
          {
            'key': 'CURL',
            'source': 'GUESS',
            'status': 'WARP',
            'forecast': {'kind': 'X'},
          },
        ],
      },
      'body': {
        'status': 'NEW_STATUS',
        'composition': {
          'to': {'weightKg': 80},
        },
      },
      'exercises': [
        {'meaning': 'FLY', 'status': 'ZZZ'},
      ],
      'musclesBasis': 'ELSE',
    });
    expect(u.decision.headline, DecisionHeadline.unknown);
    expect(u.strength.lifts.single.forecast, isNull, reason: '값 없는 예상은 버린다');
    expect(u.body.compositionTo, isNull);
    final i = u.decision.items.single;
    expect(i.isChange, isFalse);
    expect(headlineText(ko, u.decision), '아래 근거를 확인해 보세요');
    expect(decisionKeyText(ko, i.key), '그 밖');
    expect(actionText(ko, i), '근거 확인');
    expect(reasonText(ko, i), '');
    expect(basisText(ko, u.strength.lifts.single, (_) => WeightUnit.KG), '');
    expect(changeChip(ko, u.exercises.single, WeightUnit.KG).$1, '그대로');
    expect(bodySay(ko, u.body, WeightUnit.KG), isNull);
    expect(ovMuscle(ko, 'TAIL'), '');
  });

  test('판단 문구: 바꿀 것', () {
    final d = Decision.fromJson(richOverviewJson()['decision']! as Map<String, Object?>);
    expect(headlineText(ko, d), '이번 주에 끝나요. 다음에는 3가지를 바꿔 보세요');
    expect(
      [for (final i in d.items) actionText(ko, i)],
      ['한 주 쉬어 가기', '벤치프레스 횟수 바꾸기', '인클라인 벤치프레스 바꾸기', '유지', '4일 유지'],
    );
    expect(
      [for (final i in d.items) reasonText(ko, i)],
      ['8주 동안 가벼운 주가 없었어요', '벤치프레스가 4주째 늘지 않아요', '인클라인 벤치프레스 세트 성공률이 62%예요', '큰 부위 세트가 알맞아요', '출석률 93%로 잘 지키고 있어요'],
    );
  });

  test('판단 문구: 운동량·일수·대기', () {
    final add = item({
      'key': 'VOLUME',
      'action': 'ADD',
      'reason': 'BELOW_TARGET',
      'muscles': ['HAMSTRINGS'],
      'sets': 4,
      'value': 6.0,
      'target': 10.0,
    });
    expect(actionText(ko, add), '햄스트링 +4세트');
    expect(reasonText(ko, add, basis: MusclesBasis.plan), '계획을 다 해도 햄스트링 세트가 주 6개로, 목표 10개보다 적어요');
    expect(reasonText(ko, add, basis: MusclesBasis.recent), '햄스트링 세트가 주 6개로, 목표 10개보다 적어요');
    final less = item({'key': 'DAYS', 'action': 'REDUCE', 'reason': 'ATTENDANCE_LOW', 'days': 3, 'value': 0.6});
    expect(actionText(ko, less), '주 3일로 줄이기');
    expect(reasonText(ko, less), '출석률이 60%예요');
    final count = item({'key': 'DAYS', 'action': 'KEEP', 'reason': 'ATTENDANCE', 'days': 4, 'count': 3, 'target': 4});
    expect(reasonText(ko, count), '지금까지 4번 중 3번 했어요');
    final wait = item({'key': 'INTENSITY', 'action': 'WAIT', 'reason': 'NEED_SETS', 'count': 8});
    expect(actionText(ko, wait), '판단 전');
    expect(reasonText(ko, wait), '목표 있는 세트를 8개 더 하면 판단할 수 있어요');
    expect(actionText(en, add), 'Hamstrings +4 sets');
    // 숫자가 빠져도 문장이 된다.
    for (final r in DecisionReason.values) {
      for (final a in DecisionAction.values) {
        final bare = DecisionItem(key: DecisionKey.volume, action: a, reason: r);
        expect(actionText(ko, bare), isNotEmpty);
        expect(reasonText(ko, bare), r == DecisionReason.unknown ? isEmpty : isNotEmpty);
      }
    }
  });

  test('조사', () {
    expect(josaSubject('벤치프레스'), '가');
    expect(josaSubject('레그 컬'), '이');
    expect(josaTopic('레그 컬'), '은');
    expect(josaSubject('레그 컬 (머신)'), '이');
    expect(josaSubject('스쿼트·데드리프트'), '가');
  });

  test('변화 칩: 보조는 줄이면 발전, 세션 4번 미만 하락은 경고가 아니다', () {
    final rows = AnalysisOverview.fromJson(richOverviewJson()).exercises;
    final assist = rows.firstWhere((e) => e.meaning == ExerciseMeaning.assisted);
    expect(changeChip(ko, assist, WeightUnit.KG), ('보조 5 kg 줄임', ChipKind.good));
    expect(changeChip(ko, rows.first, WeightUnit.KG), ('줄어드는 중', ChipKind.bad));
    const early = ExerciseProgressRow(
      status: ProgressStatus.down,
      sessions: 2,
      meaning: ExerciseMeaning.normal,
      deltaReps: -2,
    );
    expect(changeChip(ko, early, WeightUnit.KG), ('−2회', ChipKind.neutral));
    const lighterMoreReps = ExerciseProgressRow(
      status: ProgressStatus.up,
      sessions: 6,
      meaning: ExerciseMeaning.normal,
      deltaKg: -2.5,
      deltaReps: 2,
    );
    expect(changeChip(ko, lighterMoreReps, WeightUnit.KG), ('+2회', ChipKind.good));
  });

  test('끝 문장: 모자란 부위와 몸의 변화', () {
    final few = AnalysisOverview.fromJson(overviewJson());
    expect(shortMuscles(few.muscles).map((s) => s.$1), ['HAMSTRINGS', 'BICEPS']);
    expect(muscleSay(ko, few.muscles).$1, '계획을 다 해도 모자란 곳.');
    expect(bodySay(ko, few.body, WeightUnit.KG)!.$1, '줄어든 1.3 kg 중 1.1 kg이 지방이에요.');
  });

  test('부위 문장: 모두 목표의 70% 이상이면 조금 모자란 곳, 하나라도 아래면 모자란 곳', () {
    const quads = MuscleSets(muscle: 'QUADS', done: 4, planned: 3, target: 10);
    const chest = MuscleSets(muscle: 'CHEST', done: 10, target: 10);
    expect(muscleSay(ko, const [chest, quads]).$1, '목표에 조금 모자란 곳.');
    const low = MuscleSets(muscle: 'QUADS', done: 4, planned: 2.5, target: 10);
    expect(muscleSay(ko, const [chest, low]).$1, '계획을 다 해도 모자란 곳.');
  });

  test('부위 줄: 등은 광배근과 합친 값 한 줄, 합친 값이 없으면 그대로', () {
    const lats = MuscleSets(muscle: 'LATS', done: 4, target: 10);
    const chest = MuscleSets(muscle: 'CHEST', done: 5, target: 10);
    const back = MuscleSets(muscle: 'BACK', done: 3, target: 10, groupDone: 7, groupPlanned: 3);
    final rows = displayMuscles(const [chest, back, lats]);
    expect(rows.map((m) => m.muscle), ['CHEST', 'BACK']);
    expect((rows[1].done, rows[1].planned), (7, 3));
    const plain = MuscleSets(muscle: 'BACK', done: 3, target: 10);
    expect(displayMuscles(const [plain, lats]).length, 2);
  });

  test('접었을 때: 경고 최대 4, 느는 종목 최대 2, 나머지로 채움', () {
    ExerciseProgressRow row(String id, ProgressStatus s) => ExerciseProgressRow(exerciseId: id, status: s, sessions: 5);
    final rows = [
      for (var i = 0; i < 7; i++) row('w$i', ProgressStatus.stalled),
      for (var i = 0; i < 3; i++) row('u$i', ProgressStatus.up),
    ];
    expect(collapsedExercises(rows).map((e) => e.exerciseId), ['w0', 'w1', 'w2', 'w3', 'u0', 'u1']);
    expect(collapsedExercises([rows[0], row('s', ProgressStatus.same), rows[7]]).map((e) => e.exerciseId), [
      'w0',
      'u0',
      's',
    ]);
  });

  test('흐름 문장: 남은 세트가 없거나 아직 한 세트가 없을 때', () {
    String lead(int done, int planned) => flowSay(
      ko,
      OverviewFlow(weeks: const [FlowWeek(done: 1)], currentDone: done, currentPlanned: planned),
      hasProgram: true,
    ).$1;
    expect(lead(30, 0), '이번 주 30세트를 했어요.');
    expect(lead(0, 48), '이번 주 계획은 48세트예요.');
    expect(lead(26, 22), '이번 주 26세트 완료, 22세트 남음.');
    expect(lead(0, 0), '이번 주는 아직 세트가 없어요.');
  });

  test('등은 groupDone·groupPlanned 로 판단, 없으면 등·광배 중 큰 값', () {
    const lats = MuscleSets(muscle: 'LATS', done: 4, target: 10);
    expect(shortMuscles(const [MuscleSets(muscle: 'BACK', done: 3, target: 10), lats]).single, ('BACK', 4.0, 10.0));
    final grouped = MuscleSets.fromJson({'muscle': 'BACK', 'done': 3, 'target': 10, 'groupDone': 7, 'groupPlanned': 3});
    expect(shortMuscles([grouped, lats]), isEmpty);
  });

  test('회복주 문구', () {
    final i = item({'key': 'DELOAD', 'action': 'KEEP', 'reason': 'PLANNED_WEEK', 'week': 8});
    expect(actionText(ko, i), '계획대로 8주차에');
  });

  test('wideReps·lowStart', () {
    expect(PlateauExercise.fromJson({'exerciseId': 'a', 'nameKo': 'b', 'wideReps': true}).wideReps, isTrue);
    expect(
      ProgramHighlights.fromJson({
        'bestGain': {'instanceId': 'i', 'lowStart': true},
      }).bestGainLowStart,
      isTrue,
    );
    expect(ProgramHighlights.fromJson({}).bestGainLowStart, isFalse);
  });
}
