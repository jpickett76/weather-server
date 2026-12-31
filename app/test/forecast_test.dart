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
    expect(skyOf('Mostly Cloudy'), Sky.cloudy);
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
}
