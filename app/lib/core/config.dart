import 'platform/runtime_env.dart';

/// 빌드 시 `--dart-define`으로 넣는 설정.
/// 예: flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080 --dart-define=GOOGLE_SERVER_CLIENT_ID=xxx.apps.googleusercontent.com
abstract final class AppConfig {
  static const _apiBaseUrlDefine = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8080');

  /// 웹은 실행 시점의 `window.FITLOG_API_BASE_URL`(env.js)이 비어 있지 않으면 그것을, 아니면 dart-define 값을 쓴다.
  static String get apiBaseUrl => resolveApiBaseUrl(readRuntimeApiBaseUrl(), _apiBaseUrlDefine);

  /// 런타임 값(JS)이 공백 아닌 문자열이면 그 값(끝의 `/` 제거), 아니면 [defined].
  static String resolveApiBaseUrl(String? runtime, String defined) {
    final r = runtime?.trim() ?? '';
    if (r.isEmpty) return defined;
    return r.endsWith('/') ? r.substring(0, r.length - 1) : r;
  }

  /// 웹 Google 로그인용 웹 클라이언트 ID. 비어 있으면 웹에서 Google 로그인을 숨긴다.
  static const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// Google Sign-In이 서버용 ID 토큰을 받기 위한 웹 클라이언트 ID.
  static const googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  /// 동의 문서 버전(ACC-6). 문서가 바뀌면 올린다.
  /// 서버 CURRENT_CONSENT_VERSION(server/.../account/AccountRoutes.kt)과 같아야 한다. 다르면 동의해도 계속 동의 화면에 남는다.
  static const consentVersion = '2026-11-01';

  /// 안드로이드 앱(APK) 내려받기 주소. 웹의 "안드로이드 앱 받기" 버튼이 연다.
  static const appDownloadUrl = String.fromEnvironment(
    'APP_DOWNLOAD_URL',
    defaultValue: 'https://github.com/cuuura/fitlog/releases/download/test-build/fitlog-test.apk',
  );

  /// CI 빌드 번호와 커밋(앞 7자). 로컬 빌드는 빈 값. 설정·진단 정보에 보여 어떤 APK인지 가려낸다.
  static const buildNumber = String.fromEnvironment('BUILD_NUMBER');
  static const buildSha = String.fromEnvironment('BUILD_SHA');
  static String get buildLabel =>
      buildNumber.isEmpty && buildSha.isEmpty ? 'local' : '$buildNumber${buildSha.isEmpty ? '' : ' ($buildSha)'}';
}
