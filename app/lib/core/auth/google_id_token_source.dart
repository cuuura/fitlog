import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../api/api_providers.dart';
import '../config.dart';

/// Google 로그인에서 서버로 보낼 ID 토큰을 얻는 부분. 테스트에서 바꿔 끼운다.
abstract interface class GoogleIdTokenSource {
  /// 사용자가 취소하면 null.
  Future<String?> fetchIdToken();
  Future<void> signOut();
}

/// Google 클라이언트 ID 결정 규칙(순수 함수).
/// 서버가 준 값이 있으면 그것, 없으면 빌드 값. 웹은 [webBuild], 안드로이드는 [serverBuild]를 먼저 보고
/// 비었으면 [webBuild]도 후보로 쓴다. 하나도 없으면 null.
String? resolveGoogleClientId({
  String? server,
  required String webBuild,
  required String serverBuild,
  required bool isWeb,
}) {
  String? pick(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
  final candidates = isWeb
      ? [server, webBuild]
      : [server, serverBuild, webBuild];
  for (final c in candidates) {
    final v = pick(c);
    if (v != null) return v;
  }
  return null;
}

/// 서버 응답([serverId], 아직 모르면 null)과 빌드 값으로 이 플랫폼에서 쓸 Google 클라이언트 ID.
String? googleClientIdFor(String? serverId) => resolveGoogleClientId(
  server: serverId,
  webBuild: AppConfig.googleWebClientId,
  serverBuild: AppConfig.googleServerClientId,
  isWeb: kIsWeb,
);

/// 로그인 화면·버튼이 쓰는, 결정된 Google 클라이언트 ID. 서버 조회 전·실패 땐 빌드 값만으로 정한다.
final googleClientIdProvider = Provider.autoDispose<String?>(
  (ref) =>
      googleClientIdFor(ref.watch(authMethodsProvider).value?.googleClientId),
);

Future<void>? _googleInit;

/// GoogleSignIn 초기화. 7.x 는 initialize 를 앱 전체에서 한 번만 불러야 하므로, 이미 초기화됐으면
/// (다른 ID 였더라도) 그대로 둔다. 웹은 clientId, 모바일은 serverClientId 로 [clientId]를 쓴다.
Future<void> ensureGoogleSignInInitialized(String? clientId) {
  return _googleInit ??=
      (kIsWeb
              ? GoogleSignIn.instance.initialize(clientId: clientId)
              : GoogleSignIn.instance.initialize(serverClientId: clientId))
          .catchError((Object e) {
            _googleInit = null; // 실패하면 다음에 다시 시도할 수 있게 한다.
            throw e;
          });
}

class GoogleSignInIdTokenSource implements GoogleIdTokenSource {
  /// 로그인 직전에 결정된 클라이언트 ID 를 돌려준다.
  GoogleSignInIdTokenSource(this._clientId);

  final Future<String?> Function() _clientId;

  @override
  Future<String?> fetchIdToken() async {
    await ensureGoogleSignInInitialized(await _clientId());
    try {
      final account = await GoogleSignIn.instance.authenticate();
      return account.authentication.idToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await ensureGoogleSignInInitialized(await _clientId());
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // 초기화할 수 없으면(Google 미설정) 로그아웃할 Google 세션도 없다.
    }
  }
}

final googleIdTokenSourceProvider = Provider<GoogleIdTokenSource>((ref) {
  Future<String?> clientId() async {
    String? serverId;
    try {
      serverId = (await ref.read(authMethodsProvider.future)).googleClientId;
    } catch (_) {}
    return googleClientIdFor(serverId);
  }

  return GoogleSignInIdTokenSource(clientId);
});
