import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:web/web.dart' as web;

import '../api/server_api.dart';
import '../state/app_state.dart';
import 'push_state.dart';

bool get _isAppleMobile => RegExp('iPhone|iPad|iPod').hasMatch(web.window.navigator.userAgent);

/// Opened from the Home Screen (not a browser tab). iPhones only allow web push then.
bool get _standalone => web.window.matchMedia('(display-mode: standalone)').matches;

bool get _supported =>
    web.window.has('Notification') && web.window.navigator.has('serviceWorker') && web.window.has('PushManager');

Future<PushState> pushState(AppState app) async {
  if (_isAppleMobile && !_standalone) return PushState.needsHomeScreen;
  if (!_supported) return PushState.unsupported;
  return switch (web.Notification.permission) {
    'denied' => PushState.denied,
    'granted' when app.pushToken != null => PushState.on,
    _ => PushState.off,
  };
}

/// Asks for permission, gets this phone's notification address from Firebase, and gives it to every server.
/// Returns null when it worked, or a message saying why not. Must be called straight from a tap: iPhones only show
/// the permission question in response to one, so that comes first, before anything that waits on the network.
Future<String?> enablePush(AppState app) async {
  final state = await pushState(app);
  if (state == PushState.needsHomeScreen) {
    return 'On iPhone, alerts work once the app is on your Home Screen: tap Share, then Add to Home Screen, and open it from there.';
  }
  if (state == PushState.unsupported) return 'This browser can\'t receive alerts.';

  final answer = (await web.Notification.requestPermission().toDart).toDart;
  if (answer != 'granted') {
    return 'Alerts weren\'t allowed. You can allow them in your phone\'s settings for this app, then try again.';
  }
  try {
    final token = await _token(app);
    if (token == null) return 'Couldn\'t get this phone\'s notification address from Firebase. Try again.';
    final failed = await app.setPushToken(token);
    if (failed.length == app.servers.length && failed.isNotEmpty) {
      return 'Alerts are allowed, but no server answered. They\'ll be told the next time the app opens.';
    }
    return null;
  } on ApiException catch (e) {
    return e.message;
  } catch (e) {
    return 'Couldn\'t turn alerts on: $e';
  }
}

Future<String?> _token(AppState app) async {
  final config = await app.fromAnyServer((api) => api.pushConfig());
  if (Firebase.apps.isEmpty) {
    final w = config.value.web;
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: w['apiKey'] as String,
        appId: w['appId'] as String,
        messagingSenderId: w['messagingSenderId'] as String,
        projectId: w['projectId'] as String,
        authDomain: w['authDomain'] as String?,
        storageBucket: w['storageBucket'] as String?,
      ),
    );
  }
  // Firebase 17 adds register()/onRegistered, which deliver an installation ID for "direct send" instead of a token.
  // The server sends to tokens (FCM HTTP v1 "token"), which getToken still gives, so this keeps using it for now.
  // ignore: deprecated_member_use
  return FirebaseMessaging.instance.getToken(vapidKey: config.value.vapidKey);
}

/// When the app starts with alerts already on: keep the address fresh, and show alerts that arrive while the app is
/// open (the system shows them by itself only when it's in the background).
Future<void> startPush(AppState app, void Function(String title, String body) show) async {
  if (await pushState(app) != PushState.on) return;
  try {
    final token = await _token(app);
    if (token != null && token != app.pushToken) await app.setPushToken(token);
    // ignore: deprecated_member_use
    FirebaseMessaging.instance.onTokenRefresh.listen((t) => app.setPushToken(t));
    FirebaseMessaging.onMessage.listen((m) => show(m.notification?.title ?? 'Weather alert', m.notification?.body ?? ''));
  } catch (_) {
    // Offline at start-up: the address the servers have still works.
  }
}
