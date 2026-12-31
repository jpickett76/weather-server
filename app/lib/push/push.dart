// Turning alerts on for this phone. In a browser that's web push (iPhone Home Screen web apps since iOS 16.4,
// Android Chrome, desktop browsers). The native Android and iPhone apps will get their own versions later.
export 'push_stub.dart' if (dart.library.js_interop) 'push_web.dart';
export 'push_state.dart';
