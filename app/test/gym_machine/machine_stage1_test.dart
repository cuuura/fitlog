// 종목–기구 연동 1단계 앱(contracts/v1.2/gym-machine-stage1.md 6절): DTO 새 필드, PATCH 차이만, 같은 종목 여러 기구, 삭제·되돌리기, 새 줄 표시.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/api_client.dart';
import 'package:fitlog/core/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../b1/helpers.dart';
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

Future<void> _openEdit(WidgetTester t, String id) async {
  await t.tap(find.byKey(Key('machine-menu-$id')));
  await settle(t);
  await t.tap(find.byKey(Key('machine-edit-$id')));
  await settle(t);
}

void main() {
  group('DTO', () {
    test('새 필드를 읽는다: 숫자 문자열·모르는 loadBasis·빠진 값에 관대', () {
      final m = GymMachine.fromJson({
        'id': 'm1',
        'locationId': 'g1',
        'name': '레그프레스',
        'kind': 'PLATE_LOADED',
        'exerciseIds': ['e1'],
        'emptyWeightKg': 45,
        'loadBasis': 'PER_SIDE',
        'position': 2,
        'updatedAt': '2026-12-02T01:00:00Z',
      });
      expect(m.emptyWeightKg, 45.0);
      expect(m.loadBasis, LoadBasis.PER_SIDE);
      expect(m.position, 2);
      expect(m.locationId, 'g1');
      expect(m.updatedAt, '2026-12-02T01:00:00Z');
      final odd = GymMachine.fromJson({'id': 'm2', 'name': 'x', 'emptyWeightKg': '12.5', 'loadBasis': 'WHATEVER'});
      expect(odd.emptyWeightKg, 12.5);
      expect(odd.loadBasis, isNull);
      final old = GymMachine.fromJson({'id': 'm3', 'name': 'x'});
      expect(old.emptyWeightKg, isNull);
      expect(old.loadBasis, isNull);
      expect(old.position, isNull);
      expect(GymLocation.fromJson({'id': 'g', 'name': 'n', 'machines': [m.toJson()]}).machines.single, m);
      expect(m.toJson()['emptyWeightKg'], 45.0);
      expect(m.toJson()['loadBasis'], 'PER_SIDE');
      expect(m.toJson().containsKey('position'), isFalse);
    });

    test('장소 PUT 본문은 기구를 싣지 않는다', () {
      const l = GymLocation(id: 'a', name: 'x', machines: [GymMachine(id: 'm', name: 'y')]);
      expect(l.toRequestJson(place: {}).containsKey('machines'), isFalse);
    });

    test('patchBody: 바뀐 필드만, 종목은 추가·제거 차이만, 지움은 명시적 null', () {
      const before = GymMachine(
        id: 'm',
        name: '레그프레스',
        kind: MachineKind.PLATE_LOADED,
        exerciseIds: ['a', 'b'],
        emptyWeightKg: 45,
        loadBasis: LoadBasis.PER_SIDE,
        note: '메모',
      );
      expect(GymMachine.patchBody(before, before), isEmpty);
      expect(GymMachine.patchBody(before, before.copyWith(name: '핵스쿼트')), {'name': '핵스쿼트'});
      const changed = GymMachine(
        id: 'm',
        name: '레그프레스',
        kind: MachineKind.PLATE_LOADED,
        exerciseIds: ['b', 'c'],
        loadBasis: LoadBasis.TOTAL,
      );
      expect(GymMachine.patchBody(before, changed), {
        'emptyWeightKg': null,
        'loadBasis': 'TOTAL',
        'note': null,
        'addExerciseIds': ['c'],
        'removeExerciseIds': ['a'],
      });
    });
  });

  group('API 호출', () {
    test('POST·PATCH·DELETE 경로와 본문', () async {
      final a = FakeAdapter((o) {
        if (o.method == 'DELETE') return noContent();
        return json({
          'id': 'm1',
          'locationId': 'g1',
          'name': '레그프레스',
          'kind': 'OTHER',
          'exerciseIds': <String>[],
          'position': 0,
          'updatedAt': 'x',
        }, o.method == 'POST' ? 201 : 200);
      });
      final api = ApiClient(fakeDio(a));
      const m = GymMachine(id: 'm1', name: '레그프레스', emptyWeightKg: 45, loadBasis: LoadBasis.PER_SIDE);
      final created = await api.postMachine('g1', m);
      expect(created.position, 0);
      await api.patchMachine('g1', 'm1', GymMachine.patchBody(m, m.copyWith(name: '핵')));
      await api.deleteMachine('g1', 'm1');
      expect(a.log.map((o) => '${o.method} ${o.path}'), [
        'POST /v1/locations/g1/machines',
        'PATCH /v1/locations/g1/machines/m1',
        'DELETE /v1/locations/g1/machines/m1',
      ]);
      expect(a.log[0].data, containsPair('emptyWeightKg', 45.0));
      expect(a.log[0].data, containsPair('loadBasis', 'PER_SIDE'));
      expect(a.log[1].data, {'name': '핵'});
    });

    test('장소 PUT은 machines 키 없이 나간다', () async {
      final a = FakeAdapter((o) => json({'id': 'g1', 'name': '짐'}));
      await ApiClient(fakeDio(a)).putLocation(const GymLocation(id: 'g1', name: '짐', machines: [GymMachine(id: 'm', name: 'y')]));
      expect((a.log.single.data as Map).containsKey('machines'), isFalse);
    });
  });

  group('화면', () {
    testWidgets('같은 종목을 두 기구에 연결할 수 있다(막는 스낵바 없음)', (t) async {
      final e = AppEnv();
      e.locations.items.add(
        const GymLocation(
          id: 'g1',
          name: '짐박스',
          machines: [
            GymMachine(id: 'm1', name: '핵스쿼트', exerciseIds: ['ex-squat']),
            GymMachine(id: 'm2', name: '스미스'),
          ],
        ),
      );
      await e.pump(t, initial: Routes.locations);
      await _tap(t, 'location-row-g1');
      await _openEdit(t, 'm2');
      await _tap(t, 'machine-ex-add');
      await t.tap(find.text('스쿼트').last);
      await settle(t);
      expect(find.byKey(const Key('machine-ex-ex-squat')), findsOneWidget);
      expect(find.textContaining('이미'), findsNothing);
      await _tap(t, 'machine-save');
      final ms = e.locations.items.single.machines;
      expect(ms[0].exerciseIds, ['ex-squat']);
      expect(ms[1].exerciseIds, ['ex-squat']);
      expect(e.locations.machineCalls, ['PATCH g1/m2']);
      expect(e.locations.patchBodies.single, {
        'addExerciseIds': ['ex-squat'],
      });
    });

    testWidgets('빈 무게·표기 입력은 저장되고 PATCH 에는 그것만 실린다', (t) async {
      final e = AppEnv();
      e.locations.items.add(
        const GymLocation(id: 'g1', name: '짐박스', machines: [GymMachine(id: 'm1', name: '레그프레스', exerciseIds: ['ex-squat'])]),
      );
      await e.pump(t, initial: Routes.locations);
      await _tap(t, 'location-row-g1');
      expect(find.byKey(const Key('machine-basis-m1')), findsNothing);
      await _openEdit(t, 'm1');
      expect(find.text('레그프레스 썰매·스미스 바처럼 원판 없이도 있는 무게'), findsOneWidget);
      await _enter(t, 'machine-empty-weight', '600');
      await _tap(t, 'machine-save');
      expect(find.text('0~500 사이 숫자를 입력하세요.'), findsOneWidget);
      await _enter(t, 'machine-empty-weight', '45');
      await _tap(t, 'machine-basis-PER_SIDE');
      await _tap(t, 'machine-save');
      expect(e.locations.patchBodies.single, {'emptyWeightKg': 45.0, 'loadBasis': 'PER_SIDE'});
      expect(find.text('빈 무게 45 kg · 한쪽 원판만'), findsOneWidget);
    });

    testWidgets('카드 줄: 값이 있을 때만, 한쪽만 있어도', (t) async {
      final e = AppEnv();
      e.locations.items.add(
        const GymLocation(
          id: 'g1',
          name: '짐박스',
          machines: [
            GymMachine(id: 'm1', name: 'a', emptyWeightKg: 20.5),
            GymMachine(id: 'm2', name: 'b', loadBasis: LoadBasis.STACK),
            GymMachine(id: 'm3', name: 'c'),
          ],
        ),
      );
      await e.pump(t, initial: Routes.locations);
      await _tap(t, 'location-row-g1');
      expect(find.text('빈 무게 20.5 kg'), findsOneWidget);
      expect(find.text('스택 숫자 그대로'), findsOneWidget);
      expect(find.byKey(const Key('machine-basis-m3')), findsNothing);
    });

    testWidgets('삭제는 DELETE, 되돌리기는 같은 id·필드로 POST', (t) async {
      final e = AppEnv();
      e.locations.items.add(
        const GymLocation(
          id: 'g1',
          name: '짐박스',
          machines: [
            GymMachine(id: 'm0', name: '체스트 프레스', emptyWeightKg: 10, loadBasis: LoadBasis.TOTAL),
            GymMachine(id: 'm1', name: '다른 기구'),
          ],
        ),
      );
      await e.pump(t, initial: Routes.locations);
      await _tap(t, 'location-row-g1');
      await t.tap(find.byKey(const Key('machine-menu-m0')));
      await settle(t);
      await t.tap(find.byKey(const Key('machine-delete-m0')));
      await settle(t);
      expect(e.locations.items.single.machines.map((m) => m.id), ['m1']);
      await t.tap(find.text('되돌리기'));
      await settle(t);
      expect(e.locations.machineCalls, ['DELETE g1/m0', 'POST g1/m0']);
      final back = e.locations.items.single.machines.firstWhere((m) => m.id == 'm0');
      expect(back.emptyWeightKg, 10);
      expect(back.loadBasis, LoadBasis.TOTAL);
      expect(e.locations.items.single.machines.any((m) => m.id == 'm1'), isTrue);
    });
  });
}
