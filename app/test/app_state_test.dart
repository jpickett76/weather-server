import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:weather/api/server_api.dart';
import 'package:weather/state/app_state.dart';
import 'package:weather/state/weather_feed.dart';

/// A pretend weather server that keeps places in memory, like the real one.
class FakeServer {
  FakeServer(this.host, {this.name = 'Test Server'});

  final String host;
  final String name;
  bool up = true;
  bool alertsOk = true;
  final Map<int, Map<String, dynamic>> places = {};
  int _nextId = 1;
  int weatherCalls = 0;
  String? deviceName;
  String? pushToken;
  final tokens = <String>{};

  http.Response handle(http.Request r) {
    if (!up) throw http.ClientException('connection refused');
    final path = r.url.path;
    if (path == '/v1/status') return _json({'name': name, 'alerts_ok': alertsOk, 'push_enabled': true});
    if (path == '/v1/devices' && r.method == 'POST') {
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      if (body['invite_code'] != 'GOOD') return _json({'error': 'That invite code isn\'t valid'}, 403);
      final token = '$host-token';
      tokens.add(token);
      return _json({'device_id': 7, 'token': token}, 201);
    }
    if (!tokens.contains(r.headers['Authorization']?.replaceFirst('Bearer ', ''))) {
      return _json({'error': 'This phone isn\'t registered.'}, 401);
    }
    if (path == '/v1/device' && r.method == 'DELETE') return http.Response('', 204);
    if (path == '/v1/device' && r.method == 'GET') {
      return _json({'id': 7, 'name': deviceName, 'invite': {'label': 'Family', 'used': 2, 'max': 5}});
    }
    if (path == '/v1/device' && r.method == 'PATCH') {
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      if (body.containsKey('name')) deviceName = body['name'] as String?;
      if (body.containsKey('push_token')) pushToken = body['push_token'] as String?;
      return _json({'id': 7, 'name': deviceName});
    }
    if (path == '/v1/weather') {
      weatherCalls++;
      if (r.url.queryParameters['lat'] == '0.0') return _json({'error': 'The National Weather Service doesn\'t cover that location'}, 404);
      return _json({'place': {'city': 'Linn', 'state': 'KS'}, 'alerts': [], 'from': host});
    }
    if (path == '/v1/places' && r.method == 'GET') return _json(places.values.toList());
    if (path == '/v1/places' && r.method == 'POST') {
      final id = _nextId++;
      places[id] = {'id': id, ...jsonDecode(r.body) as Map<String, dynamic>};
      return _json(places[id], 201);
    }
    final m = RegExp(r'^/v1/places/(\d+)$').firstMatch(path);
    if (m != null) {
      final id = int.parse(m[1]!);
      if (!places.containsKey(id)) return _json({'error': 'Not found'}, 404);
      if (r.method == 'DELETE') {
        places.remove(id);
        return http.Response('', 204);
      }
      places[id]!.addAll(jsonDecode(r.body) as Map<String, dynamic>);
      return _json(places[id]);
    }
    return _json({'error': 'no route'}, 404);
  }

  static http.Response _json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});
}

void main() {
  late FakeServer home, brother;
  late MemoryStore store;
  late AppState app;

  AppState newApp() => AppState(store, client: () => MockClient((r) async {
        final server = [home, brother].firstWhere((s) => s.host == r.url.host);
        return server.handle(r);
      }));

  setUp(() async {
    home = FakeServer('home.example.com', name: 'Home');
    brother = FakeServer('brother.example.com', name: 'Brother');
    store = MemoryStore();
    app = newApp();
    await app.load();
  });

  test('turns what people type into a server address', () {
    expect(ServerApi.normalizeUrl(' weather.example.com/ '), 'https://weather.example.com');
    expect(ServerApi.normalizeUrl('http://192.168.1.50:3000'), 'http://192.168.1.50:3000');
    expect(() => ServerApi.normalizeUrl(''), throwsArgumentError);
  });

  test('a bad invite code adds nothing', () async {
    await expectLater(app.addServer('home.example.com', 'BAD', platform: 'android'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 403)));
    expect(app.servers, isEmpty);
  });

  test('places go to every server, including one added later', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'android');
    await app.addPlace('Home', 39.7, -97.1);
    await app.addPlace('Cabin', 40.1, -95.0);
    expect(home.places.length, 2);

    await app.addServer('brother.example.com', 'GOOD', platform: 'ios');
    expect(brother.places.values.map((p) => p['name']), ['Home', 'Cabin']);
    expect(app.servers.map((s) => s.label), ['Home', 'Brother']);
  });

  test('changes and deletions reach every server', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'android');
    await app.addServer('brother.example.com', 'GOOD', platform: 'android');
    final cabin = await app.addPlace('Cabin', 40.1, -95.0);
    await app.updatePlace(cabin, minSeverity: 'Severe', alertsEnabled: false);
    for (final s in [home, brother]) {
      expect(s.places.values.single, containsPair('min_severity', 'Severe'));
      expect(s.places.values.single, containsPair('alerts_enabled', false));
    }
    await app.deletePlace(cabin);
    expect(home.places, isEmpty);
    expect(brother.places, isEmpty);
  });

  test('a server that was down catches up when it comes back', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'android');
    await app.addServer('brother.example.com', 'GOOD', platform: 'android');
    final old = await app.addPlace('Old', 41.0, -96.0);

    brother.up = false;
    await app.addPlace('New', 39.7, -97.1);
    await app.deletePlace(old);
    expect(app.syncErrors.keys, ['https://brother.example.com']);
    expect(brother.places.values.map((p) => p['name']), ['Old']); // stale while it's down

    brother.up = true;
    await app.syncAllPlaces();
    expect(app.syncErrors, isEmpty);
    expect(brother.places.values.map((p) => p['name']), ['New']);
    expect(home.places.values.map((p) => p['name']), ['New']);
  });

  test('weather comes from whichever server answers', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'android');
    await app.addServer('brother.example.com', 'GOOD', platform: 'android');

    var r = await app.fromAnyServer((api) => api.weather(39.7, -97.1));
    expect(r.server.label, 'Home');

    home.up = false; // power cut at home
    r = await app.fromAnyServer((api) => api.weather(39.7, -97.1));
    expect(r.server.label, 'Brother');
    expect(r.value.j['from'], 'brother.example.com');

    // Even once home is back, the server that answered is tried first until the next status check,
    // so a flaky server doesn't slow every request down.
    home.up = true;
    r = await app.fromAnyServer((api) => api.weather(39.7, -97.1));
    expect(r.server.label, 'Brother');
    expect(home.weatherCalls, 1);
    await app.checkServers();
    r = await app.fromAnyServer((api) => api.weather(39.7, -97.1));
    expect(r.server.label, 'Home');
  });

  test('a server whose alert checks stopped is tried after one that works', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'android');
    await app.addServer('brother.example.com', 'GOOD', platform: 'android');
    home.alertsOk = false;
    await app.checkServers();
    expect(app.serversInOrder.map((s) => s.label), ['Brother', 'Home']);
  });

  test('a real answer is not hidden by trying other servers', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'android');
    await app.addServer('brother.example.com', 'GOOD', platform: 'android');
    await expectLater(app.fromAnyServer((api) => api.weather(0.0, 0.0)),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('doesn\'t cover'))));
    expect(brother.weatherCalls, 0);
  });

  test('when every server is down, says so', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'android');
    await app.addServer('brother.example.com', 'GOOD', platform: 'android');
    home.up = brother.up = false;
    await expectLater(app.fromAnyServer((api) => api.weather(39.7, -97.1)),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('None of your 2'))));
  });

  test('everything survives closing and reopening the app', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'android');
    final cabin = await app.addPlace('Cabin', 40.1, -95.0);
    await app.selectPlace(cabin);

    final reopened = newApp();
    await reopened.load();
    expect(reopened.servers.single.token, 'home.example.com-token');
    expect(reopened.selectedPlace!.name, 'Cabin');
    expect(reopened.selectedPlace!.serverIds, {'https://home.example.com': 1});
  });

  test('removing a server tells it and forgets it', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'android');
    await app.addPlace('Cabin', 40.1, -95.0);
    await app.removeServer(app.servers.single);
    expect(app.servers, isEmpty);
    expect(app.places.single.serverIds, isEmpty);
  });

  test('the Weather and Hourly tabs share one fetch, and it follows the selected place', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'android');
    final first = await app.addPlace('Home', 39.7, -97.1);
    final feed = WeatherFeed(app);
    await Future<void>.delayed(Duration.zero);
    await feed.load();
    expect(feed.report!.value.city, 'Linn, KS');
    final calls = home.weatherCalls;

    await feed.load(maxAge: const Duration(minutes: 10)); // recent enough: no new fetch
    expect(home.weatherCalls, calls);

    final second = await app.addPlace('Cabin', 40.1, -95.0);
    await app.selectPlace(second);
    await Future<void>.delayed(Duration.zero);
    expect(home.weatherCalls, greaterThan(calls));
    await app.selectPlace(first);
    feed.dispose();
  });

  test('shows how full the invite is, and renames the phone on every server', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'ios');
    await app.addServer('brother.example.com', 'GOOD', platform: 'ios');
    await app.loadDevices();
    final d = app.devices['https://home.example.com']!;
    expect([d.inviteLabel, d.inviteUsed, d.inviteMax], ['Family', 2, 5]);
    expect(app.deviceName, isNull);

    brother.up = false;
    final failed = await app.renameDevice('  Jon\'s iPhone ');
    expect(failed.map((s) => s.label), ['Brother']);
    expect(home.deviceName, 'Jon\'s iPhone');
    expect(app.deviceName, 'Jon\'s iPhone');

    brother.up = true;
    expect(await app.renameDevice('Jon\'s iPhone'), isEmpty);
    expect(brother.deviceName, 'Jon\'s iPhone');
  });

  test('the notification address reaches every server, including one that was down or added later', () async {
    await app.addServer('home.example.com', 'GOOD', platform: 'web');
    brother.up = false;
    final failed = await app.setPushToken('fcm-token-1');
    expect(home.pushToken, 'fcm-token-1');
    expect(failed, isEmpty); // brother isn't added yet

    brother.up = true;
    await app.addServer('brother.example.com', 'GOOD', platform: 'web');
    expect(brother.pushToken, 'fcm-token-1'); // a new server gets it straight away

    home.up = false;
    expect((await app.setPushToken('fcm-token-2')).map((s) => s.label), ['Home']);
    home.up = true;
    expect(await app.syncPushToken(), isEmpty);
    expect(home.pushToken, 'fcm-token-2');

    final reopened = newApp();
    await reopened.load();
    expect(reopened.pushToken, 'fcm-token-2');
  });
}
