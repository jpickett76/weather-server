import 'package:flutter_test/flutter_test.dart';
import 'package:weather/astro.dart';

void expectNear(DateTime? actual, DateTime expected, {int minutes = 3}) {
  expect(actual, isNotNull);
  expect(actual!.difference(expected).inMinutes.abs(), lessThanOrEqualTo(minutes), reason: '$actual vs $expected');
}

void main() {
  // Published times from the US Naval Observatory / NOAA solar calculator.
  test('sunrise and sunset in Washington, DC on the longest day', () {
    final t = sunTimes(DateTime(2026, 6, 21), 38.8951, -77.0364);
    expectNear(t.rise, DateTime.utc(2026, 6, 21, 9, 43)); // 5:43 am EDT
    expectNear(t.set, DateTime.utc(2026, 6, 22, 0, 37)); // 8:37 pm EDT
  });

  // US Naval Observatory, Kansas City, 1 January 2027: rise 7:38 am, set 5:06 pm CST.
  test('sunrise and sunset in Kansas City at New Year', () {
    final t = sunTimes(DateTime(2027, 1, 1), 39.0997, -94.5786);
    expectNear(t.rise, DateTime.utc(2027, 1, 1, 13, 38));
    expectNear(t.set, DateTime.utc(2027, 1, 1, 23, 6));
    expect(t.daylight!.inHours, 9);
  });

  test('no sunrise in Utqiagvik, Alaska in midwinter', () {
    final t = sunTimes(DateTime(2026, 12, 21), 71.29, -156.79);
    expect(t.rise, isNull);
    expect(t.set, isNull);
  });

  test('moon phases line up with known full and new moons', () {
    final full = MoonPhase.at(DateTime.utc(2024, 1, 25, 17, 54)); // a full moon
    expect(full.name, 'Full moon');
    expect(full.illumination, greaterThan(0.99));
    final newMoon = MoonPhase.at(DateTime.utc(2024, 2, 9, 22, 59)); // a new moon
    expect(newMoon.name, 'New moon');
    expect(newMoon.illumination, lessThan(0.01));
    expect(MoonPhase.at(DateTime.utc(2024, 2, 1)).waxing, isFalse); // waning between them
  });

  test('finds the next full moon', () {
    final next = MoonPhase.nextFull(DateTime.utc(2024, 1, 20));
    expectNear(next, DateTime.utc(2024, 1, 25, 17, 54), minutes: 18 * 60); // average month, so within a day
  });
}
