import 'dart:math' as math;

import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import 'format.dart';

/// The kind of sky a forecast describes, which picks the icon, its colour and the "now" panel's background.
enum Sky { clear, partly, cloudy, rain, storm, snow, fog, wind }

Sky skyOf(String conditions) {
  final c = conditions.toLowerCase();
  if (c.contains('thunder')) return Sky.storm;
  if (c.contains('snow') || c.contains('flurr') || c.contains('sleet') || c.contains('ice') || c.contains('freezing')) return Sky.snow;
  if (c.contains('rain') || c.contains('shower') || c.contains('drizzle')) return Sky.rain;
  if (c.contains('fog') || c.contains('haze') || c.contains('smoke') || c.contains('mist')) return Sky.fog;
  if (c.contains('partly') || c.contains('mostly sunny') || c.contains('mostly clear')) return Sky.partly;
  if (c.contains('cloud') || c.contains('overcast')) return Sky.cloudy;
  if (c.contains('wind') || c.contains('breez')) return Sky.wind;
  return Sky.clear;
}

/// A coloured weather icon. Sun and moon are drawn in their own colours; the rest in a colour that suits them.
class WeatherIcon extends StatelessWidget {
  const WeatherIcon(this.conditions, {super.key, this.daytime = true, this.size = 28, this.onDark = false});
  final String conditions;
  final bool daytime;
  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    const sun = Color(0xFFFFB300), moon = Color(0xFFB0BEC5), rain = Color(0xFF42A5F5);
    final grey = onDark ? const Color(0xFFECEFF1) : const Color(0xFF78909C);
    final (IconData icon, Color color) = switch (skyOf(conditions)) {
      Sky.clear => daytime ? (Icons.wb_sunny, sun) : (Icons.nightlight_round, moon),
      Sky.partly => daytime ? (Icons.wb_cloudy, sun) : (Icons.nights_stay, moon),
      Sky.cloudy => (Icons.cloud, grey),
      Sky.rain => (Icons.water_drop, rain),
      Sky.storm => (Icons.thunderstorm, const Color(0xFF7E57C2)),
      Sky.snow => (Icons.ac_unit, const Color(0xFF81D4FA)),
      Sky.fog => (Icons.foggy, grey),
      Sky.wind => (Icons.air, grey),
    };
    return Icon(icon, color: color, size: size);
  }
}

/// Background for the "now" panel, chosen from the sky and time of day.
List<Color> skyGradient(String conditions, bool daytime) {
  if (!daytime) return const [Color(0xFF0D1B3E), Color(0xFF283E6E)];
  return switch (skyOf(conditions)) {
    Sky.clear => const [Color(0xFF1E88E5), Color(0xFF64B5F6)],
    Sky.partly => const [Color(0xFF3F7CC2), Color(0xFF90A4AE)],
    Sky.cloudy || Sky.fog || Sky.wind => const [Color(0xFF546E7A), Color(0xFF90A4AE)],
    Sky.rain => const [Color(0xFF37474F), Color(0xFF607D8B)],
    Sky.storm => const [Color(0xFF311B92), Color(0xFF455A64)],
    Sky.snow => const [Color(0xFF5C7A99), Color(0xFFB0C4DE)],
  };
}

class NowPanel extends StatelessWidget {
  const NowPanel({super.key, required this.city, required this.now, required this.today, this.daytime = true});
  final String city;
  final CurrentConditions now;
  final DaySummary? today;
  final bool daytime;

  @override
  Widget build(BuildContext context) {
    const white = Colors.white;
    final dim = white.withValues(alpha: 0.85);
    final text = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: skyGradient(now.conditions, daytime)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(city, style: text.titleMedium?.copyWith(color: white)),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(deg(now.temperature), style: text.displayLarge?.copyWith(color: white, fontWeight: FontWeight.w300, height: 1.1)),
              Text(now.conditions, style: text.titleLarge?.copyWith(color: white)),
              if (today != null && (today!.high != null || today!.low != null))
                Text([if (today!.high != null) 'High ${deg(today!.high)}', if (today!.low != null) 'Low ${deg(today!.low)}'].join(' · '),
                    style: text.bodyLarge?.copyWith(color: dim)),
              if (now.feelsLike != null && now.feelsLike != now.temperature)
                Text('Feels like ${deg(now.feelsLike)}', style: text.bodyLarge?.copyWith(color: dim)),
            ]),
          ),
          WeatherIcon(now.conditions, daytime: daytime, size: 88, onDark: true),
        ]),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            if (now.windMph != null)
              _Fact(Icons.air, 'Wind', '${compass(now.windDirection)} ${now.windMph} mph${now.gustMph != null ? '\ngusts ${now.gustMph}' : ''}'),
            if (now.humidity != null) _Fact(Icons.water_drop_outlined, 'Humidity', '${now.humidity}%'),
            if (today != null && today!.precipChance > 0) _Fact(Icons.umbrella, 'Rain chance', '${today!.precipChance}%'),
            if (now.pressure != null)
              _Fact(Icons.speed, 'Pressure', '${now.pressure} in${switch (now.pressureTrend) {
                'rising' => ' ↑\nrising',
                'falling' => ' ↓\nfalling',
                'steady' => '\nsteady',
                _ => '',
              }}'),
            if (now.visibility != null) _Fact(Icons.visibility_outlined, 'Visibility', '${now.visibility} mi'),
          ]),
        ),
        const SizedBox(height: 8),
        Text('${now.stationName} · ${ago(now.observedAt)}', style: text.bodySmall?.copyWith(color: dim)),
      ]),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.label, this.value);
  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: 6),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
            Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ]),
        ]),
      );
}

/// The next 24 hours, swiped sideways: time, icon, a temperature curve, and chance of rain.
/// What the hourly curve shows.
enum HourlyMetric {
  temperature('Temperature', '°'),
  feelsLike('Feels like', '°'),
  humidity('Humidity', '%', fixedRange: true),
  rain('Rain chance', '%', fixedRange: true),
  wind('Wind', ''),
  pressure('Pressure', '', decimals: 2);

  const HourlyMetric(this.label, this.suffix, {this.fixedRange = false, this.decimals = 0});
  final String label, suffix;
  final bool fixedRange; // percentages are drawn on a 0-100 scale so 40% always looks like 40%
  final int decimals;

  num? of(HourForecast h) => switch (this) {
        temperature => h.temperature,
        feelsLike => h.feelsLike ?? h.temperature,
        humidity => h.humidity,
        rain => h.precipChance,
        wind => h.windMph,
        pressure => h.pressure,
      };

  String format(num v) => '${v.toStringAsFixed(decimals)}$suffix';
}

class HourlyStrip extends StatelessWidget {
  const HourlyStrip(this.hours, {super.key, this.limit = 24, this.metric = HourlyMetric.temperature});
  final List<HourForecast> hours;
  final int limit;
  final HourlyMetric metric;

  static const slot = 64.0;
  static const curveHeight = 64.0;

  @override
  Widget build(BuildContext context) {
    final list = hours.take(limit).toList();
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: SizedBox(
          width: slot * list.length,
          child: Column(children: [
            Row(children: [
              for (final (i, h) in list.indexed)
                SizedBox(
                  width: slot,
                  child: Column(children: [
                    Text(
                      i == 0 ? 'Now' : (h.time?.hour == 0 ? DateFormat.E().format(h.time!) : hourLabel(h.time)),
                      style: text.bodySmall?.copyWith(fontWeight: i == 0 || h.time?.hour == 0 ? FontWeight.bold : null),
                    ),
                    const SizedBox(height: 6),
                    WeatherIcon(h.conditions, daytime: h.daytime, size: 26),
                  ]),
                ),
            ]),
            SizedBox(
              height: curveHeight + 24,
              width: slot * list.length,
              child: CustomPaint(
                painter: _TempCurve(list.map(metric.of).toList(), slot, metric == HourlyMetric.rain || metric == HourlyMetric.humidity ? const Color(0xFF1E88E5) : colors.primary,
                    colors.onSurface, format: metric.format, fixedRange: metric.fixedRange, every: metric == HourlyMetric.pressure ? 3 : 1),
              ),
            ),
            Row(children: [
              for (final h in list)
                SizedBox(
                  width: slot,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.water_drop, size: 12, color: h.precipChance >= 20 ? const Color(0xFF42A5F5) : colors.outlineVariant),
                    Text('${h.precipChance}%', style: text.bodySmall?.copyWith(color: h.precipChance >= 20 ? const Color(0xFF1E88E5) : colors.outline)),
                  ]),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _TempCurve extends CustomPainter {
  _TempCurve(this.temps, this.slot, this.line, this.label, {required this.format, this.fixedRange = false, this.every = 1});
  final List<num?> temps;
  final double slot;
  final Color line, label;
  final String Function(num) format;
  final bool fixedRange;
  final int every; // label every nth point (long labels like 29.92 would overlap)

  @override
  void paint(Canvas canvas, Size size) {
    final known = temps.whereType<num>();
    if (known.isEmpty) return;
    final lo = fixedRange ? 0.0 : known.reduce(math.min).toDouble(), hi = fixedRange ? 100.0 : known.reduce(math.max).toDouble();
    const top = 20.0, bottom = 6.0;
    // Whole-number values get at least a 1-unit scale; pressure (29.92 in) needs a much finer one.
    final span = math.max(hi - lo, known.every((v) => v is int) ? 1 : 0.05);
    Offset at(int i, num t) => Offset(slot * i + slot / 2, top + (size.height - top - bottom) * (1 - (t - lo) / span));

    final points = [for (final (i, t) in temps.indexed) if (t != null) (i, at(i, t))];
    final path = Path()..moveTo(points.first.$2.dx, points.first.$2.dy);
    for (var k = 1; k < points.length; k++) {
      final a = points[k - 1].$2, b = points[k].$2;
      final mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy); // a smooth curve between hours
    }
    canvas.drawPath(path, Paint()..color = line..strokeWidth = 2.5..style = PaintingStyle.stroke..strokeCap = StrokeCap.round);

    for (final (i, p) in points) {
      canvas.drawCircle(p, 3.5, Paint()..color = line);
      if (i % every != 0) continue;
      final tp = TextPainter(
        text: TextSpan(text: format(temps[i]!), style: TextStyle(color: label, fontSize: 13, fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy - tp.height - 4));
    }
  }

  @override
  bool shouldRepaint(_TempCurve old) => old.temps != temps || old.line != line || old.every != every;
}

/// The coming week as cards you swipe sideways. Tap one for the full forecast text.
class DayStrip extends StatelessWidget {
  const DayStrip(this.days, {super.key, this.outlook = const []});
  final List<DaySummary> days;
  final List<OutlookPeriod> outlook;

  @override
  Widget build(BuildContext context) {
    final known = days.expand((d) => [d.high, d.low]).whereType<int>();
    final (lo, hi) = known.isEmpty ? (0, 1) : (known.reduce(math.min), known.reduce(math.max));
    return SizedBox(
      height: 212,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        itemCount: days.length + outlook.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) => i < days.length ? _DayCard(days[i], lo, hi) : _OutlookCard(outlook[i - days.length]),
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard(this.d, this.weekLow, this.weekHigh);
  final DaySummary d;
  final int weekLow, weekHigh;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final date = d.date;
    // "Wednesday" -> "Wed", but keep "Today", "Tonight" and holiday names as they are.
    final name = d.name.replaceAll(' Night', '');
    final weekday = date == null ? null : DateFormat.EEEE().format(date);
    final short = name == weekday ? DateFormat.E().format(date!) : name;
    return SizedBox(
      width: 116,
      child: Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showModalBottomSheet(
            context: context,
            showDragHandle: true,
            builder: (_) => SafeArea(
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
                Text([d.name, if (date != null) DateFormat.MMMMd().format(date)].join(', '), style: text.titleLarge),
                if (d.day != null) ...[const SizedBox(height: 8), Text(d.day!.details)],
                if (d.night != null) ...[const SizedBox(height: 12), Text(d.night!.name, style: text.titleMedium), Text(d.night!.details)],
              ]),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Text(short, style: text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(date == null ? '' : DateFormat.MMMd().format(date), style: text.bodySmall?.copyWith(color: colors.outline)),
              const SizedBox(height: 6),
              WeatherIcon(d.conditions, daytime: d.daytime, size: 40),
              const SizedBox(height: 6),
              SizedBox(
                height: 34,
                child: Text(d.conditions, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodySmall),
              ),
              const Spacer(),
              Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                if (d.high != null) Text(deg(d.high), style: text.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                if (d.high != null && d.low != null) const SizedBox(width: 6),
                if (d.low != null) Text(deg(d.low), style: text.titleMedium?.copyWith(color: colors.outline)),
              ]),
              const SizedBox(height: 4),
              _RangeBar(d.low ?? d.high, d.high ?? d.low, weekLow, weekHigh),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.water_drop, size: 14, color: d.precipChance >= 20 ? const Color(0xFF42A5F5) : colors.outlineVariant),
                Text(' ${d.precipChance}%', style: text.bodySmall),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Where this day's low-to-high sits within the whole week's range, blue (cold) to orange (warm).
class _RangeBar extends StatelessWidget {
  const _RangeBar(this.low, this.high, this.weekLow, this.weekHigh);
  final int? low, high;
  final int weekLow, weekHigh;

  @override
  Widget build(BuildContext context) {
    if (low == null || high == null) return const SizedBox(height: 6);
    final span = math.max(weekHigh - weekLow, 1);
    final start = (low! - weekLow) / span, end = (high! - weekLow) / span;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      return Container(
        height: 6,
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(3)),
        child: Stack(children: [
          Positioned(
            left: w * start,
            width: math.max(w * (end - start), 6),
            top: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                gradient: const LinearGradient(colors: [Color(0xFF42A5F5), Color(0xFFFFA726)]),
              ),
            ),
          ),
        ]),
      );
    });
  }
}

/// A card for NOAA's 6-10 or 8-14 day outlook, after the daily forecast. It shows odds, not a forecast.
class _OutlookCard extends StatelessWidget {
  const _OutlookCard(this.o);
  final OutlookPeriod o;

  static Color _tempColor(String c) => switch (c) {
        'Above' => const Color(0xFFEF6C00),
        'Below' => const Color(0xFF1E88E5),
        _ => const Color(0xFF90A4AE),
      };

  static Color _rainColor(String c) => switch (c) {
        'Above' => const Color(0xFF1E88E5),
        'Below' => const Color(0xFFA1887F),
        _ => const Color(0xFF90A4AE),
      };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final (start, end) = (o.start, o.end);
    final range = start == null || end == null
        ? ''
        : start.month == end.month
            ? '${DateFormat.MMMd().format(start)}–${end.day}'
            : '${DateFormat.MMMd().format(start)}–${DateFormat.MMMd().format(end)}';
    String odds(OutlookPart p) => p.probability == null ? p.summary : '${p.summary}, ${p.probability}% chance';
    return SizedBox(
      width: 156,
      child: Card(
        margin: EdgeInsets.zero,
        color: colors.surfaceContainerHigh,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showModalBottomSheet(
            context: context,
            showDragHandle: true,
            builder: (_) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$range outlook', style: text.titleLarge),
                  const SizedBox(height: 8),
                  Text('Temperature: ${odds(o.temperature)}.'),
                  Text('Rain and snow: ${odds(o.precipitation)}.'),
                  const SizedBox(height: 12),
                  Text(
                    'This is NOAA\'s Climate Prediction Center ${o.period} outlook. It isn\'t a day-by-day forecast: it gives '
                    'the odds of the period as a whole being warmer or colder, and wetter or drier, than is normal for '
                    'this time of year. "Equal chances" means there\'s no strong signal either way.',
                    style: text.bodySmall,
                  ),
                ]),
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(range, style: text.titleSmall),
              Text('${o.period} outlook', style: text.bodySmall?.copyWith(color: colors.outline)),
              const Spacer(),
              _OddsRow(Icons.thermostat, _tempColor(o.temperature.category), o.temperature),
              const SizedBox(height: 10),
              _OddsRow(Icons.umbrella, _rainColor(o.precipitation.category), o.precipitation),
              const Spacer(),
            ]),
          ),
        ),
      ),
    );
  }
}

class _OddsRow extends StatelessWidget {
  const _OddsRow(this.icon, this.color, this.part);
  final IconData icon;
  final Color color;
  final OutlookPart part;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: color, size: 26),
      const SizedBox(width: 6),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(part.summary, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          if (part.probability != null) Text('${part.probability}% chance', style: text.bodySmall),
        ]),
      ),
    ]);
  }
}
