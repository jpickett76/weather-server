import 'package:flutter_test/flutter_test.dart';
import 'package:weather/api/models.dart';
import 'package:weather/ui/forecast_widgets.dart';
import 'package:weather/ui/places_screen.dart';

DayForecast period(String name, int temp, {required bool day, int rain = 0}) =>
    DayForecast({'name': name, 'temperature': temp, 'daytime': day, 'precip_chance': rain, 'conditions': 'Sunny'});

void main() {
  test('pairs each day with the night after it', () {
    final days = DaySummary.fromPeriods([
      period('Today', 50, day: true, rain: 10),
      period('Tonight', 30, day: false, rain: 40),
      period('Wednesday', 55, day: true),
      period('Wednesday Night', 33, day: false),
    ]);
    expect(days.map((d) => [d.name, d.high, d.low, d.precipChance]), [
      ['Today', 50, 30, 40],
      ['Wednesday', 55, 33, 0],
    ]);
  });

  test('an evening forecast that starts with "Tonight" gets a low-only card first', () {
    final days = DaySummary.fromPeriods([
      period('Tonight', 28, day: false),
      period('Thursday', 45, day: true),
      period('Thursday Night', 25, day: false),
      period('Friday', 47, day: true), // last period has no night after it
    ]);
    expect(days.map((d) => [d.name, d.high, d.low]), [
      ['Tonight', null, 28],
      ['Thursday', 45, 25],
      ['Friday', 47, null],
    ]);
  });

  test('reads the sky from NWS wording', () {
    expect(skyOf('Chance Showers And Thunderstorms'), Sky.storm);
    expect(skyOf('Light Snow Likely'), Sky.snow);
    expect(skyOf('Freezing Drizzle'), Sky.snow);
    expect(skyOf('Rain'), Sky.rain);
    expect(skyOf('Partly Cloudy'), Sky.partly);
    expect(skyOf('Mostly Cloudy'), Sky.mostlyCloudy);
    expect(skyOf('Mostly Sunny'), Sky.mostlySunny);
    expect(skyOf('A Few Clouds'), Sky.mostlySunny);
    expect(skyOf('Partly Sunny'), Sky.partly);
    expect(skyOf('Cloudy'), Sky.cloudy);
    expect(skyOf('Overcast'), Sky.cloudy);
    expect(skyOf('Patchy Fog'), Sky.fog);
    expect(skyOf('Sunny'), Sky.clear);
  });

  test('reads positions pasted from Google Maps', () {
    expect(parseCoordinates('39.7456, -97.0892'), (39.7456, -97.0892));
    expect(parseCoordinates('39.7 -97.1'), (39.7, -97.1));
    expect(parseCoordinates('Linn, KS'), isNull);
    expect(parseCoordinates('95, 10'), isNull);
  });

  test('reads both kinds of radar frame: NOAA MRMS (WMS) and tile templates', () {
    final r = Radar.fromJson({
      'past': [
        {'time': '2026-12-30T23:51:48.000Z', 'wms': {'url': 'https://noaa.example/ows', 'layers': 'conus_bref_qcd', 'time': '2026-12-30T23:51:48.000Z'}},
      ],
      'future': [
        {'time': '2026-12-31T00:00:00.000Z', 'tiles': 'https://iem.example/{z}/{x}/{y}.png'},
      ],
      'credit': 'Radar: NOAA MRMS',
    });
    expect(r.frames.first.isWms, isTrue);
    expect(r.frames.first.wmsTime, '2026-12-30T23:51:48.000Z');
    expect(r.frames.first.future, isFalse);
    expect(r.frames.last.isWms, isFalse);
    expect(r.frames.last.future, isTrue);
    expect(r.frames.map((f) => f.key).toSet().length, 2);
  });

  test('reads the 6-14 day outlook, including "equal chances"', () {
    final report = WeatherReport({
      'outlook': [
        {
          'period': '6-10 days', 'start': '2027-01-05', 'end': '2027-01-09',
          'temperature': {'category': 'Above', 'summary': 'Warmer than normal', 'probability': 70},
          'precipitation': {'category': 'EC', 'summary': 'Equal chances', 'probability': null},
        }
      ],
    });
    final o = report.outlook.single;
    expect(o.start, DateTime(2027, 1, 5));
    expect(o.temperature.summary, 'Warmer than normal');
    expect(o.temperature.probability, 70);
    expect(o.precipitation.category, 'EC');
    expect(o.precipitation.probability, isNull);
    expect(WeatherReport({}).outlook, isEmpty);
  });

  test('each day card knows its date', () {
    final days = DaySummary.fromPeriods([
      DayForecast({'name': 'Thursday', 'start': '2027-01-01T06:00:00-06:00', 'daytime': true, 'temperature': 40, 'conditions': 'Sunny'}),
    ]);
    expect(days.single.date!.toUtc(), DateTime.utc(2027, 1, 1, 12));
  });

  test('reads storm risk, hurricanes, air quality and river flood stages', () {
    final r = WeatherReport({
      'storm_outlook': [
        {'day': 1, 'code': 'SLGT', 'level': 3, 'name': 'Slight risk', 'meaning': 'Scattered severe storms possible'},
        {'day': 2, 'code': 'NONE', 'level': 0, 'name': 'No thunderstorms expected'},
      ],
      'tropical': [
        {'name': 'Ana', 'kind': 'Hurricane', 'category': 3, 'wind_mph': 115, 'distance_miles': 740},
        {'name': 'Bob', 'kind': 'Tropical storm', 'wind_mph': 50},
      ],
      'air_quality': {
        'area': 'Beatrice, NE', 'distance_miles': 44, 'forecast_area': 'Lincoln, NE',
        'current': {'aqi': 62, 'level': 2, 'category': 'Moderate', 'pollutant': 'Fine particles (smoke, haze)'},
        'forecast': [{'date': '2026-12-31', 'level': 3, 'category': 'Unhealthy for sensitive groups', 'action_day': true}],
      },
    });
    expect(r.stormOutlook.map((d) => d.severe), [true, false]);
    expect(r.tropical.map((s) => s.title), ['Category 3 hurricane Ana', 'Tropical storm Bob']);
    expect(r.airQuality!.current!.aqi, 62);
    expect(r.airQuality!.forecastArea, 'Lincoln, NE');
    expect(r.airQuality!.distanceMiles, 44);
    expect(r.airQuality!.forecast.single.actionDay, isTrue);
    expect(WeatherReport({}).airQuality, isNull);

    final g = RiverGauge({
      'name': 'Big Blue', 'stage_ft': 22.4, 'status': 'action', 'status_name': 'Near flood stage',
      'forecast': {'stage_ft': 27.0, 'status_name': 'Minor flooding'}, 'flood_stages_ft': {'action': 21, 'minor': 26},
    });
    expect(g.floodStages, {'action': 21.0, 'minor': 26.0});
    expect(g.forecastFt, 27.0);
    expect(g.forecastStatusName, 'Minor flooding');
  });

  test('radar map layers come from the server', () {
    final r = Radar.fromJson({
      'past': [], 'future': [],
      'overlays': [{'id': 'warnings', 'name': 'Warnings and watches', 'on': true, 'url': 'https://noaa.example/WMSServer', 'layers': '1'}],
    });
    expect(r.overlays.single.onByDefault, isTrue);
    expect(r.overlays.single.layers, '1');
  });

  test('the hourly curve can show temperature, feels like, humidity, rain or wind', () {
    final h = HourForecast({'temperature': 30, 'feels_like': 21, 'humidity': 80, 'precip_chance': 40, 'wind': '10 to 15 mph', 'wind_direction': 'NW', 'pressure_inhg': 29.92});
    expect(HourlyMetric.values.map((m) => m.of(h)), [30, 21, 80, 40, 15, 29.92]);
    expect(HourlyMetric.pressure.format(29.9), '29.90');
    expect(HourlyMetric.temperature.format(30), '30°');
    expect(HourForecast({'wind': '5 mph'}).windMph, 5);
    expect(HourForecast({}).windMph, isNull);
    expect(HourlyMetric.humidity.fixedRange, isTrue);
    expect(CurrentConditions({'pressure_trend': 'falling'}).pressureTrend, 'falling');
  });

  test('reads the 16-day pressure forecast', () {
    final r = WeatherReport({
      'pressure': {
        'credit': 'Pressure forecast: NOAA GFS model via Open-Meteo.com',
        'hours': [
          {'time': '2026-12-31T05:00:00Z', 'inhg': 30.06},
          {'time': '2026-12-31T06:00:00Z', 'inhg': 30.03},
          {'time': 'not a time', 'inhg': 1},
        ],
      },
    });
    expect(r.pressureHours.map((h) => h.$2), [30.06, 30.03]);
    expect(r.pressureCredit, contains('Open-Meteo'));
    expect(WeatherReport({}).pressureHours, isEmpty);
  });

  test('uses the base map the server chooses, with OpenStreetMap as the fallback', () {
    final carto = Radar.fromJson({
      'past': [], 'future': [],
      'basemap': {
        'provider': 'carto', 'subdomains': ['a', 'b'], 'credit': '© OpenStreetMap contributors © CARTO',
        'light': {'base': 'https://{s}.carto.example/light_nolabels/{z}/{x}/{y}.png?key=k', 'labels': 'https://{s}.carto.example/light_only_labels/{z}/{x}/{y}.png?key=k'},
        'dark': {'base': 'https://{s}.carto.example/dark_nolabels/{z}/{x}/{y}.png?key=k', 'labels': null},
      },
    }).basemap;
    expect(carto.base(false), contains('light_nolabels'));
    expect(carto.base(true), contains('dark_nolabels'));
    expect(carto.labels(false), contains('only_labels'));
    expect(carto.labels(true), isNull);
    expect(carto.subdomains, ['a', 'b']);
    final none = Radar.fromJson({'past': [], 'future': []}).basemap;
    expect(none.base(false), contains('openstreetmap'));
    expect(none.labels(false), isNull);
  });
}
