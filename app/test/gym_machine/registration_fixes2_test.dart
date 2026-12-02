// AI 기구 등록 보완 2 앱(contracts/v1.2/gym-registration-fixes2.md 1·2절):
// PER_ARM 표기(파싱·시트 선택·원판 안내), 장비·기구 목록 상태(파싱·PUT 본문·토글),
// '확인할 것' 카드의 새 항목 행동, 시작 전 경고 카드의 NOT_REGISTERED 약한 표시.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/location_check_dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/programs/location_check_card.dart';
import 'package:fitlog/features/programs/start_cards.dart' show StartPreviewState;
import 'package:fitlog/core/api/program_dto.dart' show StartPreview;
import 'package:fitlog/features/session/machine_picker.dart' show isOnlineProvider;
import 'package:fitlog/features/session/plate_hint.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:fitlog/l10n/gen/app_localizations_en.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_env.dart';

void main() {
  group('파싱(모두 선택, 옛 응답 그대로)', () {
    test('loadBasis PER_ARM 파싱·왕복, 모르는 값은 null', () {
      final m = GymMachine.fromJson({'id': 'm', 'name': 'MTS', 'loadBasis': 'PER_ARM'});
      expect(m.loadBasis, LoadBasis.PER_ARM);
      expect(m.toJson()['loadBasis'], 'PER_ARM');
      expect(GymMachine.fromJson(m.toCacheJson()).loadBasis, LoadBasis.PER_ARM);
      expect(GymMachine.fromJson({'id': 'm', 'name': 'x', 'loadBasis': 'PER_LEG'}).loadBasis, isNull);
      expect(GymMachine.patchBody(const GymMachine(id: 'm', name: 'x'), m), containsPair('loadBasis', 'PER_ARM'));
    });

    test('장소: equipmentStatus·machinesStatus, 없으면 전부로 본다, 모르는 값은 null', () {
      final old = GymLocation.fromJson({'id': 'g', 'name': '짐'});
      expect((old.equipmentStatus, old.machinesStatus), (null, null));
      expect(old.effectiveEquipmentStatus, ListStatus.COMPLETE);
      expect(old.effectiveMachinesStatus, ListStatus.COMPLETE);
      final loc = GymLocation.fromJson({'id': 'g', 'name': '짐', 'equipmentStatus': 'PARTIAL', 'machinesStatus': 'UNKNOWN'});
      expect(loc.equipmentStatus, ListStatus.PARTIAL);
      expect(loc.machinesStatus, ListStatus.UNKNOWN);
      expect(GymLocation.fromJson({'id': 'g', 'name': '짐', 'equipmentStatus': 'WEIRD'}).equipmentStatus, isNull);
      final back = GymLocation.fromJson(loc.toJson());
      expect((back.equipmentStatus, back.machinesStatus), (ListStatus.PARTIAL, ListStatus.UNKNOWN));
    });

    test('장소 PUT 본문: 상태는 있을 때만 싣는다', () {
      const loc = GymLocation(id: 'g', name: '짐', equipmentStatus: ListStatus.PARTIAL, machinesStatus: ListStatus.COMPLETE);
      final body = loc.toRequestJson();
      expect(body['equipmentStatus'], 'PARTIAL');
      expect(body['machinesStatus'], 'COMPLETE');
      expect(body.containsKey('machines'), isFalse);
      final none = const GymLocation(id: 'g', name: '짐').toRequestJson();
      expect(none.containsKey('equipmentStatus'), isFalse);
      expect(none.containsKey('machinesStatus'), isFalse);
      expect(loc.copyWith(machinesStatus: ListStatus.PARTIAL).toRequestJson()['machinesStatus'], 'PARTIAL');
    });

    test('locationCheck reason: NOT_REGISTERED, 없거나 모르는 값은 기존처럼', () {
      final c = LocationCheck.tryParse({
        'locationName': '짐',
        'unavailable': [
          {'exerciseId': 'a', 'exerciseName': 'A', 'reason': 'NOT_REGISTERED'},
          {'exerciseId': 'b', 'exerciseName': 'B', 'reason': 'NO_EQUIPMENT'},
          {'exerciseId': 'c', 'exerciseName': 'C'},
          {'exerciseId': 'd', 'exerciseName': 'D', 'reason': 5},
        ],
      })!;
      expect(c.unavailable.map((u) => u.notRegistered), [true, false, false, false]);
      expect(c.unavailable[1].reason, 'NO_EQUIPMENT');
      expect(c.unavailable[2].reason, isNull);
    });
  });

  group('PER_ARM 원판 안내', () {
    const plates = [PlateStock(kg: 20, pairs: 4), PlateStock(kg: 10, pairs: 4), PlateStock(kg: 5, pairs: 4)];
    const gym = GymLocation(id: 'g', name: 'g', plates: plates);

    String? hint(AppLocalizations l, GymMachine m, double kg, {GymLocation loc = gym}) =>
        plateHintTextFor(l: l, type: ExerciseType.MACHINE, weightKg: kg, unit: WeightUnit.KG, location: loc, machine: m);

    test('한쪽 팔 30 = 한쪽에 20+10(PER_SIDE 의 한쪽 계산과 같다), 빈 무게는 안내에 안 낀다', () {
      final l = AppLocalizationsKo();
      const arm = GymMachine(id: 'm', name: 'MTS', loadBasis: LoadBasis.PER_ARM, emptyWeightKg: 10);
      const side = GymMachine(id: 'm', name: 'MTS', loadBasis: LoadBasis.PER_SIDE);
      final armHint = hint(l, arm, 30)!;
      expect(armHint, startsWith('30 kg ('));
      expect(armHint, contains('한쪽 팔'));
      expect(armHint, isNot(contains('별도')));
      // PER_SIDE 는 양쪽 합계(60)라서 같은 원판 조합이 나온다.
      final sideHint = hint(l, side, 60)!;
      expect(armHint.substring(armHint.indexOf('(')).replaceAll('한쪽 팔', '한쪽'), sideHint.substring(sideHint.indexOf('(')));
    });

    test('맞출 수 없으면 가까운 아래 무게(≈)를 한쪽 기준으로 보여 준다', () {
      final l = AppLocalizationsKo();
      const arm = GymMachine(id: 'm', name: 'MTS', loadBasis: LoadBasis.PER_ARM);
      // 한쪽 32.5 는 5 kg 단위로 못 맞춘다 → 한쪽 30(≈)
      expect(hint(l, arm, 32.5)!, contains('≈ 30kg'));
    });

    test('영어 문구, 원판이 없으면 안내 없음', () {
      final l = AppLocalizationsEn();
      const arm = GymMachine(id: 'm', name: 'MTS', loadBasis: LoadBasis.PER_ARM);
      expect(hint(l, arm, 30)!, contains('One arm'));
      expect(hint(l, arm, 0), isNull);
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

    test('표기 라벨은 ko·en 모두 있다', () {
      expect(AppLocalizationsKo().machBasisPerArm, '한쪽 팔');
      expect(AppLocalizationsEn().machBasisPerArm, 'One arm');
    });

    testWidgets("기구 시트: '한쪽 팔' 표기를 고르면 PATCH 로 PER_ARM 을 보내고, 카드에 표기가 보인다", (t) async {
      await open(t, const GymLocation(id: 'g1', name: '짐박스', machines: [GymMachine(id: 'm1', name: 'MTS')]));
      await tap(t, 'machine-row-m1');
      await tap(t, 'machine-basis-PER_ARM');
      await tap(t, 'machine-save');
      expect(env.locations.patchBodies.single, {'loadBasis': 'PER_ARM'});
      expect(env.locations.items.single.machines.single.loadBasis, LoadBasis.PER_ARM);
      expect(find.textContaining('한쪽 팔'), findsWidgets);
    });

    testWidgets('장소 시트: 장비 전부/일부 토글을 일부로 저장', (t) async {
      await open(t, const GymLocation(id: 'g1', name: '짐박스', equipment: ['BARBELL']));
      await tap(t, 'location-detail-edit');
      expect(t.widget<ChoiceChip>(find.byKey(const Key('location-eq-status-COMPLETE'))).selected, isTrue); // 옛 응답은 전부
      await tap(t, 'location-eq-status-PARTIAL');
      await tap(t, 'location-save');
      expect(env.locations.items.single.equipmentStatus, ListStatus.PARTIAL);
      // 다시 열면 일부가 켜져 있다
      await tap(t, 'location-detail-edit');
      expect(t.widget<ChoiceChip>(find.byKey(const Key('location-eq-status-PARTIAL'))).selected, isTrue);
    });

    testWidgets('기구 목록 머리 토글: 눌러 일부로 PUT(기구는 보내지 않는다), 같은 걸 또 누르면 호출 없음', (t) async {
      await open(
        t,
        const GymLocation(id: 'g1', name: '짐박스', machinesStatus: ListStatus.COMPLETE, machines: [GymMachine(id: 'm1', name: '로우')]),
      );
      expect(t.widget<ChoiceChip>(find.byKey(const Key('machines-status-COMPLETE'))).selected, isTrue);
      final before = env.locations.updateRanges.length;
      await tap(t, 'machines-status-COMPLETE');
      expect(env.locations.updateRanges.length, before);
      await tap(t, 'machines-status-PARTIAL');
      expect(env.locations.updateRanges.length, before + 1);
      final saved = env.locations.items.single;
      expect(saved.machinesStatus, ListStatus.PARTIAL);
      expect(saved.machines.single.id, 'm1'); // 기구는 그대로
      expect(saved.toRequestJson()['machinesStatus'], 'PARTIAL');
      expect(t.widget<ChoiceChip>(find.byKey(const Key('machines-status-PARTIAL'))).selected, isTrue);
    });

    testWidgets('기구 목록 토글이 실패하면 오류 문구', (t) async {
      await open(t, const GymLocation(id: 'g1', name: '짐박스', machinesStatus: ListStatus.COMPLETE));
      env.locations.failure = Exception('x');
      await tap(t, 'machines-status-PARTIAL');
      expect(find.text(AppLocalizationsKo().commonError), findsOneWidget);
    });

    group('확인할 것 카드: 새 항목', () {
      testWidgets('EQUIPMENT_PARTIAL: 장비 확인을 누르면 장소 시트가 열린다', (t) async {
        await open(
          t,
          const GymLocation(
            id: 'g1',
            name: '짐박스',
            equipment: ['BARBELL'],
            equipmentStatus: ListStatus.PARTIAL,
            reviewItems: [ReviewItem(code: 'EQUIPMENT_PARTIAL', message: '장비 목록이 일부일 수 있습니다.')],
          ),
        );
        expect(find.text('장비 목록이 일부일 수 있습니다.'), findsOneWidget);
        await tap(t, 'review-open-location-0');
        expect(find.byKey(const Key('location-eq-status-PARTIAL')), findsOneWidget);
      });

      testWidgets("MACHINES_PARTIAL: '목록이 전부예요'는 machinesStatus COMPLETE 로 저장하고 항목은 서버 응답대로", (t) async {
        await open(
          t,
          const GymLocation(
            id: 'g1',
            name: '짐박스',
            machinesStatus: ListStatus.PARTIAL,
            machines: [GymMachine(id: 'm1', name: '로우')],
            reviewItems: [ReviewItem(code: 'MACHINES_PARTIAL', message: '기구 목록이 일부일 수 있습니다.')],
          ),
        );
        expect(find.text('목록이 전부예요'), findsOneWidget);
        await tap(t, 'review-machines-complete-0');
        expect(env.locations.items.single.machinesStatus, ListStatus.COMPLETE);
        expect(env.locations.items.single.machines.length, 1);
        expect(find.text('전부로 표시했어요.'), findsOneWidget);
        expect(t.widget<ChoiceChip>(find.byKey(const Key('machines-status-COMPLETE'))).selected, isTrue);
      });

      testWidgets('MACHINES_PARTIAL 저장이 실패하면 오류 문구, 상태는 그대로', (t) async {
        await open(
          t,
          const GymLocation(
            id: 'g1',
            name: '짐박스',
            machinesStatus: ListStatus.PARTIAL,
            reviewItems: [ReviewItem(code: 'MACHINES_PARTIAL', message: '기구 목록이 일부일 수 있습니다.')],
          ),
        );
        env.locations.failure = Exception('x');
        await tap(t, 'review-machines-complete-0');
        expect(find.text(AppLocalizationsKo().commonError), findsOneWidget);
        expect(env.locations.items.single.machinesStatus, ListStatus.PARTIAL);
      });

      testWidgets('ISO_LATERAL_BASIS: 문구와 함께 그 기구 시트를 열 수 있다, 기구를 모르면 문구만', (t) async {
        await open(
          t,
          const GymLocation(
            id: 'g1',
            name: '짐박스',
            machines: [GymMachine(id: 'm1', name: 'MTS 로우', isoLateral: true, loadBasis: LoadBasis.PER_SIDE)],
            reviewItems: [
              ReviewItem(code: 'ISO_LATERAL_BASIS', message: '좌우 독립 기구는 한쪽 무게(PER_ARM)로 적는 것을 권장해요.', machineId: 'm1'),
              ReviewItem(code: 'ISO_LATERAL_BASIS', message: '다른 기구 문구', machineId: 'gone'),
            ],
          ),
        );
        expect(find.text('좌우 독립 기구는 한쪽 무게(PER_ARM)로 적는 것을 권장해요.'), findsOneWidget);
        expect(find.byKey(const Key('review-open-machine-1')), findsNothing);
        await tap(t, 'review-open-machine-0');
        expect(find.byKey(const Key('machine-basis-PER_ARM')), findsOneWidget);
        await tap(t, 'machine-basis-PER_ARM');
        await tap(t, 'machine-save');
        expect(env.locations.patchBodies.single, {'loadBasis': 'PER_ARM'});
      });
    });
  });

  group('시작 전 경고 카드: NOT_REGISTERED', () {
    const check = {
      'locationId': 'loc1',
      'locationName': '동네짐',
      'unavailable': [
        {
          'liftKey': 'squat',
          'exerciseId': 'ex-squat',
          'exerciseName': '스쿼트',
          'reason': 'NOT_REGISTERED',
          'missing': ['RACK'],
          'alternatives': [
            {'exerciseId': 'ex-goblet', 'name': '고블릿 스쿼트', 'atLocation': 'EQUIPMENT'},
          ],
        },
        {
          'exerciseId': 'ex-bbrow',
          'exerciseName': '바벨 로우',
          'reason': 'NO_EQUIPMENT',
          'missing': ['BARBELL'],
        },
      ],
    };

    Future<void> pumpCard(WidgetTester t, Locale locale) async {
      final notifier = ValueNotifier(StartPreviewState(data: StartPreview(inputsTm: const {}, locationCheck: LocationCheck.tryParse(check))));
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: LocationCheckCard(definition: const {}, preview: notifier, slotChoices: ValueNotifier({})),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('loc-check-expansion')));
      await t.pumpAndSettle();
    }

    testWidgets('NOT_REGISTERED 는 약한 문구 + 대안은 그대로, NO_EQUIPMENT 는 문구 없음', (t) async {
      await pumpCard(t, const Locale('ko'));
      expect(find.byKey(const Key('loc-check-not-registered-squat')), findsOneWidget);
      expect(find.text('이 장소에 등록되지 않음 · 있으면 장비에 추가'), findsOneWidget);
      expect(find.byKey(const Key('loc-check-alt-ex-goblet')), findsOneWidget);
      expect(find.byKey(const Key('loc-check-not-registered-ex-bbrow')), findsNothing);
      expect(find.text('바벨 로우'), findsOneWidget);
      final style = t.widget<Text>(find.text('이 장소에 등록되지 않음 · 있으면 장비에 추가')).style!;
      expect(style.color, isNotNull);
    });

    testWidgets('영어 문구', (t) async {
      await pumpCard(t, const Locale('en'));
      expect(find.textContaining('Not registered at this location'), findsOneWidget);
    });
  });
}
