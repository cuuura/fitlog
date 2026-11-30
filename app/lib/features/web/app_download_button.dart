// "안드로이드 앱 받기" 버튼. 웹에서 앱(APK) 내려받기 주소를 새 탭으로 연다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../l10n/gen/app_localizations.dart';

/// 주소를 여는 함수. 테스트에서 덮어쓴다.
final appDownloadLauncherProvider = Provider<Future<void> Function(Uri)>(
  (_) => (uri) async {
    await launchUrl(uri, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
  },
);

Future<void> openAppDownload(WidgetRef ref) =>
    ref.read(appDownloadLauncherProvider)(Uri.parse(AppConfig.appDownloadUrl));

/// 앱 받기 버튼. [label]을 안 주면 "안드로이드 앱 받기".
class AppDownloadButton extends ConsumerWidget {
  const AppDownloadButton({super.key, this.label, this.filled = false, this.icon = Icons.android});

  final String? label;
  final bool filled;
  final IconData icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = label ?? AppLocalizations.of(context).webGetApp;
    void onTap() => openAppDownload(ref);
    return filled
        ? FilledButton.icon(onPressed: onTap, icon: Icon(icon, size: 18), label: Text(text))
        : OutlinedButton.icon(onPressed: onTap, icon: Icon(icon, size: 18), label: Text(text));
  }
}

/// 웹에서 "운동 시작" 자리에 놓는 "앱에서 기록하기" 버튼.
class RecordInAppButton extends ConsumerWidget {
  const RecordInAppButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      AppDownloadButton(key: const Key('record-in-app'), label: AppLocalizations.of(context).webRecordInApp, filled: true);
}
