import 'dart:math' as math;

import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../astro.dart';
import 'format.dart';

// Official colour scales, so they match what people see on TV and on weather.gov.
const _spcColors = [Color(0xFF9E9E9E), Color(0xFF8BC88B), Color(0xFF4CAF50), Color(0xFFF2D024), Color(0xFFFF9800), Color(0xFFE53935), Color(0xFFD252D2)];
const _aqiColors = [Color(0xFF9E9E9E), Color(0xFF00C853), Color(0xFFFDD835), Color(0xFFFF7E00), Color(0xFFFF0000), Color(0xFF8F3F97), Color(0xFF7E0023)];
const _riverColors = {
  'no_flooding': Color(0xFF43A047), 'action': Color(0xFFFDD835), 'minor': Color(0xFFFF9800),
  'moderate': Color(0xFFE53935), 'major': Color(0xFF8E24AA),
};

class _CardTitle extends StatelessWidget {
  const _CardTitle(this.icon, this.text, {this.trailing});
  final IconData icon;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Row(children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
          ?trailing,
        ]),
      );
}

/// Today's and the next two days' severe storm risk from the Storm Prediction Center.
class StormRiskCard extends StatelessWidget {
  const StormRiskCard(this.days, {super.key});
  final List<StormRisk> days;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final worst = days.fold<StormRisk?>(null, (w, d) => w == null || d.level > w.level ? d : w);
    final labels = ['Today', 'Tomorrow', DateFormat.EEEE().format(DateTime.now().add(const Duration(days: 2)))];
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _CardTitle(Icons.thunderstorm_outlined, 'Severe storm risk'),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(children: [
            for (final d in days)
              Expanded(
                child: Container(
                  margin: const EdgeInsets.all(4),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                  decoration: BoxDecoration(
                    color: _spcColors[d.level.clamp(0, 6)].withValues(alpha: d.level == 0 ? 0.15 : 0.9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(children: [
                    Text(d.day <= 3 ? labels[d.day - 1] : 'Day ${d.day}', style: text.labelMedium?.copyWith(color: d.level >= 2 ? Colors.black : null)),
                    const SizedBox(height: 2),
                    Text(d.level < 2 ? 'None' : d.name.replaceAll(' risk', ''),
                        style: text.titleSmall?.copyWith(fontWeight: FontWeight.bold, color: d.level >= 2 ? Colors.black : null)),
                  ]),
                ),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Text(
            worst == null || !worst.severe
                ? 'No severe thunderstorms expected in the next three days.'
                : '${worst.name}: ${worst.meaning?.toLowerCase() ?? 'severe storms possible'}. From NOAA\'s Storm Prediction Center.',
            style: text.bodySmall,
          ),
        ),
      ]),
    );
  }
}

/// Active hurricanes and tropical storms. Only shown when there are some.
class TropicalCard extends StatelessWidget {
  const TropicalCard(this.storms, {super.key});
  final List<TropicalStorm> storms;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _CardTitle(Icons.cyclone, storms.length == 1 ? 'Active tropical storm' : '${storms.length} active tropical storms'),
        for (final s in storms)
          ListTile(
            leading: Icon(Icons.cyclone, color: s.category != null ? const Color(0xFFE53935) : const Color(0xFFFF9800)),
            title: Text(s.title),
            subtitle: Text([
              if (s.windMph != null) '${s.windMph} mph winds',
              if (s.moving != null) 'moving ${s.moving}',
              if (s.distanceMiles != null) '${NumberFormat.decimalPattern().format(s.distanceMiles)} miles away',
            ].join(' · ')),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text('Turn on "Hurricanes" on the Radar tab to see forecast cones. From the National Hurricane Center.',
              style: Theme.of(context).textTheme.bodySmall),
        ),
      ]),
    );
  }
}

/// Air quality now and for the next days, from the EPA's AirNow.
class AirQualityCard extends StatelessWidget {
  const AirQualityCard(this.air, {super.key});
  final AirQualityReport air;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = air.current;
    final action = air.forecast.where((f) => f.actionDay).firstOrNull;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _CardTitle(Icons.air, 'Air quality', trailing: air.area == null ? null : Text(air.area!, style: text.bodySmall)),
        if (now == null)
          const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 12), child: Text('No air quality monitor reported nearby in the last hour.'))
        else
          ListTile(
            leading: _AqiBadge(now),
            title: Text(now.category, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Mostly ${now.pollutant.toLowerCase()}'),
          ),
        if (air.forecast.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final f in air.forecast)
                Chip(
                  avatar: CircleAvatar(backgroundColor: _aqiColors[f.level.clamp(0, 6)]),
                  label: Text('${f.date == null ? '' : DateFormat.E().format(f.date!)}: ${f.category}'),
                ),
            ]),
          ),
        if (action != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Air quality alert day${action.discussion != null ? ': ${action.discussion}' : ''}',
                style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text('From the EPA\'s AirNow.', style: text.bodySmall),
        ),
      ]),
    );
  }
}

class _AqiBadge extends StatelessWidget {
  const _AqiBadge(this.r);
  final AirReading r;

  @override
  Widget build(BuildContext context) {
    final color = _aqiColors[r.level.clamp(0, 6)];
    return Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Text(r.aqi?.toString() ?? '?',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: r.level == 2 ? Colors.black : Colors.white)),
    );
  }
}

/// Sunrise, sunset, daylight and the moon, worked out on the phone.
class SunMoonCard extends StatelessWidget {
  const SunMoonCard({super.key, required this.lat, required this.lon});
  final double lat, lon;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    final today = sunTimes(now, lat, lon);
    final tomorrow = sunTimes(now.add(const Duration(days: 1)), lat, lon);
    final moon = MoonPhase.at(now);
    final daylight = today.daylight;
    final change = daylight != null && tomorrow.daylight != null ? tomorrow.daylight!.inSeconds - daylight.inSeconds : null;
    final nextFull = MoonPhase.nextFull(now).toLocal();
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _CardTitle(Icons.wb_twilight, 'Sun and moon'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _SunRow(Icons.wb_sunny_outlined, 'Sunrise', today.rise == null ? '—' : timeLabel(today.rise!.toLocal())),
                _SunRow(Icons.nights_stay_outlined, 'Sunset', today.set == null ? '—' : timeLabel(today.set!.toLocal())),
                if (daylight != null)
                  Text(
                    '${daylight.inHours} h ${daylight.inMinutes % 60} min of daylight'
                    '${change == null || change.abs() < 30 ? '' : ', ${(change.abs() / 60).toStringAsFixed(change.abs() < 600 ? 1 : 0)} min ${change > 0 ? 'more' : 'less'} tomorrow'}',
                    style: text.bodySmall,
                  ),
              ]),
            ),
            const SizedBox(width: 12),
            Column(children: [
              CustomPaint(size: const Size.square(56), painter: _MoonPainter(moon, Theme.of(context).colorScheme)),
              const SizedBox(height: 6),
              Text(moon.name, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              Text('${(moon.illumination * 100).round()}% lit', style: text.bodySmall),
              Text('Full ${DateFormat.MMMd().format(nextFull)}', style: text.bodySmall),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _SunRow extends StatelessWidget {
  const _SunRow(this.icon, this.label, this.value);
  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Icon(icon, size: 22, color: const Color(0xFFFFB300)),
          const SizedBox(width: 8),
          SizedBox(width: 64, child: Text(label)),
          Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
        ]),
      );
}

/// Draws the moon lit to match its phase.
class _MoonPainter extends CustomPainter {
  _MoonPainter(this.moon, this.colors);
  final MoonPhase moon;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = Offset(r, r);
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF37474F));
    // The lit part: half the disc, plus or minus an ellipse whose width follows the phase.
    final lit = Paint()..color = const Color(0xFFFFF8E1);
    final k = math.cos(2 * math.pi * moon.fraction); // 1 at new, -1 at full
    final rightLit = moon.waxing; // in the northern hemisphere the right side lights first
    final ellipse = Rect.fromCenter(center: c, width: 2 * r * k.abs(), height: 2 * r);
    final p2 = Path()..addOval(ellipse);
    final half = Path()..addArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, rightLit ? math.pi : -math.pi)..close();
    final shape = k > 0 ? Path.combine(PathOperation.difference, half, p2) : Path.combine(PathOperation.union, half, p2);
    canvas.drawPath(shape, lit);
    canvas.drawCircle(c, r, Paint()..color = colors.outline..style = PaintingStyle.stroke..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_MoonPainter old) => old.moon.age != moon.age;
}

/// Nearby river gauges: the level now, flood status, and how far it is from flooding.
class RiversCard extends StatelessWidget {
  const RiversCard(this.gauges, {super.key});
  final List<RiverGauge> gauges;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final flooding = gauges.where((g) => g.status != 'no_flooding').length;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: ExpansionTile(
        leading: Icon(Icons.water, color: flooding > 0 ? const Color(0xFFFF9800) : Theme.of(context).colorScheme.primary),
        title: const Text('Rivers nearby'),
        subtitle: Text(gauges.isEmpty
            ? 'No river gauges reporting within about 30 miles'
            : flooding == 0
                ? 'All ${gauges.length} gauges normal'
                : '$flooding of ${gauges.length} gauges above normal'),
        childrenPadding: const EdgeInsets.only(bottom: 8),
        children: [
          for (final g in gauges)
            ListTile(
              leading: Container(width: 12, height: 12, decoration: BoxDecoration(color: _riverColors[g.status] ?? Colors.grey, shape: BoxShape.circle)),
              title: Text(g.name),
              subtitle: Text([
                '${g.statusName} · ${g.miles.round()} mi away',
                if (g.floodStages['minor'] != null) 'Floods at ${_ft(g.floodStages['minor']!)}',
                if (g.forecastFt != null) 'Forecast ${_ft(g.forecastFt!)}${g.forecastAt == null ? '' : ' ${dayTimeLabel(g.forecastAt)}'}',
              ].join('\n')),
              isThreeLine: g.floodStages['minor'] != null || g.forecastFt != null,
              trailing: Text(g.stageFt == null ? '—' : _ft(g.stageFt!), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('From NOAA\'s National Water Prediction Service.', style: text.bodySmall),
          ),
        ],
      ),
    );
  }

  static String _ft(double ft) => '${ft.toStringAsFixed(ft >= 10 ? 1 : 2)} ft';
}
