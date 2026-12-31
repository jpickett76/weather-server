import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weather/radar/noaa_palette.dart';
import 'package:weather/radar/precip_colors.dart';
import 'package:weather/radar/precip_tiles.dart';

void main() {
  test('reads radar strength back from NOAA\'s colours', () {
    for (final (dbz, rgb) in noaaReflectivity) {
      expect(dbzFor(rgb), dbz);
    }
    // A colour between two of NOAA's lands on one of its neighbours.
    final a = noaaReflectivity[50].$2, b = noaaReflectivity[51].$2;
    final mid = (((a >> 16) + (b >> 16)) ~/ 2) << 16 | ((((a >> 8) & 255) + ((b >> 8) & 255)) ~/ 2) << 8 | (((a & 255) + (b & 255)) ~/ 2);
    expect(dbzFor(mid), anyOf(noaaReflectivity[50].$1, noaaReflectivity[51].$1));
  });

  test('reads what kind of precipitation it is, including blended edge pixels', () {
    expect(kindFor(0xC8C8C8), PrecipKind.snow);
    expect(kindFor(0xCACACA), PrecipKind.snow); // nearly NOAA's snow grey
    expect(kindFor(0x0450A4), PrecipKind.rain);
    expect(kindFor(0x6EFFFF), PrecipKind.rain);
    expect(kindFor(0x960096), PrecipKind.hail);
    expect(kindFor(0x000000), isNull); // nothing like any of them
  });

  test('picks rain, snow and hail colours by strength', () {
    expect(paintFor(PrecipKind.rain, 2), isNull); // too light to show
    expect(paintFor(PrecipKind.rain, 20), rainScale[1].$2);
    expect(paintFor(PrecipKind.rain, 52), rainScale[6].$2);
    expect(paintFor(PrecipKind.snow, 22), snowScale[2].$2);
    expect(paintFor(PrecipKind.hail, 30), hailColor);
    expect(paintFor(null, 20), rainScale[1].$2); // unknown kind is drawn as rain
    expect(paintFor(PrecipKind.snow, 30, dark: true), const ui.Color(0xFFFFFFFF)); // heavy snow is white on a dark map
    expect(paintFor(PrecipKind.rain, 20, dark: true), rainScaleDark[1].$2);
  });

  test('repaints pixels and leaves empty ones empty', () {
    final strong = noaaReflectivity.firstWhere((e) => e.$1 == 30).$2;
    final intensity = Uint8List.fromList([strong >> 16, (strong >> 8) & 255, strong & 255, 255, 0, 0, 0, 0]);
    final type = Uint8List.fromList([0xC8, 0xC8, 0xC8, 255, 0, 0, 0, 0]);
    final out = recolor(intensity, type);
    final snow = paintFor(PrecipKind.snow, 30)!.toARGB32();
    expect(out.sublist(0, 4), [(snow >> 16) & 255, (snow >> 8) & 255, snow & 255, 255]);
    expect(out.sublist(4), [0, 0, 0, 0]);
    expect(recolor(intensity, null).sublist(0, 3), isNot(out.sublist(0, 3))); // no type picture: drawn as rain
  });

  test('builds the WMS address for a map tile', () {
    final url = Uri.parse(wmsTileUrl('https://noaa.example/ows', 'conus_bref_qcd', '2026-12-31T15:00:00.000Z', const TileCoordinates(0, 0, 0)));
    expect(url.queryParameters['bbox'], '-20037508.34,-20037508.34,20037508.34,20037508.34');
    expect(url.queryParameters['layers'], 'conus_bref_qcd');
    expect(url.queryParameters['time'], '2026-12-31T15:00:00.000Z');
    final one = Uri.parse(wmsTileUrl('https://noaa.example/ows', 'x', 't', const TileCoordinates(1, 0, 1)));
    expect(one.queryParameters['bbox'], '0.00,0.00,20037508.34,20037508.34');
  });

  // Recolours real NOAA pictures saved by hand (set RADAR_SAMPLES to their folder) and writes the result, to look at.
  final samples = Platform.environment['RADAR_SAMPLES'];
  testWidgets('recolours real NOAA pictures', (tester) async {
    await tester.runAsync(() async {
      Future<(Uint8List, int, int)> read(String name) async {
        final codec = await ui.instantiateImageCodec(File('$samples/$name').readAsBytesSync());
        final img = (await codec.getNextFrame()).image;
        final bytes = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
        return (bytes, img.width, img.height);
      }

      final (strength, w, h) = await read('conus_bref_qcd.png');
      final (type, _, _) = await read('conus_pcpn_typ.png');
      final out = recolor(strength, type);
      var snow = 0, rain = 0;
      for (var i = 0; i < out.length; i += 4) {
        if (out[i + 3] == 0) continue;
        final rgb = (out[i] << 16) | (out[i + 1] << 8) | out[i + 2];
        if (snowScale.any((e) => e.$2.toARGB32() & 0xFFFFFF == rgb)) snow++;
        if (rainScale.any((e) => e.$2.toARGB32() & 0xFFFFFF == rgb)) rain++;
      }
      // ignore: avoid_print
      print('snow pixels: $snow, rain pixels: $rain');
      expect(snow + rain, greaterThan(0));
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, done.complete);
      final png = await (await done.future).toByteData(format: ui.ImageByteFormat.png);
      File('$samples/recolored.png').writeAsBytesSync(png!.buffer.asUint8List());
      final darkOut = recolor(strength, type, dark: true);
      final darkDone = Completer<ui.Image>();
      ui.decodeImageFromPixels(darkOut, w, h, ui.PixelFormat.rgba8888, darkDone.complete);
      final darkPng = await (await darkDone.future).toByteData(format: ui.ImageByteFormat.png);
      File('$samples/recolored_dark.png').writeAsBytesSync(darkPng!.buffer.asUint8List());
    });
  }, skip: samples == null);
}
