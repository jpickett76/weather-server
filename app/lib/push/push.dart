// Turning alerts on for this phone. In a browser that's web push (iPhone Home Screen web apps since iOS 16.4,
// Android Chrome, desktop browsers). In the Android app it's Firebase Cloud Messaging; the iPhone app comes later.
export 'push_stub.dart' if (dart.library.js_interop) 'push_web.dart' if (dart.library.io) 'push_native.dart';
export 'push_state.dart';
