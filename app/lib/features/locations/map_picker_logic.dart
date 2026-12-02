// 지도 선택 화면(/map-picker) 주소 계산과 카카오맵 링크. 플랫폼 코드 없음(VM 테스트 가능).

/// `${base}/map-picker?lat=..&lng=..`. 좌표는 둘 다 있을 때만 싣는다. [base]가 비면 같은 출처 상대 경로.
Uri mapPickerUri(String base, {double? lat, double? lng}) {
  final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  final uri = Uri.parse('$b/map-picker');
  if (lat == null || lng == null) return uri;
  return uri.replace(queryParameters: {'lat': lat.toString(), 'lng': lng.toString()});
}

/// 웹: iframe이 보내는 메시지의 출처. [url]이 절대 주소면 그 출처, 상대 경로면 웹앱 자신의 출처([windowOrigin]).
String mapPickerExpectedOrigin(Uri url, String windowOrigin) {
  if (url.hasScheme && url.host.isNotEmpty && (url.scheme == 'http' || url.scheme == 'https')) return url.origin;
  return windowOrigin;
}

/// 카카오맵 링크: `https://map.kakao.com/link/map/<이름>,<lat>,<lng>`. 이름은 퍼센트 인코딩(쉼표 포함).
Uri kakaoMapLink(String name, double lat, double lng) {
  final n = name.trim().isEmpty ? ' ' : name.trim();
  return Uri.parse('https://map.kakao.com/link/map/${Uri.encodeComponent(n)},$lat,$lng');
}
