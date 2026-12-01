import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_web/web_only.dart' as web;

import 'google_id_token_source.dart';

/// 웹 Google 로그인 버튼. 버튼을 누르면 Google이 [GoogleSignIn.authenticationEvents]로 로그인 이벤트를 보내고,
/// 거기서 ID 토큰을 꺼내 [onIdToken]으로 넘긴다(서버로 보내는 일은 호출한 쪽이 한다).
class GoogleWebSignInButton extends StatefulWidget {
  const GoogleWebSignInButton({super.key, required this.clientId, required this.onIdToken, required this.onError});

  final String clientId;
  final void Function(String idToken) onIdToken;
  final void Function(Object error) onError;

  @override
  State<GoogleWebSignInButton> createState() => _GoogleWebSignInButtonState();
}

class _GoogleWebSignInButtonState extends State<GoogleWebSignInButton> {
  StreamSubscription<GoogleSignInAuthenticationEvent>? _sub;
  late final Future<void> _init;

  @override
  void initState() {
    super.initState();
    _init = ensureGoogleSignInInitialized(widget.clientId).then((_) {
      if (!mounted) return;
      _sub = GoogleSignIn.instance.authenticationEvents.listen(
        (e) {
          if (e is GoogleSignInAuthenticationEventSignIn) {
            widget.onIdToken(e.user.authentication.idToken ?? '');
          }
        },
        onError: (Object err) {
          // 사용자가 팝업을 닫은 경우는 조용히 넘긴다.
          if (err is GoogleSignInException && err.code == GoogleSignInExceptionCode.canceled) return;
          widget.onError(err);
        },
      );
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _init,
      builder: (context, snap) {
        if (snap.hasError) return const SizedBox.shrink();
        if (snap.connectionState != ConnectionState.done) return const SizedBox(height: 44);
        return Center(child: web.renderButton());
      },
    );
  }
}
