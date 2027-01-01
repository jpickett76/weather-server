// Plain data read from the weather server's JSON (see the API table in the repository README).

double? _d(Object? v) => v is num ? v.toDouble() : null;
int? _i(Object? v) => v is num ? v.round() : null;
DateTime? _t(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
List<Map<String, dynamic>> _list(Object? v) => v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

class ServerStatus {
  ServerStatus({required this.name, required this.pushEnabled, required this.alertsOk, this.alertsLastCheckedAt});

  factory ServerStatus.fromJson(Map<String, dynamic> j) => ServerStatus(
        name: j['name'] as String? ?? 'Weather Server',
        pushEnabled: j['push_enabled'] == true,
        alertsOk: j['alerts_ok'] == true,
        alertsLastCheckedAt: _t(j['alerts_last_checked_at']),
      );

  final String name;
  final bool pushEnabled;
  final bool alertsOk;
  final DateTime? alertsLastCheckedAt;
}

class WeatherAlert {
  WeatherAlert(this.j);
  final Map<String, dynamic> j;

  String get id => j['id'] as String? ?? '';
  String get event => j['event'] as String? ?? 'Weather alert';
  String get severity => j['severity'] as String? ?? 'Unknown';
  String? get headline => j['headline'] as String?;
  String? get description => j['description'] as String?;
  String? get instruction => j['instruction'] as String?;
  String? get area => j['area'] as String?;
  DateTime? get ends => _t(j['ends']);
  bool get severe => severity == 'Severe' || severity == 'Extreme';
}

class CurrentConditions {
  CurrentConditions(this.j);
  final Map<String, dynamic> j;

  int? get temperature => _i(j['temperature']);
  int? get feelsLike => _i(j['feels_like']);
  String get conditions => j['conditions'] as String? ?? '';
  int? get humidity => _i(j['humidity']);
  int? get windMph => _i(j['wind_mph']);
  int? get gustMph => _i(j['gust_mph']);
  num? get windDirection => j['wind_direction'] as num?;
  double? get pressure => _d(j['pressure_inhg']);
  String? get pressureTrend => j['pressure_trend'] as String?; // rising, falling, steady (over 3 hours)
  double? get visibility => _d(j['visibility_miles']);
  String get stationName => j['station_name'] as String? ?? j['station'] as String? ?? '';
  DateTime? get observedAt => _t(j['observed_at']);
}

class HourForecast {
  HourForecast(this.j);
  final Map<String, dynamic> j;

  DateTime? get time => _t(j['time']);
  int? get temperature => _i(j['temperature']);
  int? get feelsLike => _i(j['feels_like']);
  int get precipChance => _i(j['precip_chance']) ?? 0;
  String get wind => '${j['wind_direction'] ?? ''} ${j['wind'] ?? ''}'.trim();
  int? get gustMph => _i(j['gust_mph']);
  int? get humidity => _i(j['humidity']);
  double? get pressure => _d(j['pressure_inhg']); // inches of mercury, from NOAA's GFS model
  /// NWS writes wind as "10 mph" or "10 to 15 mph"; this is the higher number.
  int? get windMph {
    final numbers = RegExp(r'\d+').allMatches('${j['wind'] ?? ''}').map((m) => int.parse(m[0]!));
    return numbers.isEmpty ? null : numbers.reduce((a, b) => a > b ? a : b);
  }
  String get conditions => j['conditions'] as String? ?? '';
  bool get daytime => j['daytime'] == true;
}

class DayForecast {
  DayForecast(this.j);
  final Map<String, dynamic> j;

  String get name => j['name'] as String? ?? '';
  DateTime? get start => _t(j['start']);
  int? get temperature => _i(j['temperature']);
  int get precipChance => _i(j['precip_chance']) ?? 0;
  String get conditions => j['conditions'] as String? ?? '';
  String get details => j['details'] as String? ?? '';
  bool get daytime => j['daytime'] == true;
}

/// One part of NOAA's 6-10 or 8-14 day outlook: not a forecast, but the chance of being above or below normal.
class OutlookPart {
  OutlookPart(this.j);
  final Map<String, dynamic> j;
  String get category => j['category'] as String? ?? 'EC'; // Above, Below, Normal, or EC (equal chances)
  String get summary => j['summary'] as String? ?? 'Equal chances';
  int? get probability => _i(j['probability']);
}

class OutlookPeriod {
  OutlookPeriod(this.j);
  final Map<String, dynamic> j;
  String get period => j['period'] as String? ?? '';
  DateTime? get start => j['start'] is String ? DateTime.tryParse(j['start'] as String) : null; // a date, not a moment
  DateTime? get end => j['end'] is String ? DateTime.tryParse(j['end'] as String) : null;
  OutlookPart get temperature => OutlookPart(j['temperature'] as Map<String, dynamic>? ?? const {});
  OutlookPart get precipitation => OutlookPart(j['precipitation'] as Map<String, dynamic>? ?? const {});
}

class Amount {
  Amount(this.j);
  final Map<String, dynamic> j;
  DateTime? get start => _t(j['start']);
  DateTime? get end => _t(j['end']);
  double get inches => _d(j['inches']) ?? 0;
}

class WeatherReport {
  WeatherReport(this.j);
  final Map<String, dynamic> j;

  String get city {
    final p = j['place'] as Map<String, dynamic>? ?? const {};
    return [p['city'], p['state']].whereType<String>().join(', ');
  }

  /// null means the server COULDN'T CHECK. An empty list means it checked and found none.
  /// Never show null as "no alerts".
  List<WeatherAlert>? get alerts => j['alerts'] == null ? null : _list(j['alerts']).map(WeatherAlert.new).toList();

  CurrentConditions? get current => j['current'] is Map<String, dynamic> ? CurrentConditions(j['current']) : null;
  List<HourForecast>? get hourly => j['hourly'] == null ? null : _list(j['hourly']).map(HourForecast.new).toList();
  List<DayForecast>? get daily => j['daily'] == null ? null : _list(j['daily']).map(DayForecast.new).toList();

  List<Amount> amounts(String kind) {
    final a = j['amounts'];
    return a is Map<String, dynamic> ? _list(a[kind]).map(Amount.new).toList() : const [];
  }

  /// NOAA's outlooks for after the 7-day forecast. Empty if they couldn't be fetched.
  List<OutlookPeriod> get outlook => _list(j['outlook']).map(OutlookPeriod.new).toList();

  /// Storm Prediction Center severe storm risk for today and the next two days.
  List<StormRisk> get stormOutlook => _list(j['storm_outlook']).map(StormRisk.new).toList();

  /// Active hurricanes and tropical storms anywhere, nearest first.
  List<TropicalStorm> get tropical => _list(j['tropical']).map(TropicalStorm.new).toList();

  /// null when the server has no AirNow key (or AirNow didn't answer: see errors['air_quality']).
  AirQualityReport? get airQuality => j['air_quality'] is Map<String, dynamic> ? AirQualityReport(j['air_quality']) : null;

  /// Hourly sea-level pressure for about 16 days (NOAA GFS via Open-Meteo). Empty if it couldn't be fetched.
  List<(DateTime, double)> get pressureHours => [
        for (final h in _list((j['pressure'] as Map<String, dynamic>?)?['hours']))
          if (_t(h['time']) != null && _d(h['inhg']) != null) (_t(h['time'])!, _d(h['inhg'])!),
      ];
  String get pressureCredit => (j['pressure'] as Map<String, dynamic>?)?['credit'] as String? ?? '';

  bool get stale => j['stale'] == true;
  Map<String, String> get errors =>
      (j['errors'] as Map<String, dynamic>? ?? const {}).map((k, v) => MapEntry(k, v.toString()));
}

/// One radar picture in time. Either a tile address template ({z}/{x}/{y}), or a WMS map service with a time,
/// which NOAA's MRMS radar uses and which stays sharp however far you zoom in.
class RadarFrame {
  RadarFrame(this.time, {this.tiles, this.wmsUrl, this.wmsLayers, this.wmsTime, this.typeUrl, this.typeLayers, required this.future});
  final DateTime time;
  final String? tiles;
  final String? wmsUrl;
  final String? wmsLayers;
  final String? wmsTime;
  final String? typeUrl; // NOAA's precipitation type (rain, snow, hail) for the same moment, when available
  final String? typeLayers;
  final bool future;

  bool get isWms => wmsUrl != null;
  String get key => tiles ?? '$wmsUrl@$wmsTime';
}

class Radar {
  Radar(this.frames, this.credit, this.futureError, [this.overlays = const [], this.basemap = Basemap.fallback, this.clouds]);

  factory Radar.fromJson(Map<String, dynamic> j) {
    RadarFrame frame(Map<String, dynamic> f, bool future) {
      final wms = f['wms'] as Map<String, dynamic>?;
      final type = f['type_wms'] as Map<String, dynamic>?;
      return RadarFrame(_t(f['time']) ?? DateTime.now(),
          tiles: f['tiles'] as String?,
          wmsUrl: wms?['url'] as String?,
          wmsLayers: wms?['layers'] as String?,
          wmsTime: wms?['time'] as String?,
          typeUrl: type?['url'] as String?,
          typeLayers: type?['layers'] as String?,
          future: future);
    }
    return Radar(
      [..._list(j['past']).map((f) => frame(f, false)), ..._list(j['future']).map((f) => frame(f, true))],
      j['credit'] as String? ?? '',
      j['future_error'] as String?,
      _list(j['overlays']).map(MapOverlay.new).toList(),
      j['basemap'] is Map<String, dynamic> ? Basemap(j['basemap'] as Map<String, dynamic>) : Basemap.fallback,
      j['clouds'] is Map<String, dynamic> && (j['clouds'] as Map)['infrared'] is String
          ? SatelliteClouds(j['clouds'] as Map<String, dynamic>)
          : null,
    );
  }

  final List<RadarFrame> frames;
  final String credit;
  final String? futureError;
  final List<MapOverlay> overlays;
  final Basemap basemap;
  final SatelliteClouds? clouds; // null from servers that don't offer them
}

/// The latest GOES-East satellite pictures, as tile templates, for drawing clouds under the radar.
class SatelliteClouds {
  const SatelliteClouds(this.j);
  final Map<String, dynamic> j;
  String get infrared => j['infrared'] as String;
  String? get visible => j['visible'] as String?;
  int get maxNativeZoom => (j['max_native_zoom'] as num?)?.toInt() ?? 8;
}

class RiverGauge {
  RiverGauge(this.j);
  final Map<String, dynamic> j;
  String get name => j['name'] as String? ?? '';
  double get miles => _d(j['distance_miles']) ?? 0;
  double? get stageFt => _d(j['stage_ft']);
  DateTime? get observedAt => _t(j['observed_at']);
  String get status => j['status'] as String? ?? 'no_flooding'; // no_flooding, action, minor, moderate, major
  String get statusName => j['status_name'] as String? ?? 'Normal';
  double? get forecastFt => _d((j['forecast'] as Map<String, dynamic>?)?['stage_ft']);
  String? get forecastStatusName => (j['forecast'] as Map<String, dynamic>?)?['status_name'] as String?;
  DateTime? get forecastAt => _t((j['forecast'] as Map<String, dynamic>?)?['at']);
  /// Levels at which this river floods: action, minor, moderate, major (some may be missing).
  Map<String, double> get floodStages =>
      (j['flood_stages_ft'] as Map<String, dynamic>? ?? const {}).map((k, v) => MapEntry(k, (v as num).toDouble()));
  String? get url => j['url'] as String?;
}

/// A place found by name ("Linn, KS") through the server's place search.
class PlaceMatch {
  PlaceMatch(this.j);
  final Map<String, dynamic> j;
  String get name => j['name'] as String? ?? '';
  String? get detail => j['detail'] as String?;
  double get lat => _d(j['lat']) ?? 0;
  double get lon => _d(j['lon']) ?? 0;
}

/// One card in the 7-day strip: a day's high with the night that follows it.
class DaySummary {
  DaySummary({required this.name, this.day, this.night});

  final String name;
  final DayForecast? day;
  final DayForecast? night;

  DateTime? get date => (day ?? night)?.start;

  int? get high => day?.temperature;
  int? get low => night?.temperature;
  String get conditions => (day ?? night)!.conditions;
  bool get daytime => day != null;
  int get precipChance => [day?.precipChance ?? 0, night?.precipChance ?? 0].reduce((a, b) => a > b ? a : b);

  /// NWS gives alternating day and night periods, and may start with "Tonight". Pair each day with the night after it.
  static List<DaySummary> fromPeriods(List<DayForecast> periods) {
    final out = <DaySummary>[];
    for (var i = 0; i < periods.length; i++) {
      final p = periods[i];
      if (p.daytime) {
        final next = i + 1 < periods.length && !periods[i + 1].daytime ? periods[i + 1] : null;
        out.add(DaySummary(name: p.name, day: p, night: next));
        if (next != null) i++;
      } else {
        out.add(DaySummary(name: p.name, night: p));
      }
    }
    return out;
  }
}

class StormRisk {
  StormRisk(this.j);
  final Map<String, dynamic> j;
  int get day => _i(j['day']) ?? 1;
  String get code => j['code'] as String? ?? 'NONE'; // NONE TSTM MRGL SLGT ENH MDT HIGH
  int get level => _i(j['level']) ?? 0; // 0-6, same order
  String get name => j['name'] as String? ?? '';
  String? get meaning => j['meaning'] as String?;
  bool get severe => level >= 2; // Marginal or worse
}

class TropicalStorm {
  TropicalStorm(this.j);
  final Map<String, dynamic> j;
  String get name => j['name'] as String? ?? '';
  String get kind => j['kind'] as String? ?? 'Tropical storm';
  int? get category => _i(j['category']);
  int? get windMph => _i(j['wind_mph']);
  String? get moving => j['moving'] as String?;
  int? get distanceMiles => _i(j['distance_miles']);
  String? get advisoryUrl => j['advisory_url'] as String?;
  String get title => category != null ? 'Category $category hurricane $name' : '$kind $name';
}

class AirReading {
  AirReading(this.j);
  final Map<String, dynamic> j;
  int? get aqi => _i(j['aqi']);
  int get level => _i(j['level']) ?? 0; // 1 Good ... 6 Hazardous
  String get category => j['category'] as String? ?? '';
  String get pollutant => j['pollutant'] as String? ?? '';
  DateTime? get date => j['date'] is String ? DateTime.tryParse(j['date'] as String) : null;
  bool get actionDay => j['action_day'] == true;
  String? get discussion => j['discussion'] as String?;
}

class AirQualityReport {
  AirQualityReport(this.j);
  final Map<String, dynamic> j;
  String? get area => j['area'] as String?;
  int? get distanceMiles => _i(j['distance_miles']);
  /// Set when the forecast is for a different (bigger) area than the nearest monitor.
  String? get forecastArea => j['forecast_area'] as String?;
  int? get forecastDistanceMiles => _i(j['forecast_distance_miles']);
  AirReading? get current => j['current'] is Map<String, dynamic> ? AirReading(j['current']) : null;
  List<AirReading> get pollutants => _list(j['pollutants']).map(AirReading.new).toList();
  List<AirReading> get forecast => _list(j['forecast']).map(AirReading.new).toList();
}

/// A map layer that can be switched on over the radar (warnings, storm risk, hurricanes). All are WMS services.
class MapOverlay {
  MapOverlay(this.j);
  final Map<String, dynamic> j;
  String get id => j['id'] as String? ?? '';
  String get name => j['name'] as String? ?? '';
  bool get onByDefault => j['on'] == true;
  String get url => j['url'] as String? ?? '';
  String get layers => j['layers'] as String? ?? '';
}

/// The map under the radar, chosen by the server: CARTO's muted maps when it has a key, OpenStreetMap otherwise.
class Basemap {
  const Basemap(this.j);
  final Map<String, dynamic> j;

  static const fallback = Basemap({
    'provider': 'openstreetmap',
    'subdomains': <String>[],
    'light': {'base': 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'},
    'dark': {'base': 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'},
    'credit': '© OpenStreetMap contributors',
  });

  Map<String, dynamic> _style(bool dark) => (j[dark ? 'dark' : 'light'] as Map<String, dynamic>?) ?? const {};
  String base(bool dark) => _style(dark)['base'] as String? ?? 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  /// Place names drawn above the radar; null when the base map already has them.
  String? labels(bool dark) => _style(dark)['labels'] as String?;
  List<String> get subdomains => (j['subdomains'] as List? ?? const []).cast<String>();
  String get credit => j['credit'] as String? ?? '© OpenStreetMap contributors';
}

/// This phone's record on one server.
class DeviceInfo {
  DeviceInfo(this.j);
  final Map<String, dynamic> j;
  String? get name => (j['name'] as String?)?.trim().isEmpty ?? true ? null : j['name'] as String;
  Map<String, dynamic>? get _invite => j['invite'] as Map<String, dynamic>?;
  String? get inviteLabel => _invite?['label'] as String?;
  int? get inviteUsed => _i(_invite?['used']);
  int? get inviteMax => _i(_invite?['max']);
  bool get hasInvite => _invite != null;
}
