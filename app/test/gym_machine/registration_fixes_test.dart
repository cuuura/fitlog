// AI 기구 등록 보완 앱(contracts/v1.2/gym-registration-fixes.md 2·7·8절):
// DTO 파싱(모두 선택)·요청 본문, 오프라인 덤벨 내림 규칙, 원판 장 수 모름, "표준 원판 기준",
// 장소 상세 '확인할 것' 카드(범위 채우기·원판·연결 후보 칩·AI 기구 확인), 덤벨 범위 시트·상태, 기구 시트 제조사·모델·좌우 독립, 배지·표시.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/plates.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/weight_steps.dart';
import 'package:fitlog/features/session/machine_logic.dart';
import 'package:fitlog/features/session/machine_picker.dart';
import 'package:fitlog/features/session/plate_hint.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_env.dart';

WorkoutSet _set(String id, double kg) => WorkoutSet(id: id, position: 0, weightKg: kg, reps: 10);

void main() {
  group('DTO 파싱(모두 선택, 옛 응답 그대로)', () {
    test('옛 장소 응답: 상태·점검 목록 없음, 덤벨은 전부로 본다', () {
      final loc = GymLocation.fromJson({
        'id': 'g',
        'name': '짐',
        'dumbbells': [10, 12],
        'plates': [
          {'kg': 20, 'pairs': 2},
        ],
      });
      expect(loc.dumbbellsStatus, isNull);
      expect(loc.platesStatus, isNull);
      expect(loc.platesAssumed, isNull);
      expect(loc.reviewItems, isEmpty);
      expect(loc.effectiveDumbbellsStatus, ListStatus.COMPLETE);
      expect(loc.plates.single.pairs, 2);
    });

    test('상태·platesAssumed·reviewItems 와 모르는 code·모르는 상태', () {
      final loc = GymLocation.fromJson({
        'id': 'g',
        'name': '짐',
        'dumbbellsStatus': 'PARTIAL',
        'platesStatus': 'WEIRD',
        'platesAssumed': 'STANDARD',
        'reviewItems': [
          {'code': 'DUMBBELLS_PARTIAL', 'message': '덤벨 10~14kg만 있어요'},
          {
            'code': 'MACHINE_UNLINKED',
            'message': 'TORQUE Low Row 에 연결된 종목이 없어요',
            'machineId': 'm1',
            'suggestions': [
              {'exerciseId': 'e1', 'name': '시티드 로우'},
            ],
          },
          {'code': 'MACHINES_UNVERIFIED', 'message': 'AI 기구 2개', 'count': 2},
          {'code': 'FUTURE_THING', 'message': '새 점검'},
        ],
      });
      expect(loc.dumbbellsStatus, ListStatus.PARTIAL);
      expect(loc.platesStatus, isNull);
      expect(loc.platesAssumed, 'STANDARD');
      expect(loc.reviewItems.map((r) => r.code), ['DUMBBELLS_PARTIAL', 'MACHINE_UNLINKED', 'MACHINES_UNVERIFIED', 'FUTURE_THING']);
      expect(loc.reviewItems[1].machineId, 'm1');
      expect(loc.reviewItems[1].suggestions.single.name, '시티드 로우');
      expect(loc.reviewItems[2].count, 2);
      // 기기 캐시 왕복
      final back = GymLocation.fromJson(loc.toJson());
      expect(back.platesAssumed, 'STANDARD');
      expect(back.reviewItems.length, 4);
      expect(back.reviewItems[1].suggestions.single.exerciseId, 'e1');
      expect(back.dumbbellsStatus, ListStatus.PARTIAL);
    });

    test('plates[].pairs 가 null 이면 충분히 있음: 파싱하고 보낼 때 pairs 를 싣지 않는다', () {
      final loc = GymLocation.fromJson({
        'id': 'g',
        'name': '짐',
        'plates': [
          {'kg': 20, 'pairs': null},
          {'kg': 10},
        ],
      });
      expect(loc.plates.map((p) => p.pairs), [null, null]);
      final body = loc.toRequestJson();
      expect((body['plates'] as List).first, {'kg': 20.0});
    });

    test('기구: brand·model·isoLateral·source·verified, 없으면 기본값', () {
      final m = GymMachine.fromJson({
        'id': 'm',
        'name': '로우',
        'brand': 'TORQUE',
        'model': 'LINE Low Row',
        'isoLateral': true,
        'source': 'AI',
        'verified': false,
      });
      expect((m.brand, m.model, m.isoLateral, m.source, m.verified), ('TORQUE', 'LINE Low Row', true, 'AI', false));
      expect(m.needsReview, isTrue);
      expect(m.copyWith(verified: true).needsReview, isFalse);
      final old = GymMachine.fromJson({'id': 'm', 'name': '로우'});
      expect((old.brand, old.model, old.isoLateral, old.source, old.verified, old.needsReview), (null, null, false, null, false, false));
      final back = GymMachine.fromJson(m.toCacheJson());
      expect((back.brand, back.isoLateral, back.source), ('TORQUE', true, 'AI'));
    });

    test('기구 POST 본문과 PATCH 는 brand·model·isoLateral 을 바뀐 것만 보낸다(지우면 null)', () {
      const a = GymMachine(id: 'm', name: '로우');
      const b = GymMachine(id: 'm', name: '로우', brand: 'TORQUE', model: 'X', isoLateral: true);
      expect(b.toJson()['brand'], 'TORQUE');
      expect(b.toJson()['isoLateral'], true);
      expect(a.toJson().containsKey('isoLateral'), isFalse);
      expect(GymMachine.patchBody(a, b), {'brand': 'TORQUE', 'model': 'X', 'isoLateral': true});
      expect(GymMachine.patchBody(b, a), {'brand': null, 'model': null, 'isoLateral': false});
      expect(GymMachine.patchBody(a, a), isEmpty);
    });

    test('장소 PUT: dumbbellRange 를 주면 dumbbells 대신, 상태는 있을 때만', () {
      const loc = GymLocation(id: 'g', name: '짐', dumbbells: [10], dumbbellsStatus: ListStatus.PARTIAL);
      const r = DumbbellRange(fromKg: 2, toKg: 40, stepKg: 2, extra: [45]);
      final body = loc.toRequestJson(dumbbellRange: r);
      expect(body.containsKey('dumbbells'), isFalse);
      expect(body['dumbbellRange'], {'fromKg': 2.0, 'toKg': 40.0, 'stepKg': 2.0, 'extra': [45.0]});
      expect(body['dumbbellsStatus'], 'PARTIAL');
      expect(loc.toRequestJson()['dumbbells'], [10.0]);
      expect(const GymLocation(id: 'g', name: '짐').toRequestJson().containsKey('dumbbellsStatus'), isFalse);
    });

    test('덤벨 범위 2~40 step 2 + 45 는 21개(최대 60개·step 0.5~10 검사)', () {
      const r = DumbbellRange(fromKg: 2, toKg: 40, stepKg: 2, extra: [45]);
      expect(r.expand().length, 21);
      expect(r.expand().last, 45);
      expect(r.valid, isTrue);
      expect(const DumbbellRange(fromKg: 1, toKg: 100, stepKg: 1).valid, isFalse); // 100개
      expect(const DumbbellRange(fromKg: 2, toKg: 40, stepKg: 0.2).valid, isFalse);
      expect(const DumbbellRange(fromKg: 2, toKg: 40, stepKg: 11).valid, isFalse);
      expect(const DumbbellRange(fromKg: 20, toKg: 10, stepKg: 2).valid, isFalse);
    });
  });

  group('오프라인 덤벨 내림 규칙(계약 2절)', () {
    const list = [10.0, 12.0, 14.0];

    test('PARTIAL: 범위 밖(20)은 목록을 쓰지 않고(null), 안(13)은 12', () {
      expect(floorToDumbbellsKg(list, ListStatus.PARTIAL, 20), isNull);
      expect(floorToDumbbellsKg(list, ListStatus.PARTIAL, 13), 12);
      expect(floorToDumbbellsKg(list, ListStatus.PARTIAL, 8), isNull);
      expect(floorToDumbbellsKg(list, ListStatus.PARTIAL, 10), 10);
      expect(floorToDumbbellsKg(list, ListStatus.PARTIAL, 14), 14);
    });

    test('UNKNOWN 도 PARTIAL 과 같다', () {
      expect(floorToDumbbellsKg(list, ListStatus.UNKNOWN, 20), isNull);
      expect(floorToDumbbellsKg(list, ListStatus.UNKNOWN, 13), 12);
    });

    test('COMPLETE(또는 모름=예전 응답): 지금처럼 목록으로 내림', () {
      expect(floorToDumbbellsKg(list, ListStatus.COMPLETE, 20), 14);
      expect(floorToDumbbellsKg(list, null, 20), 14);
      expect(floorToDumbbellsKg(list, ListStatus.COMPLETE, 13), 12);
      expect(floorToDumbbellsKg(const [], ListStatus.COMPLETE, 13), isNull);
    });

    test('기구 변경 계획: PARTIAL 이면 20 은 그대로(무게를 안 바꾼다), 13 은 12 로', () {
      final plan = planMachineChange(
        sets: [_set('a', 20), _set('b', 13)],
        dumbbells: const DumbbellFloor(list, ListStatus.PARTIAL),
      );
      expect(plan.newWeights, [null, 12]);
    });

    test('기구 변경 계획: COMPLETE 면 20 → 14', () {
      final plan = planMachineChange(
        sets: [_set('a', 20)],
        dumbbells: const DumbbellFloor(list, ListStatus.COMPLETE),
      );
      expect(plan.newWeights, [14]);
    });
  });

  group('원판', () {
    test('pairs 가 null 인 원판은 제한 없이 쓴다(계산)', () {
      const gym = GymLocation(id: 'g', name: 'g', plates: [PlateStock(kg: 20), PlateStock(kg: 5, pairs: 1)]);
      final plan = computePlates(weightKg: 20 + 2 * 60, unit: WeightUnit.KG, location: gym)!;
      expect(plan.exact, isTrue);
      expect(plan.plates, [20, 20, 20]);
    });

    test('platesAssumed STANDARD 면 바벨 안내 뒤에 "표준 원판 기준"', () {
      final l = AppLocalizationsKo();
      String? hint(GymLocation g) => plateHintTextFor(l: l, type: ExerciseType.BARBELL, weightKg: 60, unit: WeightUnit.KG, location: g);
      expect(hint(const GymLocation(id: 'g', name: 'g', platesAssumed: 'STANDARD')), '60 kg (한쪽 20kg = 20) · 표준 원판 기준');
      expect(hint(const GymLocation(id: 'g', name: 'g')), '60 kg (한쪽 20kg = 20)');
    });

    test('덤벨 안내: 일부 목록이면 범위 밖 무게엔 가까운 덤벨 안내가 없다', () {
      final l = AppLocalizationsKo();
      String? hint(GymLocation g, double w) =>
          plateHintTextFor(l: l, type: ExerciseType.DUMBBELL, weightKg: w, unit: WeightUnit.KG, location: g);
      const partial = GymLocation(id: 'g', name: 'g', dumbbells: [10, 12, 14], dumbbellsStatus: ListStatus.PARTIAL);
      const complete = GymLocation(id: 'g', name: 'g', dumbbells: [10, 12, 14]);
      expect(hint(partial, 20), isNull);
      expect(hint(partial, 13), isNotNull);
      expect(hint(complete, 20), isNotNull);
    });
  });

  group('화면', () {
    late AppEnv env;

    Future<void> open(WidgetTester t, GymLocation loc) async {
      env = AppEnv();
      env.locations.items.add(loc);
      await env.pump(t, initial: Routes.locations, extraOverrides: [isOnlineProvider.overrideWithValue(true)]);
      await t.tap(find.byKey(Key('location-row-${loc.id}')));
      await settle(t);
    }

    Future<void> tap(WidgetTester t, String key) async {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.tap(find.byKey(Key(key)));
      await settle(t);
    }

    Future<void> type(WidgetTester t, String key, String text) async {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.enterText(find.byKey(Key(key)), text);
      await t.pump();
    }

    GymMachine ai(String id, String name, {List<String> ex = const [], bool verified = false, bool iso = false}) =>
        GymMachine(id: id, name: name, exerciseIds: ex, source: 'AI', verified: verified, isoLateral: iso);

    group('확인할 것 카드', () {
      testWidgets('항목이 없으면 카드가 없다', (t) async {
        await open(t, const GymLocation(id: 'g1', name: '짐박스'));
        expect(find.byKey(const Key('location-review-card')), findsNothing);
      });

      testWidgets('제목은 항목 수, 모르는 code 와 ISO_LATERAL_NO_SINGLE 은 문구만', (t) async {
        await open(
          t,
          const GymLocation(
            id: 'g1',
            name: '짐박스',
            reviewItems: [
              ReviewItem(code: 'ISO_LATERAL_NO_SINGLE', message: '좌우 독립 기구예요'),
              ReviewItem(code: 'SOMETHING_NEW', message: '새로운 점검이에요'),
            ],
          ),
        );
        expect(find.text('확인할 것 2개'), findsOneWidget);
        expect(find.text('좌우 독립 기구예요'), findsOneWidget);
        expect(find.text('새로운 점검이에요'), findsOneWidget);
        expect(find.byType(TextButton), findsWidgets); // 기존 화면 버튼은 있어도 항목 행동 버튼은 없다
        expect(find.byKey(const Key('review-fill-range-0')), findsNothing);
      });

      testWidgets('덤벨 항목: 범위로 채우기 → dumbbellRange 로 저장하고 목록이 21개, 전부', (t) async {
        await open(
          t,
          const GymLocation(
            id: 'g1',
            name: '짐박스',
            dumbbells: [10, 12, 14],
            dumbbellsStatus: ListStatus.PARTIAL,
            reviewItems: [ReviewItem(code: 'DUMBBELLS_PARTIAL', message: '덤벨 10~14kg만 있는 걸로 알고 있어요')],
          ),
        );
        await tap(t, 'review-fill-range-0');
        await type(t, 'range-from', '2');
        await type(t, 'range-to', '40');
        await type(t, 'range-step', '2');
        await type(t, 'range-extra', '45');
        expect(find.byKey(const Key('range-preview')), findsOneWidget);
        expect(find.textContaining('21개'), findsOneWidget);
        await tap(t, 'range-apply');
        final range = env.locations.updateRanges.single!;
        expect((range.fromKg, range.toKg, range.stepKg), (2.0, 40.0, 2.0));
        expect(range.extra, [45.0]);
        final saved = env.locations.items.single;
        expect(saved.dumbbells.length, 21);
        expect(saved.dumbbellsStatus, ListStatus.COMPLETE);
        expect(find.text('덤벨 목록을 채웠어요.'), findsOneWidget);
      });

      testWidgets('범위 시트: 규칙에 안 맞으면 저장하지 않고 안내(간격 0.2)', (t) async {
        await open(
          t,
          const GymLocation(id: 'g1', name: '짐박스', reviewItems: [ReviewItem(code: 'DUMBBELLS_EMPTY', message: '덤벨 목록이 없어요')]),
        );
        await tap(t, 'review-fill-range-0');
        await type(t, 'range-from', '2');
        await type(t, 'range-to', '40');
        await type(t, 'range-step', '0.2');
        await tap(t, 'range-apply');
        expect(find.byKey(const Key('range-error')), findsOneWidget);
        expect(env.locations.updateRanges, isEmpty);
      });

      testWidgets('원판 항목: 원판 입력을 누르면 장소 시트가 열린다', (t) async {
        await open(
          t,
          const GymLocation(
            id: 'g1',
            name: '짐박스',
            platesAssumed: 'STANDARD',
            reviewItems: [ReviewItem(code: 'PLATES_ASSUMED', message: '원판 정보가 없어 표준 원판으로 계산해요')],
          ),
        );
        await tap(t, 'review-edit-plates-0');
        expect(find.byKey(const Key('location-save')), findsOneWidget);
        expect(find.byKey(const Key('location-plate-20')), findsOneWidget);
      });

      testWidgets('미연결 기구: 후보 칩을 누르면 addExerciseIds 로 PATCH 하고 항목이 사라진다', (t) async {
        await open(
          t,
          GymLocation(
            id: 'g1',
            name: '짐박스',
            machines: [ai('m1', 'TORQUE LINE Low Row')],
            reviewItems: const [
              ReviewItem(
                code: 'MACHINE_UNLINKED',
                message: "'TORQUE LINE Low Row' 에 연결된 종목이 없어요",
                machineId: 'm1',
                suggestions: [(exerciseId: 'ex-squat', name: '스쿼트'), (exerciseId: 'ex-bench', name: '벤치 프레스')],
              ),
            ],
          ),
        );
        expect(find.byKey(const Key('review-suggest-m1-ex-squat')), findsOneWidget);
        expect(find.byKey(const Key('review-suggest-m1-ex-bench')), findsOneWidget);
        await tap(t, 'review-suggest-m1-ex-squat');
        expect(env.locations.patchBodies, [
          {
            'addExerciseIds': ['ex-squat'],
          },
        ]);
        expect(env.locations.items.single.machines.single.exerciseIds, ['ex-squat']);
        expect(find.byKey(const Key('location-review-card')), findsNothing);
      });

      testWidgets('AI 기구 확인: 한 번에 확인은 all, 펼쳐서 개별 확인은 machineIds', (t) async {
        await open(
          t,
          GymLocation(
            id: 'g1',
            name: '짐박스',
            machines: [ai('m1', '로우'), ai('m2', '체스트 프레스'), ai('m3', '레그 프레스')],
            reviewItems: const [ReviewItem(code: 'MACHINES_UNVERIFIED', message: 'AI 기구 3개', count: 3)],
          ),
        );
        expect(find.text('AI가 추가한 기구 3개 · 한 번에 확인'), findsOneWidget);
        expect(find.byKey(const Key('review-machine-m1')), findsNothing);
        await tap(t, 'review-verify-toggle');
        expect(find.byKey(const Key('review-machine-m1')), findsOneWidget);
        await tap(t, 'review-verify-m2');
        expect(env.locations.verifyCalls, [
          ['m2'],
        ]);
        expect(env.locations.items.single.machines.map((m) => m.verified), [false, true, false]);
        expect(find.text('AI가 추가한 기구 2개 · 한 번에 확인'), findsOneWidget);
        await tap(t, 'review-verify-all');
        expect(env.locations.verifyCalls.last, isNull);
        expect(env.locations.items.single.machines.every((m) => m.verified), isTrue);
        expect(find.byKey(const Key('location-review-card')), findsNothing);
      });

      testWidgets('확인 호출이 실패하면 오류 문구를 보여 준다', (t) async {
        await open(
          t,
          GymLocation(
            id: 'g1',
            name: '짐박스',
            machines: [ai('m1', '로우')],
            reviewItems: const [ReviewItem(code: 'MACHINES_UNVERIFIED', message: 'AI 기구 1개', count: 1)],
          ),
        );
        env.locations.failure = Exception('offline');
        await tap(t, 'review-verify-all');
        expect(find.text(AppLocalizationsKo().commonError), findsOneWidget);
        expect(find.byKey(const Key('location-review-card')), findsOneWidget);
      });
    });

    group('기구 카드와 시트', () {
      testWidgets("기구 카드: AI·미확인이면 '확인 필요' 배지, 확인했거나 USER 면 없다, 좌우 독립 작은 표시", (t) async {
        await open(
          t,
          GymLocation(
            id: 'g1',
            name: '짐박스',
            machines: [
              ai('m1', '로우', iso: true),
              ai('m2', '체스트 프레스', verified: true),
              const GymMachine(id: 'm3', name: '레그 프레스', source: 'USER', verified: true),
              const GymMachine(id: 'm4', name: '옛 기구'),
            ],
          ),
        );
        expect(find.byKey(const Key('machine-review-badge-m1')), findsOneWidget);
        expect(find.text('확인 필요'), findsOneWidget);
        expect(find.byKey(const Key('machine-review-badge-m2')), findsNothing);
        expect(find.byKey(const Key('machine-review-badge-m3')), findsNothing);
        expect(find.byKey(const Key('machine-review-badge-m4')), findsNothing);
        expect(find.byKey(const Key('machine-iso-mark-m1')), findsOneWidget);
        expect(find.byKey(const Key('machine-iso-mark-m2')), findsNothing);
      });

      testWidgets('기구 카드에 제조사·모델 줄', (t) async {
        await open(
          t,
          const GymLocation(id: 'g1', name: '짐박스', machines: [GymMachine(id: 'm1', name: '로우', brand: 'TORQUE', model: 'LINE Low Row')]),
        );
        expect(find.text('TORQUE LINE Low Row'), findsOneWidget);
      });

      testWidgets('기구 시트: 제조사·모델·좌우 독립을 고치면 바뀐 필드만 PATCH', (t) async {
        await open(t, const GymLocation(id: 'g1', name: '짐박스', machines: [GymMachine(id: 'm1', name: '로우')]));
        await tap(t, 'machine-row-m1');
        await type(t, 'machine-brand', 'TORQUE');
        await type(t, 'machine-model', 'LINE Low Row');
        await tap(t, 'machine-iso-lateral');
        await tap(t, 'machine-save');
        expect(env.locations.patchBodies, [
          {'brand': 'TORQUE', 'model': 'LINE Low Row', 'isoLateral': true},
        ]);
        final saved = env.locations.items.single.machines.single;
        expect((saved.brand, saved.model, saved.isoLateral), ('TORQUE', 'LINE Low Row', true));
        expect(saved.source, 'USER'); // 앱에서 고치면 사용자 확인
        expect(saved.verified, isTrue);
      });

      testWidgets('기구 시트: 비우면 brand·model 은 null 로 지운다', (t) async {
        await open(
          t,
          const GymLocation(id: 'g1', name: '짐박스', machines: [GymMachine(id: 'm1', name: '로우', brand: 'TORQUE', model: 'X')]),
        );
        await tap(t, 'machine-row-m1');
        await type(t, 'machine-brand', '');
        await tap(t, 'machine-save');
        expect(env.locations.patchBodies, [
          {'brand': null},
        ]);
      });
    });

    group('장소 시트', () {
      testWidgets("덤벨 '범위로 추가': 칸이 채워지고 저장은 dumbbellRange, 상태는 전부", (t) async {
        await open(t, const GymLocation(id: 'g1', name: '짐박스', dumbbells: [10], dumbbellsStatus: ListStatus.PARTIAL));
        await tap(t, 'location-detail-edit');
        expect(t.widget<ChoiceChip>(find.byKey(const Key('location-db-status-PARTIAL'))).selected, isTrue);
        await tap(t, 'location-dumbbell-range');
        await type(t, 'range-from', '2');
        await type(t, 'range-to', '40');
        await type(t, 'range-step', '2');
        await type(t, 'range-extra', '45');
        await tap(t, 'range-apply');
        expect(t.widget<ChoiceChip>(find.byKey(const Key('location-db-status-COMPLETE'))).selected, isTrue);
        await tap(t, 'location-save');
        expect(env.locations.updateRanges.single?.expand().length, 21);
        expect(env.locations.items.single.dumbbells.length, 21);
        expect(env.locations.items.single.dumbbellsStatus, ListStatus.COMPLETE);
      });

      testWidgets('범위 뒤에 목록 칸을 직접 고치면 범위가 아니라 목록을 보낸다', (t) async {
        await open(t, const GymLocation(id: 'g1', name: '짐박스'));
        await tap(t, 'location-detail-edit');
        await tap(t, 'location-dumbbell-range');
        await type(t, 'range-from', '2');
        await type(t, 'range-to', '10');
        await type(t, 'range-step', '2');
        await tap(t, 'range-apply');
        await type(t, 'location-dumbbells', '2, 4, 6');
        await tap(t, 'location-save');
        expect(env.locations.updateRanges.single, isNull);
        expect(env.locations.items.single.dumbbells, [2, 4, 6]);
      });

      testWidgets('덤벨 상태 토글: 일부로 저장', (t) async {
        await open(t, const GymLocation(id: 'g1', name: '짐박스', dumbbells: [10, 12]));
        await tap(t, 'location-detail-edit');
        await tap(t, 'location-db-status-PARTIAL');
        await tap(t, 'location-save');
        expect(env.locations.items.single.dumbbellsStatus, ListStatus.PARTIAL);
      });

      testWidgets("원판 장 수 '모름': pairs 없이 저장하고 다시 열면 모름이 켜져 있다", (t) async {
        await open(t, const GymLocation(id: 'g1', name: '짐박스'));
        await tap(t, 'location-detail-edit');
        await tap(t, 'location-plate-20-unknown');
        expect(find.text('장 수 모름'), findsOneWidget);
        await tap(t, 'location-plate-10-plus');
        await tap(t, 'location-save');
        expect(env.locations.items.single.plates, [const PlateStock(kg: 20), const PlateStock(kg: 10, pairs: 1)]);
        await tap(t, 'location-detail-edit');
        expect(t.widget<FilterChip>(find.byKey(const Key('location-plate-20-unknown'))).selected, isTrue);
        expect(t.widget<FilterChip>(find.byKey(const Key('location-plate-10-unknown'))).selected, isFalse);
      });
    });
  });

  group('운동 카드 기구 칩', () {
    testWidgets("좌우 독립 기구면 칩 옆에 작은 '좌우 독립' 표시, 아니면 없음", (tester) async {
      final env = AppEnv();
      env.locations.items.add(
        const GymLocation(
          id: 'gA',
          name: '짐박스',
          isDefault: true,
          machines: [
            GymMachine(id: 'mIso', name: '로우', exerciseIds: ['ex-squat'], isoLateral: true),
            GymMachine(id: 'mPlain', name: '프레스', exerciseIds: ['ex-squat']),
          ],
        ),
      );
      final s = await env.sessions.startSession(tz: 'Asia/Seoul', locationId: 'gA');
      final se = await env.sessions.addExercise(s.id, squat.id, machineId: 'mIso', machineName: '로우');
      await env.pump(tester, initial: Routes.session, extraOverrides: [isOnlineProvider.overrideWithValue(false)]);
      expect(find.byKey(Key('machine-iso-${se.id}')), findsOneWidget);
      expect(find.text('좌우 독립'), findsOneWidget);
      await env.sessions.setExerciseMachine(se.id, machineId: 'mPlain', machineName: '프레스');
      await settle(tester);
      expect(find.byKey(Key('machine-iso-${se.id}')), findsNothing);
    });
  });
}
