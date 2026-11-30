// 웹에서만 `window.FITLOG_API_BASE_URL`(env.js)을 읽는다. 그 외 플랫폼은 항상 null.
export 'runtime_env_stub.dart' if (dart.library.js_interop) 'runtime_env_web.dart';
