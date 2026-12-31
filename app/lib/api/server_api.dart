import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

/// Something went wrong talking to one server.
/// [reachable] is false when the server didn't answer at all (power cut, no internet), which is when
/// the app should quietly try another server. When it's true, the server answered with a real error.
class ApiException implements Exception {
  ApiException(this.message, {this.status, this.reachable = true});
  final String message;
  final int? status;
  final bool reachable;

  bool get unauthorized => status == 401;

  @override
  String toString() => message;
}

/// Talks to one weather server.
class ServerApi {
  ServerApi(this.baseUrl, {this.token, http.Client? client, this.timeout = const Duration(seconds: 12)})
      : _http = client ?? http.Client();

  final String baseUrl;
  final String? token;
  final Duration timeout;
  final http.Client _http;

  /// Turns what someone typed ("weather.example.com", "https://weather.example.com/") into a base URL.
  static String normalizeUrl(String input) {
    var s = input.trim();
    if (s.isEmpty) throw ArgumentError('Enter the server address');
    if (!s.contains('://')) s = 'https://$s';
    final uri = Uri.tryParse(s);
    if (uri == null || uri.host.isEmpty || !uri.hasScheme) throw ArgumentError('That doesn\'t look like a web address');
    return uri.replace(path: uri.path.replaceAll(RegExp(r'/+$'), ''), query: null, fragment: null).toString();
  }

  Future<ServerStatus> status() async => ServerStatus.fromJson(await _send('GET', '/v1/status') as Map<String, dynamic>);

  /// Registers this phone with an invite code. Returns the server's token, which is shown only once.
  Future<({int deviceId, String token})> register(String inviteCode, {required String platform, String? name}) async {
    final j = await _send('POST', '/v1/devices',
            body: {'invite_code': inviteCode, 'platform': platform, if (name != null && name.isNotEmpty) 'name': name})
        as Map<String, dynamic>;
    return (deviceId: (j['device_id'] as num).toInt(), token: j['token'] as String);
  }

  Future<void> unregister() => _send('DELETE', '/v1/device');

  /// This phone as the server sees it: its name, and the invite it joined with (label and how full it is).
  Future<DeviceInfo> device() async => DeviceInfo(await _send('GET', '/v1/device') as Map<String, dynamic>);

  Future<void> rename(String name) => _send('PATCH', '/v1/device', body: {'name': name});

  Future<void> setPushToken(String? pushToken) => _send('PATCH', '/v1/device', body: {'push_token': pushToken});

  /// Sends this phone a test alert, now or after [delay] seconds (time to close the app and see a real notification).
  Future<void> testPush({int delay = 0}) => _send('POST', '/v1/device/test_push', body: {if (delay > 0) 'delay': delay});

  /// The Firebase web settings and web push key this server's alerts use. Public; 404 if web push isn't set up.
  Future<({Map<String, dynamic> web, String vapidKey})> pushConfig() async {
    final j = await _send('GET', '/v1/push/config') as Map<String, dynamic>;
    return (web: j['web'] as Map<String, dynamic>, vapidKey: j['vapid_key'] as String);
  }

  Future<List<Map<String, dynamic>>> places() async =>
      (await _send('GET', '/v1/places') as List).cast<Map<String, dynamic>>();

  Future<Map<String, dynamic>> createPlace(Map<String, Object?> place) async =>
      await _send('POST', '/v1/places', body: place) as Map<String, dynamic>;

  Future<void> updatePlace(int id, Map<String, Object?> changes) => _send('PATCH', '/v1/places/$id', body: changes);

  Future<void> deletePlace(int id) => _send('DELETE', '/v1/places/$id');

  Future<WeatherReport> weather(double lat, double lon) async =>
      WeatherReport(await _send('GET', '/v1/weather', query: {'lat': '$lat', 'lon': '$lon'}) as Map<String, dynamic>);

  Future<Radar> radar() async => Radar.fromJson(await _send('GET', '/v1/radar') as Map<String, dynamic>);

  /// Finds places by name or ZIP code. Only call this when someone presses Search: the map service behind it
  /// doesn't allow search-as-you-type.
  Future<List<PlaceMatch>> geocode(String query) async {
    final j = await _send('GET', '/v1/geocode', query: {'q': query}) as Map<String, dynamic>;
    return (j['results'] as List).cast<Map<String, dynamic>>().map(PlaceMatch.new).toList();
  }

  Future<List<RiverGauge>> rivers(double lat, double lon) async {
    final j = await _send('GET', '/v1/rivers', query: {'lat': '$lat', 'lon': '$lon'}) as Map<String, dynamic>;
    return (j['gauges'] as List).cast<Map<String, dynamic>>().map(RiverGauge.new).toList();
  }

  Future<Object?> _send(String method, String path, {Map<String, Object?>? body, Map<String, String>? query}) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final request = http.Request(method, uri)
      ..headers['Accept'] = 'application/json'
      ..headers.addAll({if (token != null) 'Authorization': 'Bearer $token'});
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await http.Response.fromStream(await _http.send(request).timeout(timeout));
    } on TimeoutException {
      throw ApiException('$_host didn\'t answer in time', reachable: false);
    } catch (_) {
      throw ApiException('Couldn\'t reach $_host', reachable: false);
    }

    final code = response.statusCode;
    Object? decoded;
    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        // A proxy page or something else that isn't ours.
        throw ApiException('$_host sent something that isn\'t from a weather server', status: code, reachable: code < 500);
      }
    }
    if (code >= 200 && code < 300) return decoded;

    final message = decoded is Map && decoded['error'] is String ? decoded['error'] as String : '$_host answered $code';
    // 502-504 come from a proxy (Caddy, Cloudflare) whose weather server behind it is down: try elsewhere.
    throw ApiException(message, status: code, reachable: code < 502 || code > 504);
  }

  String get _host => Uri.parse(baseUrl).host;
}
