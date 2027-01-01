import '../state/app_state.dart';
import 'push_state.dart';

/// Neither a browser nor a phone app (tests, for example).
Future<PushState> pushState(AppState app) async => PushState.unsupported;

Future<String?> enablePush(AppState app) async => 'Alerts in this version of the app are coming soon.';

Future<void> startPush(AppState app, void Function(String title, String body) show) async {}
