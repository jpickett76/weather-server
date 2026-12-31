import 'dart:typed_data';
import 'dart:ui' show Color;

import 'noaa_palette.dart';

export 'noaa_palette.dart' show PrecipKind;

/// Turns NOAA's two radar pictures (how strong, and what kind) into one picture coloured the way people expect:
/// rain green to red, snow light to dark blue, hail magenta.

/// Light drizzle and radar noise are left out, as weather apps do.
const minDbz = 5;

int _dist2(int a, int b) {
  final dr = ((a >> 16) & 255) - ((b >> 16) & 255), dg = ((a >> 8) & 255) - ((b >> 8) & 255), db = (a & 255) - (b & 255);
  return dr * dr + dg * dg + db * db;
}

final _dbzCache = <int, int>{};

/// Radar strength (dBZ) for a colour from NOAA's intensity picture: the nearest colour in NOAA's key.
/// A tile uses only about a hundred distinct colours, so answers are remembered.
int dbzFor(int rgb) => _dbzCache.putIfAbsent(rgb, () {
      var best = noaaReflectivity.first;
      var bestD = 1 << 30;
      for (final entry in noaaReflectivity) {
        final d = _dist2(rgb, entry.$2);
        if (d < bestD) {
          bestD = d;
          best = entry;
        }
      }
      return best.$1;
    });

final _kindCache = <int, PrecipKind?>{};

/// What kind of precipitation a colour from NOAA's type picture means. Edges of areas can be blended, so the
/// nearest of NOAA's seven colours is used if it's reasonably close; otherwise null (unknown).
PrecipKind? kindFor(int rgb) => _kindCache.putIfAbsent(rgb, () {
      final exact = noaaPrecipType[rgb];
      if (exact != null) return exact;
      PrecipKind? best;
      var bestD = 60 * 60;
      noaaPrecipType.forEach((color, kind) {
        final d = _dist2(rgb, color);
        if (d < bestD) {
          bestD = d;
          best = kind;
        }
      });
      return best;
    });

/// Colour steps: (lowest dBZ for this colour, colour). Rain follows the familiar green-yellow-red scale.
const rainScale = <(int, Color)>[
  (5, Color(0xFF9BE59B)),
  (15, Color(0xFF4CC94C)),
  (25, Color(0xFF1E9E2E)),
  (33, Color(0xFFF6E84A)),
  (40, Color(0xFFF7B22F)),
  (45, Color(0xFFF2742A)),
  (50, Color(0xFFE5262A)),
  (55, Color(0xFFB5101A)),
  (60, Color(0xFFD33FD3)),
];

// Snow in blues, strong enough that light snow still shows on a pale map.
const snowScale = <(int, Color)>[
  (5, Color(0xFF8EC5FF)),
  (12, Color(0xFF5FA8F5)),
  (20, Color(0xFF2F7FE0)),
  (28, Color(0xFF1E5BC4)),
  (35, Color(0xFF143A8F)),
];

// On a dark map the same colours look dim, so dark mode gets brighter rain and snow that turns white, which stands
// out on dark and can't be mistaken for rain. (White would vanish on the light map, so light mode keeps its blues.)
const rainScaleDark = <(int, Color)>[
  (5, Color(0xFF3DF06A)),
  (15, Color(0xFF22D14E)),
  (25, Color(0xFF12B03C)),
  (33, Color(0xFFFFEA3D)),
  (40, Color(0xFFFFB81F)),
  (45, Color(0xFFFF7E1A)),
  (50, Color(0xFFFF2E2E)),
  (55, Color(0xFFE0002E)),
  (60, Color(0xFFFF5CFF)),
];

// Light snow icy blue, getting whiter as it gets heavier.
const snowScaleDark = <(int, Color)>[
  (5, Color(0xFF8FC9FF)),
  (12, Color(0xFFB8DDFF)),
  (20, Color(0xFFDCEEFF)),
  (28, Color(0xFFFFFFFF)),
];

const hailColor = Color(0xFFFF4DFF);

/// The colour to paint, or null for "leave this pixel empty". Unknown kinds are drawn as rain.
Color? paintFor(PrecipKind? kind, int dbz, {bool dark = false}) {
  if (dbz < minDbz) return null;
  if (kind == PrecipKind.hail) return hailColor;
  final scale = kind == PrecipKind.snow ? (dark ? snowScaleDark : snowScale) : (dark ? rainScaleDark : rainScale);
  var color = scale.first.$2;
  for (final (from, c) in scale) {
    if (dbz >= from) color = c;
  }
  return color;
}

/// Repaints one tile. [intensity] and [type] are RGBA bytes of NOAA's two pictures of the same square
/// ([type] may be null if it didn't load); returns RGBA bytes of the coloured picture.
Uint8List recolor(Uint8List intensity, Uint8List? type, {bool dark = false}) {
  final out = Uint8List(intensity.length);
  for (var i = 0; i + 3 < intensity.length; i += 4) {
    if (intensity[i + 3] < 128) continue; // no echo here
    final rgb = (intensity[i] << 16) | (intensity[i + 1] << 8) | intensity[i + 2];
    final kind = type == null || type[i + 3] < 128 ? null : kindFor((type[i] << 16) | (type[i + 1] << 8) | type[i + 2]);
    final c = paintFor(kind, dbzFor(rgb), dark: dark);
    if (c == null) continue;
    final argb = c.toARGB32();
    out[i] = (argb >> 16) & 255;
    out[i + 1] = (argb >> 8) & 255;
    out[i + 2] = argb & 255;
    out[i + 3] = 255;
  }
  return out;
}
