import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../api/models.dart';
import '../api/server_api.dart';

/// Where the app keeps its settings. The real app uses shared_preferences; tests use a map.
abstract class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class MemoryStore implements KeyValueStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
}

/// One weather server this phone is registered with.
class ServerEntry {
  ServerEntry({required this.url, required this.token, required this.deviceId, this.name});

  factory ServerEntry.fromJson(Map<String, dynamic> j) => ServerEntry(
      url: j['url'] as String, token: j['token'] as String, deviceId: (j['device_id'] as num).toInt(), name: j['name'] as String?);

  final String url;
  final String token;
  final int deviceId;
  String? name;

  Map<String, Object?> toJson() => {'url': url, 'token': token, 'device_id': deviceId, 'name': name};
  String get label => name ?? Uri.parse(url).host;
}

/// A saved place. The phone's copy is the master; every server gets a copy, under that server's own ID.
class SavedPlace {
  SavedPlace({
    required this.key,
    required this.name,
    required this.lat,
    required this.lon,
    this.alertsEnabled = true,
    this.minSeverity = 'Moderate',
    Map<String, int>? serverIds,
  }) : serverIds = serverIds ?? {};

  factory SavedPlace.fromJson(Map<String, dynamic> j) => SavedPlace(
        key: j['key'] as String,
        name: j['name'] as String,
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        alertsEnabled: j['alerts_enabled'] as bool? ?? true,
        minSeverity: j['min_severity'] as String? ?? 'Moderate',
        serverIds: (j['server_ids'] as Map<String, dynamic>? ?? const {}).map((k, v) => MapEntry(k, (v as num).toInt())),
      );

  static const levels = ['Minor', 'Moderate', 'Severe', 'Extreme'];

  final String key;
  String name;
  double lat;
  double lon;
  bool alertsEnabled;
  String minSeverity;
  final Map<String, int> serverIds; // server URL -> that server's ID for this place

  Map<String, Object?> toJson() => {
        'key': key, 'name': name, 'lat': lat, 'lon': lon, 'alerts_enabled': alertsEnabled,
        'min_severity': minSeverity, 'server_ids': serverIds,
      };

  Map<String, Object?> get settings => {'name': name, 'alerts_enabled': alertsEnabled, 'min_severity': minSeverity};
}

/// What the app last heard from a server.
class ServerHealth {
  ServerHealth.ok(ServerStatus this.status) : error = null, checkedAt = DateTime.now();
  ServerHealth.failed(String this.error) : status = null, checkedAt = DateTime.now();

  final ServerStatus? status;
  final String? error;
  final DateTime checkedAt;

  bool get reachable => status != null;
}

/// The result of asking "any server" for something, and which server answered.
class FromServer<T> {
  FromServer(this.value, this.server);
  final T value;
  final ServerEntry server;
}

class AppState extends ChangeNotifier {
  AppState(this._store, {http.Client Function()? client}) : _client = client;

  final KeyValueStore _store;
  final http.Client Function()? _client;

  final List<ServerEntry> servers = [];
  final List<SavedPlace> places = [];
  final Map<String, ServerHealth> health = {};
  final Map<String, String> syncErrors = {}; // server URL -> why places couldn't be copied there
  final Map<String, DeviceInfo> devices = {}; // server URL -> this phone's record there (name, invite)
  String? selectedPlaceKey;
  bool loaded = false;

  /// This phone's notification address (Firebase push token), once alerts are turned on. Every server gets it.
  String? pushToken;

  /// The radar map's look: 'auto' (match the phone's light or dark mode), 'light' or 'dark'.
  String mapStyle = 'auto';

  ServerApi api(ServerEntry s) => ServerApi(s.url, token: s.token, client: _client?.call());

  SavedPlace? get selectedPlace =>
      places.where((p) => p.key == selectedPlaceKey).firstOrNull ?? places.firstOrNull;

  // ---- Saving and loading ----

  Future<void> load() async {
    final raw = await _store.read('state');
    if (raw != null) {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      servers..clear()..addAll((j['servers'] as List).cast<Map<String, dynamic>>().map(ServerEntry.fromJson));
      places..clear()..addAll((j['places'] as List).cast<Map<String, dynamic>>().map(SavedPlace.fromJson));
      selectedPlaceKey = j['selected'] as String?;
      mapStyle = j['map_style'] as String? ?? 'auto';
      pushToken = j['push_token'] as String?;
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    await _store.write('state', jsonEncode({
      'servers': servers.map((s) => s.toJson()).toList(),
      'places': places.map((p) => p.toJson()).toList(),
      'selected': selectedPlaceKey,
      'map_style': mapStyle,
      'push_token': pushToken,
    }));
    notifyListeners();
  }

  // ---- Servers ----

  /// Registers with a new server using an invite code, then copies the saved places to it.
  Future<ServerEntry> addServer(String address, String inviteCode, {required String platform, String? deviceName}) async {
    final url = ServerApi.normalizeUrl(address);
    if (servers.any((s) => s.url == url)) throw ApiException('This phone already uses that server');

    final open = ServerApi(url, client: _client?.call());
    final status = await open.status(); // confirms it's really a weather server before using the invite
    final reg = await open.register(inviteCode, platform: platform, name: deviceName);
    final entry = ServerEntry(url: url, token: reg.token, deviceId: reg.deviceId, name: status.name);
    servers.add(entry);
    health[url] = ServerHealth.ok(status);
    await _save();
    await syncPlaces(entry);
    if (pushToken != null) await _sendPushToken(entry); // alerts were already on: this server sends them too
    return entry;
  }

  /// Forgets a server. Also tells the server, if it's reachable, so it stops sending alerts here.
  Future<void> removeServer(ServerEntry s) async {
    try {
      await api(s).unregister();
    } on ApiException {
      // Unreachable or already removed there. Forget it here anyway.
    }
    servers.remove(s);
    health.remove(s.url);
    devices.remove(s.url);
    syncErrors.remove(s.url);
    for (final p in places) {
      p.serverIds.remove(s.url);
    }
    await _save();
  }

  /// Fetches this phone's record (name, invite) from every server.
  Future<void> loadDevices() async {
    await Future.wait(servers.map((s) async {
      try {
        devices[s.url] = await api(s).device();
      } on ApiException {
        // Unreachable right now; the Servers tab just won't show the invite details for it.
      }
    }));
    notifyListeners();
  }

  /// The name this phone goes by. The same name is used on every server.
  String? get deviceName => devices.values.map((d) => d.name).whereType<String>().firstOrNull;

  /// Renames this phone on every server. Returns the servers it couldn't reach (it's renamed on the rest).
  Future<List<ServerEntry>> renameDevice(String name) async {
    final failed = <ServerEntry>[];
    await Future.wait(servers.map((s) async {
      try {
        await api(s).rename(name.trim());
      } on ApiException {
        failed.add(s);
      }
    }));
    await loadDevices();
    return failed;
  }

  Future<void> checkServers() async {
    await Future.wait(servers.map((s) async {
      try {
        health[s.url] = ServerHealth.ok(await api(s).status());
      } on ApiException catch (e) {
        health[s.url] = ServerHealth.failed(e.message);
      }
    }));
    notifyListeners();
  }

  /// Servers in the order to try them: ones that answered last time first, and among those, ones whose alert
  /// checks are working. Otherwise the order they were added.
  List<ServerEntry> get serversInOrder {
    int score(ServerEntry s) {
      final h = health[s.url];
      if (h == null) return 1; // not checked yet
      if (!h.reachable) return 0;
      return h.status!.alertsOk ? 3 : 2;
    }

    final indexed = servers.indexed.toList()
      ..sort((a, b) {
        final byScore = score(b.$2).compareTo(score(a.$2));
        return byScore != 0 ? byScore : a.$1.compareTo(b.$1);
      });
    return indexed.map((e) => e.$2).toList();
  }

  /// Asks servers in turn until one answers. A server that's down, or no longer knows this phone, is skipped.
  /// A real answer, such as "that location isn't covered", is returned straight away.
  Future<FromServer<T>> fromAnyServer<T>(Future<T> Function(ServerApi api) request) async {
    if (servers.isEmpty) throw ApiException('Add a weather server first');
    ApiException? last;
    for (final s in serversInOrder) {
      try {
        final value = await request(api(s));
        return FromServer(value, s);
      } on ApiException catch (e) {
        last = e;
        if (!e.reachable) {
          health[s.url] = ServerHealth.failed(e.message);
        } else if (!e.unauthorized) {
          rethrow;
        }
      }
    }
    notifyListeners();
    throw ApiException(
        servers.length == 1 ? last!.message : 'None of your ${servers.length} weather servers answered. ${last!.message}',
        reachable: false);
  }

  // ---- Places ----

  Future<SavedPlace> addPlace(String name, double lat, double lon) async {
    final place = SavedPlace(key: _newKey(), name: name.trim(), lat: lat, lon: lon);
    places.add(place);
    selectedPlaceKey ??= place.key;
    await _save();
    await syncAllPlaces();
    return place;
  }

  Future<void> updatePlace(SavedPlace place, {String? name, bool? alertsEnabled, String? minSeverity}) async {
    if (name != null) place.name = name.trim();
    if (alertsEnabled != null) place.alertsEnabled = alertsEnabled;
    if (minSeverity != null) place.minSeverity = minSeverity;
    await _save();
    await syncAllPlaces();
  }

  Future<void> deletePlace(SavedPlace place) async {
    places.remove(place);
    if (selectedPlaceKey == place.key) selectedPlaceKey = places.firstOrNull?.key;
    await _save();
    await syncAllPlaces();
  }

  /// Saves this phone's notification address and gives it to every server. Returns the servers that didn't answer;
  /// they get it the next time the app opens (see syncPushToken).
  Future<List<ServerEntry>> setPushToken(String? token) async {
    pushToken = token;
    await _save();
    return syncPushToken();
  }

  Future<List<ServerEntry>> syncPushToken() async {
    final failed = <ServerEntry>[];
    await Future.wait(servers.map((s) async {
      if (!await _sendPushToken(s)) failed.add(s);
    }));
    return failed;
  }

  Future<bool> _sendPushToken(ServerEntry s) async {
    try {
      await api(s).setPushToken(pushToken);
      return true;
    } on ApiException {
      return false;
    }
  }

  Future<void> setMapStyle(String style) async {
    mapStyle = style;
    await _save();
  }

  Future<void> selectPlace(SavedPlace place) async {
    selectedPlaceKey = place.key;
    await _save();
  }

  Future<void> syncAllPlaces() => Future.wait(servers.map(syncPlaces));

  /// Makes one server's saved places match the phone's: creates what's missing, updates what changed,
  /// and removes places the phone deleted while that server was unreachable.
  Future<void> syncPlaces(ServerEntry s) async {
    final client = api(s);
    try {
      final remote = {for (final r in await client.places()) (r['id'] as num).toInt(): r};
      final wanted = <int>{};
      for (final p in List.of(places)) {
        final id = p.serverIds[s.url];
        final there = id == null ? null : remote[id];
        if (there == null) {
          final created = await client.createPlace({...p.settings, 'lat': p.lat, 'lon': p.lon});
          p.serverIds[s.url] = (created['id'] as num).toInt();
        } else if (p.settings.entries.any((e) => there[e.key] != e.value)) {
          await client.updatePlace(id!, p.settings);
        }
        wanted.add(p.serverIds[s.url]!);
      }
      for (final id in remote.keys.where((id) => !wanted.contains(id))) {
        await client.deletePlace(id);
      }
      syncErrors.remove(s.url);
    } on ApiException catch (e) {
      syncErrors[s.url] = e.message;
      if (!e.reachable) health[s.url] = ServerHealth.failed(e.message);
    }
    await _save();
  }

  static final _random = Random.secure();
  static String _newKey() => List.generate(16, (_) => _random.nextInt(16).toRadixString(16)).join();
}
