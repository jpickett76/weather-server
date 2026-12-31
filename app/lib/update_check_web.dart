import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

/// The build this copy of the app came from, set by build_web.sh with --dart-define=BUILD_ID=...
const buildId = String.fromEnvironment('BUILD_ID');

/// Asks the server which build it has now, and reloads the page if it's a newer one.
Future<void> reloadIfUpdated() async {
  if (buildId.isEmpty) return; // a development build
  try {
    final url = Uri.base.resolve('build_id.txt').replace(queryParameters: {'t': '${DateTime.now().millisecondsSinceEpoch}'});
    final response = await http.get(url).timeout(const Duration(seconds: 8));
    final latest = response.body.trim();
    if (response.statusCode == 200 && latest.isNotEmpty && latest != buildId) web.window.location.reload();
  } catch (_) {
    // Offline or the server is busy: try again next time.
  }
}
