import 'dart:js_interop';

@JS('FITLOG_API_BASE_URL')
external JSAny? get _fitlogApiBaseUrl;

/// env.js가 넣은 `window.FITLOG_API_BASE_URL`. 없거나 문자열이 아니면 null.
String? readRuntimeApiBaseUrl() {
  try {
    final v = _fitlogApiBaseUrl;
    if (v == null || !v.isA<JSString>()) return null;
    return (v as JSString).toDart;
  } catch (_) {
    return null;
  }
}
