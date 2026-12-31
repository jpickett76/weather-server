// Keeps the web app current. Phones (especially iPhone Home Screen apps) resume a web app where it was left
// instead of reloading it, so they can run an old build for days. Each build is stamped with an ID (see
// build_web.sh); when the app comes back to the front it asks the server for the current ID and reloads if
// it's different. Native apps update through their stores, so this does nothing there.
export 'update_check_stub.dart' if (dart.library.js_interop) 'update_check_web.dart';
