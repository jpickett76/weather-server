import 'dart:math' as math;
import 'dart:typed_data';

/// How much cloud one pixel of the GOES-East satellite pictures shows, from 0 (clear) to 1 (thick cloud).
///
/// [r], [g], [b], [a] are the infrared picture (Iowa State's colouring of channel 13): grey from dark (warm) to
/// light (cold), then purple, blue, green, yellow and red for the coldest cloud tops. [visible] is the grey level of
/// the visible-light picture (channel 2), or null if there isn't one; it's black at night.
///
/// Infrared alone can't tell cold winter ground from low cloud, so it only counts cold, high cloud tops. Visible light
/// adds the low grey overcast in daytime. Calibrated against airport sky reports on 1 January 2027: overcast around
/// 3,000-4,500 ft over Indiana and Ohio showed 133-145 in visible and 150-160 in infrared; clear and thin-cirrus skies
/// 80-106 in visible.
double cloudCover(int r, int g, int b, int a, int? visible) {
  if (a < 128) return 0; // outside the satellite's picture
  final coloured = math.max(r, math.max(g, b)) - math.min(r, math.min(g, b)) > 24;
  final infrared = coloured ? 1.0 : ((r - 185) / 45).clamp(0.0, 1.0);
  final daylight = visible == null ? 0.0 : ((visible - 105) / 40).clamp(0.0, 1.0);
  return math.max(infrared, daylight);
}

/// Repaints the satellite pictures (RGBA bytes, same size) as see-through cloud: blue-grey on a light map,
/// soft white on a dark one.
Uint8List cloudPixels(Uint8List infrared, Uint8List? visible, {bool dark = false}) {
  final out = Uint8List(infrared.length);
  final (cr, cg, cb, most) = dark ? (226, 232, 238, 0.6) : (112, 128, 144, 0.55);
  for (var i = 0; i + 3 < infrared.length; i += 4) {
    final seen = visible == null || visible[i + 3] < 128 ? null : visible[i];
    final cover = cloudCover(infrared[i], infrared[i + 1], infrared[i + 2], infrared[i + 3], seen);
    if (cover <= 0) continue;
    out[i] = cr;
    out[i + 1] = cg;
    out[i + 2] = cb;
    out[i + 3] = (cover * most * 255).round();
  }
  return out;
}
