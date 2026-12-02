// 헬스장 보유 기구·중량 단계(contracts/v1.2/gym-equipment.md): DTO, 미리보기, 기구 시트, 장소 시트 주소, 세션 단계 한 줄.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/dto.dart';
import 'package:fitlog/core/api/program_dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/core/weight_steps.dart';
import 'package:fitlog/features/locations/location_detail.dart';
import 'package:fitlog/features/locations/location_sheet.dart';
import 'package:fitlog/features/locations/machine_sheet.dart';
import 'package:fitlog/features/session/step_note.dart';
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

const _legCurl = WeightStepProfile(
  mode: WeightStepMode.SEGMENTS,
  segments: [
    WeightStepSegment(from: 15, to: 50, step: 5),
    WeightStepSegment(from: 60, to: 170, step: 10),
  ],
);

void main() {
  group('DTO', () {
    test('새 필드가 없는 옛 응답: 기구는 빈 목록, 주소 등은 null', () {
      final l = GymLocation.fromJson({'id': 'a', 'name': '집'});
      expect(l.machines, isEmpty);
      expect(l.address, isNull);
      expect(l.lat, isNull);
      expect(l.hasPlace, isFalse);
    });

    test('새 필드가 있는 응답과 모르는 필드·모르는 kind', () {
      final l = GymLocation.fromJson({
        'id': 'a',
        'name': '짐박스',
        'address': '서울 강남구',
        'lat': 37.49,
        'lng': 127,
        'placeProvider': 'KAKAO',
        'placeId': 'p1',
        'future': {'x': 1},
        'machines': [
          {
            'id': 'm1',
            'name': '라잉 레그컬',
            'kind': 'PIN',
            'exerciseIds': ['e1', 'e2'],
            'weightSteps': {
              'unit': 'KG',
              'mode': 'SEGMENTS',
              'segments': [
                {'from': 15, 'to': 50, 'step': 5},
                {'from': 60, 'to': 170, 'step': 10},
              ],
              'extra': 1,
            },
            'note': '3번 줄',
            'newThing': true,
          },
          {'id': 'm2', 'name': '이상한 기구', 'kind': 'HOVERBOARD'},
        ],
      });
      expect(l.address, '서울 강남구');
      expect(l.lat, 37.49);
      expect(l.lng, 127.0);
      expect(l.placeProvider, 'KAKAO');
      expect(l.machines, hasLength(2));
      final m = l.machines.first;
      expect(m.kind, MachineKind.PIN);
      expect(m.exerciseIds, ['e1', 'e2']);
      expect(m.weightSteps, _legCurl);
      expect(m.note, '3번 줄');
      expect(l.machines.last.kind, MachineKind.OTHER);
      expect(l.machines.last.exerciseIds, isEmpty);
      expect(l.machines.last.weightSteps, isNull);
      // 기기 캐시 왕복
      expect(GymLocation.fromJson(l.toJson().cast()).machines, l.machines);
    });

    test('요청 본문: 기구·place는 요청할 때만 싣는다', () {
      const m = GymMachine(id: 'm1', name: '레그컬', kind: MachineKind.PIN, exerciseIds: ['e1'], weightSteps: _legCurl);
      const l = GymLocation(id: 'a', name: '짐박스', address: '서울', machines: [m]);
      final plain = l.toRequestJson();
      expect(plain.containsKey('machines'), isFalse);
      expect(plain.containsKey('place'), isFalse);
      final withMachines = l.toRequestJson(sendMachines: true);
      expect((withMachines['machines']! as List).single, {
        'id': 'm1',
        'name': '레그컬',
        'kind': 'PIN',
        'exerciseIds': ['e1'],
        'weightSteps': {
          'unit': 'KG',
          'mode': 'SEGMENTS',
          'segments': [
            {'from': 15.0, 'to': 50.0, 'step': 5.0},
            {'from': 60.0, 'to': 170.0, 'step': 10.0},
          ],
        },
      });
      expect(l.toRequestJson(place: {}).containsKey('place'), isTrue);
      expect(l.toRequestJson(place: {})['place'], isEmpty);
    });

    test('PlannedSet: stepLabel 등이 없어도 읽고, 있으면 읽는다', () {
      final a = PlannedSet.fromJson({'plannedSetKey': 'A.0.0', 'targetReps': 10});
      expect(a.rawWeightKg, isNull);
      expect(a.stepLabel, isNull);
      final b = PlannedSet.fromJson({
        'plannedSetKey': 'A.0.0',
        'targetReps': 10,
        'targetWeightKg': 50,
        'rawWeightKg': 57,
        'stepSource': 'LOCATION_MACHINE',
        'stepLabel': '짐박스 강남 · 라잉 레그컬',
      });
      expect(b.rawWeightKg, 57);
      expect(b.stepSource, 'LOCATION_MACHINE');
      expect(b.stepLabel, '짐박스 강남 · 라잉 레그컬');
    });

    test('주소 고침: 안 고쳤으면 place 없음, 지우면 다른 위치 정보만, 주소 없던 칸을 비워도 없음', () {
      const withAddr = GymLocation(id: 'a', name: 'x', address: '서울');
      expect(placeForAddressEdit(withAddr, '서울'), isNull);
      expect(placeForAddressEdit(withAddr, ' 서울 '), isNull);
      expect(placeForAddressEdit(withAddr, '부산'), {'address': '부산'});
      expect(placeForAddressEdit(withAddr, ''), <String, Object?>{});
      const none = GymLocation(id: 'a', name: 'x');
      expect(placeForAddressEdit(none, ''), isNull);
      const withCoord = GymLocation(id: 'a', name: 'x', address: '서울', lat: 37.5, lng: 127.0);
      expect(placeForAddressEdit(withCoord, '부산'), {'address': '부산', 'lat': 37.5, 'lng': 127.0});
      expect(placeForAddressEdit(withCoord, ''), {'lat': 37.5, 'lng': 127.0});
    });
  });

  group('단계 미리보기', () {
    test('구간 모드는 구간마다 앞 둘 … 끝, " | "로 잇는다', () {
      expect(weightStepCompactPreview(_legCurl), '15 · 20 … 50 | 60 · 70 … 170');
    });

    test('짧은 구간은 전부, 다른 모드는 기존 미리보기', () {
      const short = WeightStepProfile(
        mode: WeightStepMode.SEGMENTS,
        segments: [WeightStepSegment(from: 10, to: 20, step: 5), WeightStepSegment(from: 30, to: 90, step: 20)],
      );
      expect(weightStepCompactPreview(short), '10 · 15 · 20 | 30 · 50 … 90');
      const list = WeightStepProfile(mode: WeightStepMode.LIST, values: [10, 12, 14]);
      expect(weightStepCompactPreview(list), '10 · 12 · 14');
      expect(machineStepText(const GymMachine(id: 'm', name: 'x', weightSteps: _legCurl)), '15 · 20 … 50 | 60 · 70 … 170 kg');
      expect(machineStepText(const GymMachine(id: 'm', name: 'x')), '');
    });

    test('기구 이름 검증: 빈 값·40자 초과·대소문자 무시 중복', () {
      const others = [GymMachine(id: 'm1', name: 'Leg Curl')];
      expect(machineNameIssue('', others), MachineNameIssue.empty);
      expect(machineNameIssue('a' * 41, others), MachineNameIssue.tooLong);
      expect(machineNameIssue('leg curl', others), MachineNameIssue.duplicate);
      expect(machineNameIssue('leg curl', others, selfId: 'm1'), isNull);
      expect(machineNameIssue('Chest Press', others), isNull);
      expect(machineLinkingExercise('e1', const [GymMachine(id: 'm1', name: 'a', exerciseIds: ['e1'])])?.id, 'm1');
    });
  });

  group('기구 화면', () {
    testWidgets('목록에 주소·기구 수, 상세에 기구 이름·종류·연결 종목·단계 미리보기', (t) async {
      final e = AppEnv();
      e.locations.items.add(
        const GymLocation(
          id: 'g1',
          name: '짐박스',
          isDefault: true,
          address: '서울 강남구',
          machines: [
            GymMachine(
              id: 'm1',
              name: '라잉 레그컬',
              kind: MachineKind.PIN,
              exerciseIds: ['ex-squat'],
              weightSteps: _legCurl,
            ),
          ],
        ),
      );
      await e.pump(t, initial: Routes.locations);
      expect(find.text('서울 강남구'), findsOneWidget);
      expect(find.textContaining('기구 1개'), findsOneWidget);
      await _tap(t, 'location-row-g1');
      expect(find.text('라잉 레그컬'), findsOneWidget);
      expect(find.text('핀 머신'), findsOneWidget);
      expect(find.text('스쿼트'), findsOneWidget);
      expect(find.text('15 · 20 … 50 | 60 · 70 … 170 kg'), findsOneWidget);
    });

    testWidgets('넓은 화면은 두 단: 오른쪽에 기구', (t) async {
      final e = AppEnv();
      e.locations.items.add(
        const GymLocation(id: 'g1', name: '짐박스', machines: [GymMachine(id: 'm1', name: '체스트 프레스')]),
      );
      await e.pump(t, initial: Routes.locations, size: const Size(1200, 900));
      expect(find.byKey(const Key('locations-two-pane')), findsOneWidget);
      expect(find.text('체스트 프레스'), findsOneWidget);
    });

    testWidgets('기구 추가: 이름·종류·단계 → 장소에 machines 전체가 저장된다', (t) async {
      final e = AppEnv();
      e.locations.items.add(
        const GymLocation(
          id: 'g1',
          name: '짐박스',
          address: '서울',
          machines: [GymMachine(id: 'm0', name: '체스트 프레스')],
        ),
      );
      await e.pump(t, initial: Routes.locations);
      await _tap(t, 'location-row-g1');
      await _tap(t, 'machine-add');
      await _tap(t, 'machine-save');
      expect(find.text('이름을 1~40자로 입력하세요.'), findsOneWidget);
      await _enter(t, 'machine-name', '체스트 프레스');
      await _tap(t, 'machine-save');
      expect(find.text('같은 이름의 기구가 이미 있어요.'), findsOneWidget);
      await _enter(t, 'machine-name', '라잉 레그컬');
      await _tap(t, 'machine-kind-PIN');
      await _tap(t, 'machine-steps-use');
      await _tap(t, 'ws-mode-list');
      await _enter(t, 'ws-values', '10, 20, 30');
      await _enter(t, 'machine-note', '3번 줄');
      await _tap(t, 'machine-save');
      final saved = e.locations.items.single;
      expect(saved.address, '서울', reason: '기구만 고쳐도 주소는 그대로');
      expect(saved.machines.map((m) => m.name), ['체스트 프레스', '라잉 레그컬']);
      final m = saved.machines.last;
      expect(m.kind, MachineKind.PIN);
      expect(m.note, '3번 줄');
      expect(m.id, isNotEmpty);
      expect(m.toJson(), {
        'id': m.id,
        'name': '라잉 레그컬',
        'kind': 'PIN',
        'exerciseIds': <String>[],
        'weightSteps': {
          'unit': 'KG',
          'mode': 'LIST',
          'values': [10.0, 20.0, 30.0],
        },
        'note': '3번 줄',
      });
      expect(find.text('10 · 20 · 30 kg'), findsOneWidget);
    });

    testWidgets('기구 삭제는 되돌릴 수 있다', (t) async {
      final e = AppEnv();
      e.locations.items.add(
        const GymLocation(id: 'g1', name: '짐박스', machines: [GymMachine(id: 'm0', name: '체스트 프레스')]),
      );
      await e.pump(t, initial: Routes.locations);
      await _tap(t, 'location-row-g1');
      await t.tap(find.byKey(const Key('machine-menu-m0')));
      await settle(t);
      await t.tap(find.byKey(const Key('machine-delete-m0')));
      await settle(t);
      expect(e.locations.items.single.machines, isEmpty);
      await t.tap(find.text('되돌리기'));
      await settle(t);
      expect(e.locations.items.single.machines.single.name, '체스트 프레스');
    });

    testWidgets('장소 시트: 주소를 안 고치면 기구·주소가 그대로, 지우면 주소만 사라진다', (t) async {
      final e = AppEnv();
      e.locations.items.add(
        const GymLocation(
          id: 'g1',
          name: '짐박스',
          address: '서울',
          lat: 37.5,
          lng: 127.0,
          machines: [GymMachine(id: 'm0', name: '체스트 프레스')],
        ),
      );
      await e.pump(t, initial: Routes.locations);
      await t.tap(find.byKey(const Key('location-menu-g1')));
      await settle(t);
      await t.tap(find.byKey(const Key('location-edit-g1')));
      await settle(t);
      await _enter(t, 'location-name', '짐박스 강남');
      await _tap(t, 'location-save');
      var l = e.locations.items.single;
      expect(l.name, '짐박스 강남');
      expect(l.address, '서울');
      expect(l.lat, 37.5);
      expect(l.machines.single.name, '체스트 프레스');

      await t.tap(find.byKey(const Key('location-menu-g1')));
      await settle(t);
      await t.tap(find.byKey(const Key('location-edit-g1')));
      await settle(t);
      await _enter(t, 'location-address', '');
      await _tap(t, 'location-save');
      l = e.locations.items.single;
      expect(l.address, isNull);
      expect(l.lat, 37.5, reason: '좌표는 시트가 건드리지 않는다');
      expect(l.machines, hasLength(1));
    });
  });

  group('세션 단계 한 줄', () {
    test('stepNotesOf·stepNoteFor·문구', () {
      const plan = PlannedWorkout(
        instanceId: 'i',
        planSeq: 1,
        dayIndex: 0,
        dayKey: 'A',
        dayName: 'A',
        week: 1,
        cycle: 1,
        exercises: [
          PlannedExercise(
            key: 'k',
            exerciseId: 'ex-squat',
            accessory: false,
            sets: [
              PlannedSet(
                plannedSetKey: 'A.0.0',
                targetReps: 10,
                targetWeightKg: 50,
                isAmrap: false,
                isWarmup: false,
                rawWeightKg: 57,
                stepLabel: '짐박스 강남 · 라잉 레그컬',
              ),
              PlannedSet(plannedSetKey: 'A.0.1', targetReps: 10, targetWeightKg: 50, isAmrap: false, isWarmup: false),
            ],
          ),
        ],
      );
      final notes = stepNotesOf(plan);
      expect(notes.keys, ['A.0.0']);
      expect(notes['A.0.0']!.label, '짐박스 강남 · 라잉 레그컬');
    });

    testWidgets('단계가 적용된 세트가 있으면 운동 카드에 한 줄', (t) async {
      final e = AppEnv();
      final s = await e.sessions.startSession(tz: 'Asia/Seoul');
      final se = await e.sessions.addExercise(s.id, squat.id);
      await e.sessions.addSet(se.id, WorkoutSet(id: 'w0', position: 0, plannedSetKey: 'A.0.0', weightKg: 50, reps: 10));
      await e.pump(
        t,
        initial: Routes.session,
        extraOverrides: [
          planStepNotesProvider.overrideWithValue({
            s.id: {'A.0.0': const PlanStepNote(rawKg: 57, targetKg: 50, label: '짐박스 강남 · 라잉 레그컬')},
          }),
        ],
      );
      expect(find.text('계산 57 kg → 50 kg · 짐박스 강남 · 라잉 레그컬'), findsOneWidget);
    });

    testWidgets('단계 기록이 없으면 한 줄이 없다', (t) async {
      final e = AppEnv();
      final s = await e.sessions.startSession(tz: 'Asia/Seoul');
      final se = await e.sessions.addExercise(s.id, squat.id);
      await e.sessions.addSet(se.id, WorkoutSet(id: 'w0', position: 0, plannedSetKey: 'A.0.0', weightKg: 50, reps: 10));
      await e.pump(t, initial: Routes.session);
      expect(find.byKey(Key('step-note-${se.id}')), findsNothing);
    });
  });
}
