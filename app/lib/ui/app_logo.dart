import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'weather_icons.dart';

/// The app's logo: the partly-sunny icon in front of a radar sweep on a night-blue square.
/// `tool/make_icons_test.dart` draws the home screen, browser and Android icons from it.
class AppLogoPainter extends CustomPainter {
  const AppLogoPainter({this.rounded = false, this.scale = 1});

  /// Round the corners, for places that show the icon as it is (a browser tab, a desktop shortcut).
  /// Phones round or crop icons themselves, so theirs stay square.
  final bool rounded;

  /// Shrinks the drawing inside the square, for "maskable" icons that Android may crop to a circle.
  final double scale;

  static const background = Color(0xFF0D1B3E);
  static const _radar = Color(0xFF46C8A0);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, all = Offset.zero & size;
    if (rounded) canvas.clipRRect(RRect.fromRectAndRadius(all, Radius.circular(w * 0.22)));
    canvas.drawRect(
      all,
      Paint()
        ..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF22355C), background])
            .createShader(all),
    );

    canvas.translate(w / 2, w / 2);
    canvas.scale(scale);
    canvas.translate(-w / 2, -w / 2);

    // Radar rings and a sweep turning clockwise from twelve o'clock, fading out behind it.
    final centre = Offset(w * 0.5, w * 0.55);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, w * 0.012)
      ..color = _radar.withValues(alpha: 0.35);
    for (final k in [0.18, 0.32, 0.46, 0.6]) {
      canvas.drawCircle(centre, w * k, ring);
    }
    const sweep = math.pi / 3;
    final reach = Rect.fromCircle(center: centre, radius: w * 0.62);
    canvas.drawArc(
      reach,
      -math.pi / 2,
      sweep,
      true,
      Paint()
        ..shader = SweepGradient(
          center: Alignment(0, centre.dy / w * 2 - 1),
          startAngle: 3 * math.pi / 2, // twelve o'clock, measured clockwise from three o'clock
          endAngle: 3 * math.pi / 2 + sweep,
          colors: [_radar.withValues(alpha: 0), _radar.withValues(alpha: 0.75)],
        ).createShader(all),
    );
    final edge = Offset(math.cos(-math.pi / 2 + sweep), math.sin(-math.pi / 2 + sweep)) * w * 0.62;
    canvas.drawLine(centre, centre + edge, Paint()
      ..color = _radar
      ..strokeWidth = math.max(1, w * 0.014)
      ..strokeCap = StrokeCap.round);

    // Storm echoes the sweep has just passed.
    for (final (x, y, colour) in const [(0.72, 0.22, Color(0xFF66BB6A)), (0.78, 0.31, Color(0xFF66BB6A)), (0.83, 0.41, Color(0xFFFFEE58))]) {
      canvas.drawCircle(Offset(w * x, w * y), w * 0.035, Paint()..color = colour);
    }

    canvas.save();
    canvas.translate(w * 0.06, w * 0.22);
    SkyPainter(Sky.partly, dark: true).paint(canvas, Size.square(w * 0.66));
    canvas.restore();
  }

  @override
  bool shouldRepaint(AppLogoPainter old) => old.rounded != rounded || old.scale != scale;
}
