// 원판 장착 무게 보정 앱(contracts/v1.2/plate-loadout.md 1·3·4절): 계산기 공통 벡터, 서버 조합 파싱·안내,
// 오프라인 기구 변경 내림(원판 프로필), "원판 미등록 · 확인 필요" 문구.
import 'dart:convert';
import 'dart:io';

import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/plate_loadout.dart';
import 'package:fitlog/core/settings/plate_display.dart';
import 'package:fitlog/core/monday_first.dart' show appLocalizationsDelegates;
import 'package:fitlog/features/locations/locations_logic.dart';
import 'package:fitlog/features/session/machine_logic.dart';
import 'package:fitlog/features/session/plate_hint.dart';
import 'package:fitlog/l10n/gen/app_localizations.dart';
import 'package:fitlog/l10n/gen/app_localizations_en.dart';
import 'package:fitlog/l10n/gen/app_localizations_ko.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

List<PlateStock> _plates(List<dynamic> raw) => [
  for (final p in raw) PlateStock(kg: (p['kg'] as num).toDouble(), pairs: (p['pairs'] as num?)?.toInt()),
];

const _std = [PlateStock(kg: 2.5), PlateStock(kg: 5), PlateStock(kg: 10), PlateStock(kg: 20)];

WorkoutSet _set(String id, double kg, {bool warmup = false}) =>
    WorkoutSet(id: id, position: 0, weightKg: kg, reps: 5, isWarmup: warmup);

void main() {
  final l = AppLocalizationsKo();

  group('공통 벡터', () {
    final file = File('../contracts/v1.2/plate-loadout-vectors.json');
    final json = jsonDecode(file.readAsStringSync()) as Map;
    final cases = json['cases'] as List;
    PlateLoadout calcOf(Map v) => PlateLoadout(
      plates: _plates(v['plates'] as List),
      basis: plateBasisFrom(v['basis'])!,
      emptyKg: (v['emptyKg'] as num).toDouble(),
    );
    List<double> kgs(List raw) => [for (final k in raw) (k as num).toDouble()];

    test('벡터 파일이 비어 있지 않다', () => expect(cases, isNotEmpty));
    for (final v in cases) {
      test(v['name'] as String, () {
        final calc = calcOf(v as Map);
        final target = (v['target'] as num).toDouble();
        final floor = calc.floor(target);
        expect(floor, (v['floor'] as num).toDouble());
        expect(calc.ceil(target), (v['ceil'] as num).toDouble());
        expect(calc.combo(floor), kgs(v['perSide'] as List));
      });
    }
    for (final v in json['combos'] as List) {
      test('combo ${v['weight']} ${v['basis']}', () {
        final got = calcOf(v as Map).combo((v['weight'] as num).toDouble());
        expect(got, v['perSide'] == null ? isNull : kgs(v['perSide'] as List));
      });
    }
  });

  group('계산기', () {
    test('PER_SIDE 구성 가능 무게는 5kg 배수, 오름차순', () {
      final c = PlateLoadout(plates: _std, basis: PlateBasis.PER_SIDE);
      final v = c.values();
      expect(v.first, 0);
      expect(v.every((e) => e % 5 == 0), isTrue);
      expect([...v]..sort(), v);
    });

    test('쌍 수 제한: 20kg 1쌍·10kg 1쌍·5·2.5 충분하면 PER_SIDE 구성 불가 무게는 내린다', () {
      final c = PlateLoadout(
        plates: const [PlateStock(kg: 20, pairs: 1), PlateStock(kg: 10, pairs: 1), PlateStock(kg: 5), PlateStock(kg: 2.5)],
        basis: PlateBasis.PER_SIDE,
      );
      expect(c.floor(100), 100); // 한쪽 50 = 20+10+5×4
      expect(c.combo(100), [20, 10, 5, 5, 5, 5]);
      final only20 = PlateLoadout(plates: const [PlateStock(kg: 20, pairs: 1)], basis: PlateBasis.PER_SIDE);
      expect(only20.floor(100), 40);
      expect(only20.ceil(100), 40);
    });

    test('원판 없으면 0(빈 무게)만', () {
      final c = PlateLoadout(plates: const [], basis: PlateBasis.TOTAL, emptyKg: 20);
      expect(c.values(), [20]);
      expect(c.floor(100), 20);
    });

    test('한쪽 합이 같은 구성 중 장수 최소·무거운 원판 우선', () {
      final c = PlateLoadout(plates: _std, basis: PlateBasis.PER_ARM);
      expect(c.combo(20), [20]);
      expect(c.combo(30), [20, 10]);
      expect(c.combo(1), isNull);
    });
  });

  group('PlannedSet 파싱', () {
    Map<String, Object?> base() => {'plannedSetKey': 'd.0.0', 'targetReps': 5};

    test('옛 응답: 둘 다 null', () {
      final s = PlannedSet.fromJson(base());
      expect(s.plateLoadout, isNull);
      expect(s.stepWarning, isNull);
      expect(s.platesUnknown, isFalse);
    });

    test('plateLoadout·stepSource LOCATION_PLATES', () {
      final s = PlannedSet.fromJson({
        ...base(),
        'targetWeightKg': 75,
        'rawWeightKg': 77.5,
        'stepSource': 'LOCATION_PLATES',
        'plateLoadout': {'perSideKg': [20, 10, 5, 2.5], 'basis': 'PER_SIDE', 'emptyKg': 0},
      });
      expect(s.stepSource, 'LOCATION_PLATES');
      expect(s.plateLoadout!.perSideKg, [20, 10, 5, 2.5]);
      expect(s.plateLoadout!.basis, 'PER_SIDE');
      final round = PlannedSet.fromJson(s.toJson());
      expect(round.plateLoadout!.perSideKg, [20, 10, 5, 2.5]);
    });

    test('stepWarning: 알려진 값과 모르는 값(무시)', () {
      expect(PlannedSet.fromJson({...base(), 'stepWarning': 'PLATES_UNKNOWN'}).platesUnknown, isTrue);
      final other = PlannedSet.fromJson({...base(), 'stepWarning': 'SOMETHING_NEW'});
      expect(other.platesUnknown, isFalse);
    });
  });

  group('원판 안내(plate_hint)', () {
    const loc = GymLocation(id: 'g', name: '짐', plates: _std);
    const note = PlanPlateNote(
      weightKg: 75,
      loadout: PlannedPlateLoadout(perSideKg: [20, 10, 5, 2.5], basis: 'PER_SIDE'),
    );

    test('서버 조합이 있으면 그대로 보여 준다', () {
      final t = plateHintTextFor(l: l, type: ExerciseType.MACHINE, weightKg: 75, unit: WeightUnit.KG, location: loc, plateNote: note);
      expect(t, '75 kg (한쪽 37.5kg = 20+10+5+2.5)');
    });

    test('TOTAL·PER_ARM 도 기준대로', () {
      const total = PlanPlateNote(weightKg: 75, loadout: PlannedPlateLoadout(perSideKg: [20, 5, 2.5], basis: 'TOTAL', emptyKg: 20));
      expect(
        plateHintTextFor(l: l, type: ExerciseType.MACHINE, weightKg: 75, unit: WeightUnit.KG, location: loc, plateNote: total),
        '75 kg (봉 20kg + 한쪽 27.5kg = 20+5+2.5)',
      );
      const arm = PlanPlateNote(weightKg: 27.5, loadout: PlannedPlateLoadout(perSideKg: [20, 5, 2.5], basis: 'PER_ARM'));
      expect(
        plateHintTextFor(l: l, type: ExerciseType.MACHINE, weightKg: 27.5, unit: WeightUnit.KG, location: loc, plateNote: arm),
        '27.5 kg (한쪽 팔 20+5+2.5)',
      );
    });

    test('기록 무게가 계획과 다르면 서버 조합을 쓰지 않고 앱이 계산한다(바벨)', () {
      final t = plateHintTextFor(l: l, type: ExerciseType.BARBELL, weightKg: 60, unit: WeightUnit.KG, location: loc, plateNote: note);
      expect(t, '60 kg (한쪽 20kg = 20)');
    });
  });

  group('오프라인 기구 변경 내림(원판 프로필)', () {
    const loc = GymLocation(id: 'g', name: '짐', plates: _std);
    const plm = GymMachine(id: 'm1', name: '핵스쿼트', kind: MachineKind.PLATE_LOADED);

    List<double?> floorOf(GymLocation? location, GymMachine? machine, ExerciseType? type, List<double> kgs) {
      final calc = plateLoadoutFor(location: location, machine: machine, type: type);
      final profile = calc == null ? null : WeightStepProfile(mode: WeightStepMode.LIST, values: calc.values());
      final plan = planMachineChange(sets: [for (var i = 0; i < kgs.length; i++) _set('s$i', kgs[i])], profile: profile);
      return [for (var i = 0; i < kgs.length; i++) plan.newWeights[i] ?? kgs[i]];
    }

    test('PLATE_LOADED(단계 없음, loadBasis 없음 → PER_SIDE): 77.5→75, 67.5→65, 42.5→40, 157.5→155', () {
      expect(floorOf(loc, plm, ExerciseType.MACHINE, [77.5, 67.5, 42.5, 157.5, 80]), [75, 65, 40, 155, 80]);
    });

    test('SMITH 는 loadBasis 없으면 TOTAL(빈 무게 반영)', () {
      const smith = GymMachine(id: 'm2', name: '스미스', kind: MachineKind.SMITH, emptyWeightKg: 20);
      expect(floorOf(loc, smith, ExerciseType.BARBELL, [77.5, 62.5]), [75, 60]);
    });

    test('PER_ARM(좌우 독립)은 한 팔 원판 합계', () {
      const mts = GymMachine(id: 'm3', name: 'MTS', kind: MachineKind.OTHER, loadBasis: LoadBasis.PER_ARM);
      expect(floorOf(loc, mts, ExerciseType.MACHINE, [28]), [27.5]);
    });

    test('기구 단계가 있으면 원판 프로필을 쓰지 않는다', () {
      final withSteps = GymMachine(
        id: 'm4',
        name: '단계',
        kind: MachineKind.PLATE_LOADED,
        weightSteps: const WeightStepProfile(mode: WeightStepMode.STEP, step: 5),
      );
      expect(plateLoadoutFor(location: loc, machine: withSteps, type: ExerciseType.MACHINE), isNull);
    });

    test('원판 미등록·핀/스택 기구·STACK 은 해당 없음', () {
      expect(plateLoadoutFor(location: const GymLocation(id: 'g', name: '짐'), machine: plm, type: ExerciseType.MACHINE), isNull);
      const pin = GymMachine(id: 'p', name: '핀', kind: MachineKind.PIN, loadBasis: LoadBasis.STACK);
      expect(plateLoadoutFor(location: loc, machine: pin, type: ExerciseType.MACHINE), isNull);
      expect(plateLoadoutFor(location: loc, machine: null, type: ExerciseType.DUMBBELL), isNull);
    });

    test('기구 없는 BARBELL: TOTAL, 빈 무게 = 장소 봉', () {
      expect(floorOf(const GymLocation(id: 'g', name: '짐', barKg: 15, plates: _std), null, ExerciseType.BARBELL, [77.5]), [75]);
    });
  });

  group('원판 미등록 문구', () {
    Future<void> pump(WidgetTester t, PlanPlateNote? note, {bool display = true}) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            planPlateNotesProvider.overrideWithValue({
              's1': {'d.0.0': ?note},
            }),
            currentLocationProvider.overrideWithValue(null),
            plateDisplayProvider.overrideWith(() => _FixedDisplay(display)),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: const Scaffold(
              body: PlateHint(hintKey: 'x', exerciseId: 'e', type: ExerciseType.MACHINE, weightKg: 60, sessionId: 's1', plannedSetKey: 'd.0.0'),
            ),
          ),
        ),
      );
      await t.pump();
    }

    testWidgets('PLATES_UNKNOWN 이면 회색 안내', (t) async {
      await pump(t, const PlanPlateNote(weightKg: 60, warning: 'PLATES_UNKNOWN'));
      expect(find.text('원판 미등록 · 확인 필요'), findsOneWidget);
    });

    testWidgets('원판 표기 설정이 꺼져 있어도 경고는 보인다', (t) async {
      await pump(t, const PlanPlateNote(weightKg: 60, warning: 'PLATES_UNKNOWN'), display: false);
      expect(find.text('원판 미등록 · 확인 필요'), findsOneWidget);
    });

    testWidgets('경고 없음·모르는 경고면 없다', (t) async {
      await pump(t, null);
      expect(find.text('원판 미등록 · 확인 필요'), findsNothing);
      await pump(t, const PlanPlateNote(weightKg: 60, warning: 'SOMETHING_NEW'));
      expect(find.text('원판 미등록 · 확인 필요'), findsNothing);
    });

    test('en 문구도 있다', () {
      expect(AppLocalizationsEn().platesUnknownCheck, isNotEmpty);
      expect(l.platesUnknownCheck, '원판 미등록 · 확인 필요');
    });
  });
}

class _FixedDisplay extends PlateDisplayController {
  _FixedDisplay(this.on);
  final bool on;
  @override
  bool build() => on;
}
