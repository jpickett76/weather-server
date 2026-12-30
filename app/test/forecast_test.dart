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
}
