import 'dart:math' as math;

/// Sunrise, sunset and moon phase, worked out on the phone: no data service needed.
/// Sun: the standard "sunrise equation" (accurate to a minute or two in the US).
/// Moon: days since a known new moon, divided by the average length of a lunar month.

const _rad = math.pi / 180;

double _julian(DateTime utc) => utc.millisecondsSinceEpoch / 86400000.0 + 2440587.5;
DateTime _fromJulian(double j) => DateTime.fromMillisecondsSinceEpoch(((j - 2440587.5) * 86400000).round(), isUtc: true);

class SunTimes {
  SunTimes(this.rise, this.set, this.noon);

  /// null in polar day or night (Alaska in summer or winter).
  final DateTime? rise;
  final DateTime? set;
  final DateTime noon;

  Duration? get daylight => rise == null || set == null ? null : set!.difference(rise!);
}

/// Sunrise and sunset on [day] (its year, month and day) at a place. Times are UTC; show them with toLocal().
SunTimes sunTimes(DateTime day, double lat, double lon) {
  final n = (_julian(DateTime.utc(day.year, day.month, day.day, 12)) - 2451545.0 + 0.0008).roundToDouble();
  final meanNoon = n - lon / 360; // longitude east is positive
  final m = (357.5291 + 0.98560028 * meanNoon) % 360;
  final c = 1.9148 * math.sin(m * _rad) + 0.02 * math.sin(2 * m * _rad) + 0.0003 * math.sin(3 * m * _rad);
  final lambda = (m + c + 180 + 102.9372) % 360;
  final transit = 2451545.0 + meanNoon + 0.0053 * math.sin(m * _rad) - 0.0069 * math.sin(2 * lambda * _rad);
  final sinDec = math.sin(lambda * _rad) * math.sin(23.4397 * _rad);
  final cosDec = math.cos(math.asin(sinDec));
  // -0.833° allows for the sun's size and the air bending its light.
  final cosHour = (math.sin(-0.833 * _rad) - math.sin(lat * _rad) * sinDec) / (math.cos(lat * _rad) * cosDec);
  if (cosHour.abs() > 1) return SunTimes(null, null, _fromJulian(transit));
  final hour = math.acos(cosHour) / _rad;
  return SunTimes(_fromJulian(transit - hour / 360), _fromJulian(transit + hour / 360), _fromJulian(transit));
}

class MoonPhase {
  MoonPhase(this.age);

  static const synodicDays = 29.530588853;
  static final _knownNew = DateTime.utc(2000, 1, 6, 18, 14); // a new moon

  factory MoonPhase.at(DateTime when) {
    final days = when.toUtc().difference(_knownNew).inSeconds / 86400.0;
    return MoonPhase(days % synodicDays);
  }

  /// Days since the last new moon, 0 to 29.5.
  final double age;

  double get fraction => age / synodicDays; // 0 new, 0.5 full
  double get illumination => (1 - math.cos(2 * math.pi * fraction)) / 2;
  bool get waxing => fraction < 0.5;

  String get name {
    final f = fraction;
    if (f < 0.0339 || f > 0.9661) return 'New moon';
    if (f < 0.2161) return 'Waxing crescent';
    if (f < 0.2839) return 'First quarter';
    if (f < 0.4661) return 'Waxing gibbous';
    if (f < 0.5339) return 'Full moon';
    if (f < 0.7161) return 'Waning gibbous';
    if (f < 0.7839) return 'Last quarter';
    return 'Waning crescent';
  }

  /// When the moon is next full, and next new, after [from].
  static DateTime nextFull(DateTime from) => _next(from, 0.5);
  static DateTime nextNew(DateTime from) => _next(from, 0.0);

  static DateTime _next(DateTime from, double target) {
    final now = MoonPhase.at(from).fraction;
    var wait = (target - now) % 1;
    if (wait < 0.01) wait += 1; // it's happening right now; give the next one
    return from.toUtc().add(Duration(seconds: (wait * synodicDays * 86400).round()));
  }
}
