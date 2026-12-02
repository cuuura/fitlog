// 지도 장소 검색(contracts/v1.2/gym-map.md §1). 모르는 필드는 무시한다.
import 'dart:convert';

/// `GET /v1/places/config`: 서버에 카카오 키가 있는지.
class PlacesConfig {
  /// REST 키 있음(장소 검색 프록시).
  final bool search;

  /// JS 키 있음(/map-picker 화면).
  final bool map;
  const PlacesConfig({this.search = false, this.map = false});

  /// 설정을 못 읽었을 때: 지도 기능 전부 끈다.
  static const off = PlacesConfig();

  factory PlacesConfig.fromJson(Map<String, Object?> j) =>
      PlacesConfig(search: j['search'] == true, map: j['map'] == true);

  @override
  bool operator ==(Object other) => other is PlacesConfig && other.search == search && other.map == map;

  @override
  int get hashCode => Object.hash(search, map);
}

/// 장소 검색 결과 한 건(= 지도 화면이 돌려주는 선택 결과). 직접 지정한 곳은 name이 빈 문자열, placeId 없음.
class PlaceResult {
  final String? provider;
  final String? placeId;
  final String name;
  final String? address;
  final String? phone;
  final double lat;
  final double lng;
  final int? distanceM;
  final String? category;
  final String? placeUrl;
  const PlaceResult({
    this.provider,
    this.placeId,
    required this.name,
    this.address,
    this.phone,
    required this.lat,
    required this.lng,
    this.distanceM,
    this.category,
    this.placeUrl,
  });

  /// lat·lng를 읽을 수 없거나 name이 문자열이 아니면 null(좌표 없는 결과는 쓸 수 없다).
  static PlaceResult? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<Object?, Object?>();
    final lat = j['lat'];
    final lng = j['lng'];
    if (lat is! num || lng is! num || !lat.isFinite || !lng.isFinite) return null;
    final name = j['name'];
    if (name != null && name is! String) return null;
    String? str(String k) => j[k] is String ? j[k] as String : null;
    final dist = j['distanceM'];
    return PlaceResult(
      provider: str('provider'),
      placeId: str('placeId'),
      name: (name as String?) ?? '',
      address: str('address'),
      phone: str('phone'),
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      distanceM: dist is num ? dist.toInt() : null,
      category: str('category'),
      placeUrl: str('placeUrl'),
    );
  }

  /// 장소(place) 본문: `{address, lat, lng, provider, placeId}`. 주소·placeId가 비면 뺀다.
  Map<String, Object?> toPlaceJson() {
    final a = address?.trim() ?? '';
    final id = placeId?.trim() ?? '';
    return {
      if (a.isNotEmpty) 'address': a,
      'lat': lat,
      'lng': lng,
      'provider': provider ?? 'KAKAO',
      if (id.isNotEmpty) 'placeId': id,
    };
  }
}

/// `GET /v1/places/search` 응답.
class PlaceSearchPage {
  final List<PlaceResult> items;
  final bool isEnd;
  const PlaceSearchPage({this.items = const [], this.isEnd = true});

  factory PlaceSearchPage.fromJson(Map<String, Object?> j) => PlaceSearchPage(
    items: [
      for (final e in (j['items'] as List? ?? const [])) ?PlaceResult.tryParse(e),
    ],
    isEnd: j['isEnd'] as bool? ?? true,
  );
}

/// 지도 화면이 보낸 문자열 메시지(JavaScriptChannel `FitlogBridge`)를 읽는다. JSON이 아니거나 장소가 아니면 null.
PlaceResult? parsePlaceBridgeMessage(String raw) {
  try {
    final decoded = jsonDecode(raw);
    // 웹앱 iframe 모양({type:"fitlog.place", place})도 받는다.
    if (decoded is Map && decoded['type'] == 'fitlog.place') return PlaceResult.tryParse(decoded['place']);
    return PlaceResult.tryParse(decoded);
  } catch (_) {
    return null;
  }
}

/// 웹앱 iframe의 `window.postMessage` 데이터(`{type:"fitlog.place", place}`)를 읽는다. 다른 type·모양이면 null.
PlaceResult? parsePlaceWebMessage(Object? data) {
  if (data is! Map || data['type'] != 'fitlog.place') return null;
  return PlaceResult.tryParse(data['place']);
}
