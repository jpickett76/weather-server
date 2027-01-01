import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The kind of sky a forecast describes, which picks the icon, its colour and the "now" panel's background.
/// Cloud cover goes in five steps, matching the words the Weather Service uses:
/// Sunny/Clear, Mostly Sunny/Mostly Clear/A Few Clouds, Partly Sunny/Partly Cloudy, Mostly Cloudy, Cloudy/Overcast.
enum Sky { clear, mostlySunny, partly, mostlyCloudy, cloudy, rain, storm, snow, fog, wind }

Sky skyOf(String conditions) {
  final c = conditions.toLowerCase();
  bool has(List<String> words) => words.any(c.contains);
  if (has(['thunder', 't-storm', 'tstorm'])) return Sky.storm;
  if (has(['snow', 'flurr', 'sleet', 'ice', 'freezing', 'blizzard'])) return Sky.snow;
  if (has(['rain', 'shower', 'drizzle'])) return Sky.rain;
  if (has(['fog', 'haze', 'smoke', 'mist', 'dust'])) return Sky.fog;
  if (has(['mostly sunny', 'mostly clear', 'few clouds'])) return Sky.mostlySunny;
  if (has(['mostly cloudy', 'considerable cloud'])) return Sky.mostlyCloudy;
  if (has(['partly', 'increasing clouds', 'decreasing clouds', 'clearing'])) return Sky.partly;
  if (has(['cloud', 'overcast'])) return Sky.cloudy;
  if (has(['wind', 'breez', 'blustery'])) return Sky.wind;
  return Sky.clear;
}

/// A drawn weather icon: the more cloud the forecast calls for, the more of the sun (or moon) the cloud hides.
class WeatherIcon extends StatelessWidget {
  const WeatherIcon(this.conditions, {super.key, this.daytime = true, this.size = 28, this.onDark = false});
  final String conditions;
  final bool daytime;
  final double size;

  /// Drawn on the dark "now" panel, so clouds are white rather than grey.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final dark = onDark || Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: conditions,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: SkyPainter(skyOf(conditions), daytime: daytime, dark: dark)),
      ),
    );
  }
}

class SkyPainter extends CustomPainter {
  SkyPainter(this.sky, {this.daytime = true, this.dark = false});
  final Sky sky;
  final bool daytime;
  final bool dark;

  static const _sun = Color(0xFFFFB300), _sunCore = Color(0xFFFFD54F), _moon = Color(0xFFFFE082);
  static const _rain = Color(0xFF42A5F5), _bolt = Color(0xFFFFCA28);

  // Clouds: light for fair skies, darker as the weather gets worse. Edges keep a white cloud visible on a white card.
  ({Color top, Color bottom, Color edge}) get _light => dark
      ? (top: const Color(0xFFFFFFFF), bottom: const Color(0xFFE3E9EE), edge: const Color(0x00000000))
      : (top: const Color(0xFFFFFFFF), bottom: const Color(0xFFE6ECF0), edge: const Color(0xFF90A4AE));
  ({Color top, Color bottom, Color edge}) get _grey => dark
      ? (top: const Color(0xFFCFD8DC), bottom: const Color(0xFFA7B6BE), edge: const Color(0x00000000))
      : (top: const Color(0xFFCFD8DC), bottom: const Color(0xFFA9B7BF), edge: const Color(0xFF78909C));
  ({Color top, Color bottom, Color edge}) get _storm => dark
      ? (top: const Color(0xFF9EABB3), bottom: const Color(0xFF6F8089), edge: const Color(0x00000000))
      : (top: const Color(0xFF90A4AE), bottom: const Color(0xFF607D8B), edge: const Color(0xFF455A64));

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100); // draw on a 100 x 100 grid
    switch (sky) {
      case Sky.clear:
        _body(canvas, const Offset(50, 50), 22);
      case Sky.mostlySunny:
        _body(canvas, const Offset(42, 40), 20);
        _cloud(canvas, const Rect.fromLTWH(46, 58, 48, 33.6), _light);
      case Sky.partly:
        _body(canvas, const Offset(38, 36), 19);
        _cloud(canvas, const Rect.fromLTWH(22, 44, 72, 50.4), _light);
      case Sky.mostlyCloudy:
        _body(canvas, const Offset(52, 34), 16); // mostly behind the cloud's big bump
        _cloud(canvas, const Rect.fromLTWH(6, 34, 88, 61.6), _light);
      case Sky.cloudy:
        _cloud(canvas, const Rect.fromLTWH(34, 16, 62, 43.4), _grey);
        _cloud(canvas, const Rect.fromLTWH(4, 36, 82, 57.4), _light);
      case Sky.rain:
        _cloud(canvas, const Rect.fromLTWH(8, 8, 84, 58.8), _grey);
        final p = _stroke(_rain, 7);
        for (final x in [30.0, 50.0, 70.0]) {
          canvas.drawLine(Offset(x + 3, 74), Offset(x - 3, 90), p);
        }
      case Sky.storm:
        _cloud(canvas, const Rect.fromLTWH(8, 6, 84, 58.8), _storm);
        final bolt = Path()
          ..moveTo(54, 56)
          ..lineTo(36, 80)
          ..lineTo(49, 80)
          ..lineTo(41, 98)
          ..lineTo(66, 70)
          ..lineTo(53, 70)
          ..lineTo(62, 56)
          ..close();
        canvas.drawPath(bolt, Paint()..color = _bolt);
        canvas.drawPath(bolt, _stroke(const Color(0xFFF57F17), 2)..strokeJoin = StrokeJoin.round);
      case Sky.snow:
        _cloud(canvas, const Rect.fromLTWH(8, 8, 84, 58.8), _grey);
        final p = _stroke(dark ? Colors.white : const Color(0xFF4FC3F7), 4);
        for (final c in const [Offset(28, 82), Offset(50, 90), Offset(72, 82)]) {
          for (var i = 0; i < 3; i++) {
            final a = i * math.pi / 3 + math.pi / 2;
            final d = Offset(math.cos(a), math.sin(a)) * 8;
            canvas.drawLine(c - d, c + d, p);
          }
        }
      case Sky.fog:
        _cloud(canvas, const Rect.fromLTWH(14, 6, 72, 50.4), _grey);
        final p = _stroke(dark ? const Color(0xFFCFD8DC) : const Color(0xFF90A4AE), 7);
        canvas
          ..drawLine(const Offset(14, 68), const Offset(78, 68), p)
          ..drawLine(const Offset(24, 81), const Offset(88, 81), p)
          ..drawLine(const Offset(10, 94), const Offset(66, 94), p);
      case Sky.wind:
        final p = _stroke(dark ? const Color(0xFFECEFF1) : const Color(0xFF78909C), 7);
        canvas
          ..drawPath(
              Path()
                ..moveTo(8, 38)
                ..lineTo(62, 38)
                ..arcToPoint(const Offset(52, 18), radius: const Radius.circular(10), largeArc: true, clockwise: false),
              p)
          ..drawPath(
              Path()
                ..moveTo(8, 58)
                ..lineTo(76, 58)
                ..arcToPoint(const Offset(66, 80), radius: const Radius.circular(11), largeArc: true),
              p)
          ..drawLine(const Offset(8, 76), const Offset(44, 76), p);
    }
  }

  /// The sun by day, the moon by night.
  void _body(Canvas canvas, Offset c, double r) {
    if (!daytime) {
      final moon = Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: c, radius: r * 1.15)),
        Path()..addOval(Rect.fromCircle(center: c + Offset(r * 0.6, -r * 0.45), radius: r * 0.95)),
      );
      canvas.drawPath(moon, Paint()..color = _moon);
      if (!dark) canvas.drawPath(moon, _stroke(const Color(0xFFFFB300), 2));
      return;
    }
    final rays = _stroke(_sun, r * 0.2);
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + d * r * 1.35, c + d * r * 1.7, rays);
    }
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(colors: [_sunCore, _sun])
            .createShader(Rect.fromCircle(center: c - Offset(r, r) * 0.3, radius: r * 1.2)),
    );
  }

  /// A cloud filling [box], whose height should be 0.7 of its width.
  void _cloud(Canvas canvas, Rect box, ({Color top, Color bottom, Color edge}) colors) {
    final w = box.width, h = box.height, o = box.topLeft;
    Path circle(double x, double y, double r) =>
        Path()..addOval(Rect.fromCircle(center: o + Offset(x * w, y * h), radius: r * w));
    var shape = Path()
      ..addRRect(RRect.fromLTRBR(o.dx + 0.04 * w, o.dy + 0.5 * h, o.dx + 0.96 * w, box.bottom, Radius.circular(0.25 * h)));
    for (final bump in [circle(0.3, 0.6, 0.22), circle(0.56, 0.45, 0.3), circle(0.78, 0.66, 0.18)]) {
      shape = Path.combine(PathOperation.union, shape, bump);
    }
    canvas.drawPath(
      shape,
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [colors.top, colors.bottom])
          .createShader(box),
    );
    if (colors.edge.a > 0) canvas.drawPath(shape, _stroke(colors.edge, 2.5)..strokeJoin = StrokeJoin.round);
  }

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;

  @override
  bool shouldRepaint(SkyPainter old) => old.sky != sky || old.daytime != daytime || old.dark != dark;
}
