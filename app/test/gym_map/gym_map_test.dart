// 카카오 지도로 헬스장 찾기(contracts/v1.2/gym-map.md §4): DTO, 브리지 메시지, 설정, 새 장소 시트 채우기, 위치 다시 지정.
import 'package:fitlog/core/api/analysis_dto.dart';
import 'package:fitlog/core/api/place_dto.dart';
import 'package:fitlog/core/routes.dart';
import 'package:fitlog/features/locations/map_picker.dart';
import 'package:fitlog/features/locations/map_picker_logic.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_env.dart';

const _gym = PlaceResult(
  provider: 'KAKAO',
  placeId: '12345',
  name: '짐박스 강남점',
  address: '서울 강남구 테헤란로 1',
  lat: 37.5,
  lng: 127.03,
);

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await settle(t);
}

/// 지도 화면 대신 [result]를 돌려주는 가짜. 열린 횟수와 넘긴 좌표를 [calls]에 쌓는다.
Override _fakePicker(PlaceResult? result, List<({double? lat, double? lng})> calls) =>
    mapPickerLauncherProvider.overrideWithValue((context, {double? lat, double? lng}) async {
      calls.add((lat: lat, lng: lng));
      return result;
    });

void main() {
  group('DTO', () {
    test('PlacesConfig: 값이 없거나 이상하면 false, 모르는 필드는 무시', () {
      expect(PlacesConfig.fromJson({'search': true, 'map': false, 'x': 1}), const PlacesConfig(search: true));
      expect(PlacesConfig.fromJson({}), PlacesConfig.off);
      expect(PlacesConfig.fromJson({'search': 'yes', 'map': 1}), PlacesConfig.off);
    });

    test('PlaceResult: 필수 외에는 모두 선택, 모르는 필드 무시, 정수 좌표', () {
      final p = PlaceResult.tryParse({'name': '짐', 'lat': 37, 'lng': 127.5, 'future': {'a': 1}})!;
      expect(p.name, '짐');
      expect(p.lat, 37.0);
      expect(p.lng, 127.5);
      expect(p.address, isNull);
      expect(p.placeId, isNull);
      expect(p.distanceM, isNull);

      final full = PlaceResult.tryParse({
        'provider': 'KAKAO',
        'placeId': '1',
        'name': '짐박스',
        'address': '서울',
        'phone': '02-1',
        'lat': 37.1,
        'lng': 127.1,
        'distanceM': 280,
        'category': '스포츠,레저 > 피트니스',
        'placeUrl': 'http://place.map.kakao.com/1',
      })!;
      expect(full.distanceM, 280);
      expect(full.category, '스포츠,레저 > 피트니스');
      expect(full.placeUrl, 'http://place.map.kakao.com/1');
    });

    test('PlaceResult: 직접 지정(이름 빈 값)은 읽고, 좌표가 없거나 이상하면 null', () {
      expect(PlaceResult.tryParse({'name': '', 'lat': 1, 'lng': 2, 'address': '서울'})!.name, '');
      expect(PlaceResult.tryParse({'lat': 1, 'lng': 2})!.name, '');
      expect(PlaceResult.tryParse({'name': 'x', 'lat': 1}), isNull);
      expect(PlaceResult.tryParse({'name': 'x', 'lat': 'a', 'lng': 2}), isNull);
      expect(PlaceResult.tryParse({'name': 3, 'lat': 1, 'lng': 2}), isNull);
      expect(PlaceResult.tryParse('x'), isNull);
      expect(PlaceResult.tryParse(null), isNull);
    });

    test('검색 응답: 좌표 없는 항목은 건너뛴다', () {
      final page = PlaceSearchPage.fromJson({
        'items': [
          {'name': 'a', 'lat': 1, 'lng': 2},
          {'name': 'b'},
        ],
        'isEnd': false,
      });
      expect(page.items.map((e) => e.name), ['a']);
      expect(page.isEnd, isFalse);
    });

    test('place 본문: address·lat·lng·provider·placeId, 빈 값은 뺀다', () {
      expect(_gym.toPlaceJson(), {
        'address': '서울 강남구 테헤란로 1',
        'lat': 37.5,
        'lng': 127.03,
        'provider': 'KAKAO',
        'placeId': '12345',
      });
      expect(const PlaceResult(name: '', address: ' ', lat: 1, lng: 2).toPlaceJson(), {
        'lat': 1.0,
        'lng': 2.0,
        'provider': 'KAKAO',
      });
    });
  });

  group('브리지 메시지', () {
    test('장소 JSON 문자열을 읽는다', () {
      final p = parsePlaceBridgeMessage('{"provider":"KAKAO","placeId":"9","name":"짐","lat":37.1,"lng":127.2}');
      expect(p?.name, '짐');
      expect(p?.placeId, '9');
    });

    test('{type, place} 모양도 읽는다', () {
      final p = parsePlaceBridgeMessage('{"type":"fitlog.place","place":{"name":"짐","lat":1,"lng":2}}');
      expect(p?.lat, 1.0);
      expect(parsePlaceBridgeMessage('{"type":"fitlog.place","place":"x"}'), isNull);
    });

    test('JSON이 아니거나 장소가 아니면 무시', () {
      expect(parsePlaceBridgeMessage('not json'), isNull);
      expect(parsePlaceBridgeMessage(''), isNull);
      expect(parsePlaceBridgeMessage('[1,2]'), isNull);
      expect(parsePlaceBridgeMessage('{"name":"x"}'), isNull);
      expect(parsePlaceBridgeMessage('null'), isNull);
    });

    test('웹 메시지: type이 fitlog.place인 것만', () {
      expect(parsePlaceWebMessage({'type': 'fitlog.place', 'place': {'name': 'a', 'lat': 1, 'lng': 2}})?.name, 'a');
      expect(parsePlaceWebMessage({'type': 'other', 'place': {'name': 'a', 'lat': 1, 'lng': 2}}), isNull);
      expect(parsePlaceWebMessage({'name': 'a', 'lat': 1, 'lng': 2}), isNull);
      expect(parsePlaceWebMessage('fitlog.place'), isNull);
      expect(parsePlaceWebMessage(null), isNull);
    });
  });

  group('주소 계산', () {
    test('mapPickerUri: 좌표는 둘 다 있을 때만, 끝의 /는 제거', () {
      expect(mapPickerUri('https://s.example').toString(), 'https://s.example/map-picker');
      expect(mapPickerUri('https://s.example/', lat: 37.5, lng: 127.0).toString(), 'https://s.example/map-picker?lat=37.5&lng=127.0');
      expect(mapPickerUri('https://s.example', lat: 37.5).toString(), 'https://s.example/map-picker');
      expect(mapPickerUri('').toString(), '/map-picker');
    });

    test('웹 메시지 출처: 절대 주소면 그 출처, 상대 경로면 웹앱 출처', () {
      expect(mapPickerExpectedOrigin(Uri.parse('https://s.example/map-picker?lat=1'), 'https://app'), 'https://s.example');
      expect(mapPickerExpectedOrigin(Uri.parse('http://localhost:8080/map-picker'), 'https://app'), 'http://localhost:8080');
      expect(mapPickerExpectedOrigin(Uri.parse('/map-picker'), 'https://app'), 'https://app');
    });

    test('카카오맵 링크: 이름은 인코딩', () {
      expect(
        kakaoMapLink('짐박스 강남', 37.5, 127.03).toString(),
        'https://map.kakao.com/link/map/${Uri.encodeComponent('짐박스 강남')},37.5,127.03',
      );
      expect(kakaoMapLink('a,b', 1, 2).toString(), 'https://map.kakao.com/link/map/a%2Cb,1.0,2.0');
    });
  });

  group('지도 설정 저장소', () {
    testWidgets('설정을 읽어 map이 켜진다', (t) async {
      final e = AppEnv();
      e.locations.placesConfig = const PlacesConfig(search: true, map: true);
      await e.pump(t, initial: Routes.locations);
      expect(e.container.read(placesConfigProvider).value, const PlacesConfig(search: true, map: true));
    });

    testWidgets('읽기에 실패해도 둘 다 false', (t) async {
      final e = AppEnv();
      e.locations.placesConfig = const PlacesConfig(search: true, map: true);
      e.locations.placesConfigFailure = Exception('offline');
      await e.pump(t, initial: Routes.locations);
      expect(e.container.read(placesConfigProvider).value, PlacesConfig.off);
    });
  });

  group('운동 장소 목록', () {
    testWidgets('map=false면 지도 버튼이 없다(목록·빈 화면 모두)', (t) async {
      final e = AppEnv();
      await e.pump(t, initial: Routes.locations);
      expect(find.byKey(const Key('locations-map-find')), findsNothing);
      e.locations.items.add(const GymLocation(id: 'g1', name: '집'));
      e.container.invalidate(placesConfigProvider);
      await e.pump(t, initial: Routes.locations);
      expect(find.byKey(const Key('locations-map-find')), findsNothing);
    });

    testWidgets('빈 화면에서도 map=true면 버튼이 보인다', (t) async {
      final e = AppEnv();
      e.locations.placesConfig = const PlacesConfig(map: true);
      await e.pump(t, initial: Routes.locations);
      expect(find.byKey(const Key('locations-map-find')), findsOneWidget);
      expect(find.text('지도에서 헬스장 찾기'), findsOneWidget);
    });

    testWidgets('지도에서 고르면 이름·주소가 채워진 시트, 저장하면 place가 저장된다', (t) async {
      final e = AppEnv();
      e.locations.placesConfig = const PlacesConfig(search: true, map: true);
      e.locations.items.add(const GymLocation(id: 'g0', name: '집'));
      final calls = <({double? lat, double? lng})>[];
      await e.pump(t, initial: Routes.locations, extraOverrides: [_fakePicker(_gym, calls)]);
      await _tap(t, 'locations-map-find');
      expect(calls, hasLength(1));
      expect(find.byKey(const Key('location-save')), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('location-name'))).controller!.text, '짐박스 강남점');
      expect(t.widget<TextField>(find.byKey(const Key('location-address'))).controller!.text, '서울 강남구 테헤란로 1');
      await _tap(t, 'location-save');
      expect(e.locations.items, hasLength(2));
      final saved = e.locations.items.last;
      expect(saved.name, '짐박스 강남점');
      expect(saved.address, '서울 강남구 테헤란로 1');
      expect(saved.lat, 37.5);
      expect(saved.lng, 127.03);
      expect(saved.placeProvider, 'KAKAO');
      expect(saved.placeId, '12345');
      expect(saved.toRequestJson(sendPlace: true)['place'], _gym.toPlaceJson());
    });

    testWidgets('이름이 빈 직접 지정: 이름은 비어 있고(입력 필요), 좌표·주소는 채워진다', (t) async {
      final e = AppEnv();
      e.locations.placesConfig = const PlacesConfig(map: true);
      const picked = PlaceResult(name: '', address: '서울 어딘가', lat: 37.1, lng: 127.1);
      await e.pump(t, initial: Routes.locations, extraOverrides: [_fakePicker(picked, [])]);
      await _tap(t, 'locations-map-find');
      expect(t.widget<TextField>(find.byKey(const Key('location-name'))).controller!.text, isEmpty);
      await _tap(t, 'location-save');
      expect(e.locations.items, isEmpty, reason: '이름이 없으면 저장되지 않는다');
      await t.enterText(find.byKey(const Key('location-name')), '우리 동네 짐');
      await t.pump();
      await _tap(t, 'location-save');
      final saved = e.locations.items.single;
      expect(saved.name, '우리 동네 짐');
      expect(saved.lat, 37.1);
      expect(saved.placeId, isNull);
      expect(saved.placeProvider, 'KAKAO');
    });

    testWidgets('지도에서 뒤로 가면(null) 시트가 열리지 않는다', (t) async {
      final e = AppEnv();
      e.locations.placesConfig = const PlacesConfig(map: true);
      await e.pump(t, initial: Routes.locations, extraOverrides: [_fakePicker(null, [])]);
      await _tap(t, 'locations-map-find');
      expect(find.byKey(const Key('location-save')), findsNothing);
      expect(e.locations.items, isEmpty);
    });
  });

  group('운동 장소 상세', () {
    const base = GymLocation(
      id: 'g1',
      name: '짐박스',
      address: '옛 주소',
      lat: 37.0,
      lng: 127.0,
      placeProvider: 'KAKAO',
      placeId: 'old',
      equipment: ['BARBELL'],
      machines: [GymMachine(id: 'm0', name: '체스트 프레스')],
    );

    testWidgets('map=false면 위치 지정 버튼이 없다', (t) async {
      final e = AppEnv();
      e.locations.items.add(base);
      await e.pump(t, initial: Routes.locations);
      await _tap(t, 'location-row-g1');
      expect(find.byKey(const Key('location-detail-relocate')), findsNothing);
    });

    testWidgets('위치 지정: place만 바뀌고 이름·기구·장비는 그대로', (t) async {
      final e = AppEnv();
      e.locations.placesConfig = const PlacesConfig(map: true);
      e.locations.items.add(base);
      final calls = <({double? lat, double? lng})>[];
      await e.pump(t, initial: Routes.locations, extraOverrides: [_fakePicker(_gym, calls)]);
      await _tap(t, 'location-row-g1');
      await _tap(t, 'location-detail-relocate');
      expect(calls.single, (lat: 37.0, lng: 127.0), reason: '지금 좌표를 처음 중심으로 넘긴다');
      final l = e.locations.items.single;
      expect(l.name, '짐박스', reason: '이름은 바꾸지 않는다');
      expect(l.address, '서울 강남구 테헤란로 1');
      expect(l.lat, 37.5);
      expect(l.lng, 127.03);
      expect(l.placeId, '12345');
      expect(l.machines.single.name, '체스트 프레스');
      expect(l.equipment, ['BARBELL']);
    });

    testWidgets('지도에서 뒤로 가면 아무것도 바뀌지 않는다', (t) async {
      final e = AppEnv();
      e.locations.placesConfig = const PlacesConfig(map: true);
      e.locations.items.add(base);
      await e.pump(t, initial: Routes.locations, extraOverrides: [_fakePicker(null, [])]);
      await _tap(t, 'location-row-g1');
      await _tap(t, 'location-detail-relocate');
      expect(e.locations.items.single.address, '옛 주소');
      expect(e.locations.items.single.placeId, 'old');
    });

    testWidgets('주소 줄: 좌표가 있으면 "지도에서 보기", 없으면 숨김', (t) async {
      final e = AppEnv();
      e.locations.items.add(base);
      e.locations.items.add(const GymLocation(id: 'g2', name: '집', address: '서울'));
      await e.pump(t, initial: Routes.locations);
      await _tap(t, 'location-row-g1');
      expect(find.text('옛 주소'), findsWidgets);
      expect(find.byKey(const Key('location-detail-view-map')), findsOneWidget);
      expect(find.text('지도에서 보기'), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await settle(t);
      await _tap(t, 'location-row-g2');
      expect(find.byKey(const Key('location-detail-address')), findsOneWidget);
      expect(find.byKey(const Key('location-detail-view-map')), findsNothing);
    });
  });
}
