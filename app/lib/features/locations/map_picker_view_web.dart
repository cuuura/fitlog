// 웹: 서버와 같은 주소의 /map-picker를 iframe으로 띄우고, 선택 결과는 window.postMessage({type:"fitlog.place", place})로 받는다.
import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../../core/api/place_dto.dart';
import 'map_picker_logic.dart';

class MapPickerView extends StatefulWidget {
  const MapPickerView({super.key, required this.url, required this.onPicked});
  final Uri url;
  final void Function(PlaceResult place) onPicked;

  @override
  State<MapPickerView> createState() => _MapPickerViewState();
}

class _MapPickerViewState extends State<MapPickerView> {
  StreamSubscription<web.MessageEvent>? _sub;

  @override
  void initState() {
    super.initState();
    final expected = mapPickerExpectedOrigin(widget.url, web.window.location.origin);
    _sub = web.EventStreamProviders.messageEvent.forTarget(web.window).listen((e) {
      if (e.origin != expected) return; // 다른 출처의 메시지는 무시
      final place = parsePlaceWebMessage(e.data.dartify());
      if (place != null) widget.onPicked(place);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView.fromTagName(
      tagName: 'iframe',
      onElementCreated: (Object element) {
        (element as web.HTMLIFrameElement)
          ..src = widget.url.toString()
          ..allow = 'geolocation'
          ..style.border = 'none'
          ..style.width = '100%'
          ..style.height = '100%';
      },
    );
  }
}
