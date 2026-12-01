import 'package:flutter/widgets.dart';

/// 모바일·테스트: 쓰지 않는다(로그인 화면이 웹일 때만 만든다).
class GoogleWebSignInButton extends StatelessWidget {
  const GoogleWebSignInButton({super.key, required this.clientId, required this.onIdToken, required this.onError});

  final String clientId;
  final void Function(String idToken) onIdToken;
  final void Function(Object error) onError;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
