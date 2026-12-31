import 'package:flutter/foundation.dart';

import '../api/models.dart';
import '../api/server_api.dart';
import 'app_state.dart';

/// The weather for the selected place, shared by the Weather and Hourly tabs so they show the same thing
/// and it's only fetched once. Reloads by itself when you pick another place.
class WeatherFeed extends ChangeNotifier {
  WeatherFeed(this.app) {
    app.addListener(_placeMaybeChanged);
    _placeMaybeChanged();
  }

  final AppState app;
  FromServer<WeatherReport>? report;
  String? error;
  bool loading = false;
  String? _shownKey;
  DateTime? loadedAt;

  void _placeMaybeChanged() {
    final key = app.selectedPlace?.key;
    if (key == _shownKey) return;
    _shownKey = key;
    report = null;
    error = null;
    load();
  }

  /// Fetches again if what's shown is older than [maxAge] (or always, with the default).
  Future<void> load({Duration maxAge = Duration.zero}) async {
    final place = app.selectedPlace;
    if (place == null) return notifyListeners();
    if (loadedAt != null && report != null && DateTime.now().difference(loadedAt!) < maxAge) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final r = await app.fromAnyServer((api) => api.weather(place.lat, place.lon));
      if (place.key == app.selectedPlace?.key) {
        report = r;
        loadedAt = DateTime.now();
      }
    } on ApiException catch (e) {
      error = e.message;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    app.removeListener(_placeMaybeChanged);
    super.dispose();
  }
}
