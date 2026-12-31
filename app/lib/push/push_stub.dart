import '../state/app_state.dart';
import 'push_state.dart';

/// Not a browser: native push comes with the Android and iPhone apps.
Future<PushState> pushState(AppState app) async => PushState.unsupported;

Future<String?> enablePush(AppState app) async => 'Alerts in this version of the app are coming soon.';

Future<void> startPush(AppState app, void Function(String title, String body) show) async {}
