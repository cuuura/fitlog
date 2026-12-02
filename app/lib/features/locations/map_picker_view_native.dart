// 안드로이드·iOS: webview_flutter로 /map-picker를 연다. 선택 결과는 JavaScriptChannel `FitlogBridge`로 온다.
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/api/place_dto.dart';
import '../../l10n/gen/app_localizations.dart';

class MapPickerView extends StatefulWidget {
  const MapPickerView({super.key, required this.url, required this.onPicked});
  final Uri url;
  final void Function(PlaceResult place) onPicked;

  @override
  State<MapPickerView> createState() => _MapPickerViewState();
}

class _MapPickerViewState extends State<MapPickerView> {
  late final WebViewController _controller;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'FitlogBridge',
        onMessageReceived: (m) {
          final place = parsePlaceBridgeMessage(m.message);
          if (place != null) widget.onPicked(place); // JSON이 아니거나 장소가 아니면 무시
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (e) {
            if (e.isForMainFrame == true && mounted) setState(() => _failed = true);
          },
        ),
      );
    final platform = _controller.platform;
    if (platform is AndroidWebViewController) {
      // 지도의 '내 위치' 버튼(navigator.geolocation)용. 거부하면 지도는 그대로 쓰고 '내 위치'만 안 된다.
      platform.setGeolocationPermissionsPromptCallbacks(onShowPrompt: _onGeolocationPrompt);
    }
    _controller.loadRequest(widget.url);
  }

  /// 앱의 위치 권한이 이미 있으면 바로 허용, 없으면 런타임 권한을 한 번 묻는다. 거부·오류는 허용하지 않음.
  Future<GeolocationPermissionsResponse> _onGeolocationPrompt(GeolocationPermissionsRequestParams request) async {
    try {
      var status = await Permission.locationWhenInUse.status;
      if (!status.isGranted) status = await Permission.locationWhenInUse.request();
      return GeolocationPermissionsResponse(allow: status.isGranted, retain: false);
    } catch (_) {
      return const GeolocationPermissionsResponse(allow: false, retain: false);
    }
  }

  void _retry() {
    setState(() {
      _failed = false;
      _loading = true;
    });
    _controller.loadRequest(widget.url);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.mapLoadFailed, key: const Key('map-picker-failed'), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(key: const Key('map-picker-retry'), onPressed: _retry, child: Text(l.commonRetry)),
            ],
          ),
        ),
      );
    }
    return Stack(
      children: [
        WebViewWidget(controller: _controller),
        if (_loading) const Center(child: CircularProgressIndicator()),
      ],
    );
  }
}
