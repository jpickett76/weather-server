import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../api/server_api.dart';
import '../state/app_state.dart';
import 'push_state.dart';

/// Starts Firebase from the settings built into the app (android/app/google-services.json). False when the app was
/// built without them, or on a platform that doesn't have push here yet.
Future<bool> _ready() async {
  if (!Platform.isAndroid) return false;
  if (Firebase.apps.isNotEmpty) return true;
  try {
    await Firebase.initializeApp();
    return true;
  } catch (_) {
    return false;
  }
}

Future<PushState> pushState(AppState app) async {
  if (!await _ready()) return PushState.unsupported;
  final settings = await FirebaseMessaging.instance.getNotificationSettings();
  return switch (settings.authorizationStatus) {
    AuthorizationStatus.denied => PushState.denied,
    AuthorizationStatus.authorized || AuthorizationStatus.provisional when app.pushToken != null => PushState.on,
    _ => PushState.off,
  };
}

/// Asks for permission (Android 13 and later), gets this phone's notification address from Firebase, and gives it to
/// every server. Returns null when it worked, or a message saying why not.
Future<String?> enablePush(AppState app) async {
  if (!await _ready()) return 'This copy of the app was built without alerts.';
  final answer = await FirebaseMessaging.instance.requestPermission();
  if (answer.authorizationStatus == AuthorizationStatus.denied) {
    return 'Alerts weren\'t allowed. You can allow them in your phone\'s settings for this app, then try again.';
  }
  try {
    final token = await _token();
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

// Firebase 17 adds register()/onRegistered for "direct send" installation IDs. The server sends to tokens (FCM HTTP
// v1 "token"), which getToken still gives, so this keeps using it, as the web version does.
// ignore: deprecated_member_use
Future<String?> _token() => FirebaseMessaging.instance.getToken();

/// When the app starts with alerts already on: keep the address fresh, and show alerts that arrive while the app is
/// open (Android shows them by itself only when the app is in the background or closed).
Future<void> startPush(AppState app, void Function(String title, String body) show) async {
  if (await pushState(app) != PushState.on) return;
  // ignore: deprecated_member_use
  FirebaseMessaging.instance.onTokenRefresh.listen((t) => app.setPushToken(t));
  FirebaseMessaging.onMessage.listen((m) => show(m.notification?.title ?? 'Weather alert', m.notification?.body ?? ''));
  try {
    final token = await _token();
    if (token != null && token != app.pushToken) await app.setPushToken(token);
  } catch (_) {
    // Offline at start-up: the address the servers have still works.
  }
}
