import 'package:fitlog/core/config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const defined = 'https://build.example';

  test('런타임 값이 없거나 비어 있으면 dart-define 값', () {
    expect(AppConfig.resolveApiBaseUrl(null, defined), defined);
    expect(AppConfig.resolveApiBaseUrl('', defined), defined);
    expect(AppConfig.resolveApiBaseUrl('   ', defined), defined);
  });

  test('런타임 값이 있으면 그 값을 쓰고 끝의 슬래시는 뗀다', () {
    expect(AppConfig.resolveApiBaseUrl('https://api.example', defined), 'https://api.example');
    expect(AppConfig.resolveApiBaseUrl(' https://api.example/ ', defined), 'https://api.example');
  });

  test('테스트(비웹) 환경에서는 런타임 값이 없어 dart-define 기본값', () {
    expect(AppConfig.apiBaseUrl, isNotEmpty);
  });
}
