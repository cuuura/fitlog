// 지도 선택 화면 본체. 모바일은 WebView, 웹은 iframe(조건부 import라 VM 분석·테스트에서는 WebView 쪽이 쓰인다).
export 'map_picker_view_native.dart' if (dart.library.js_interop) 'map_picker_view_web.dart';
