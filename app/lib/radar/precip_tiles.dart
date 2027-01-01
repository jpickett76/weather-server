import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;

import 'cloud_colors.dart';
import 'precip_colors.dart';

/// Map tiles for one radar moment, coloured by precipitation type. For each square it fetches NOAA's MRMS
/// strength picture and type picture for the same time and area, then repaints them as one (see recolor()).
class PrecipTileProvider extends TileProvider {
  PrecipTileProvider({
    required this.intensityUrl,
    required this.intensityLayer,
    required this.typeUrl,
    required this.typeLayer,
    required this.time,
    this.dark = false,
  });

  final String intensityUrl, intensityLayer, typeUrl, typeLayer, time;
  final bool dark; // brighter colours for a dark map

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) => PrecipTileImage(
    wmsTileUrl(intensityUrl, intensityLayer, time, coordinates),
    wmsTileUrl(typeUrl, typeLayer, time, coordinates),
    dark: dark,
  );
}

/// A WMS GetMap address for one 256-pixel web-map tile (EPSG:3857).
String wmsTileUrl(String base, String layer, String time, TileCoordinates c) {
  const half = 20037508.342789244; // half the width of the web-map world, in metres
  final size = 2 * half / math.pow(2, c.z);
  final minX = -half + c.x * size, maxY = half - c.y * size;
  final bbox = [minX, maxY - size, minX + size, maxY].map((v) => v.toStringAsFixed(2)).join(',');
  return Uri.parse(base)
      .replace(
        queryParameters: {
          'service': 'WMS',
          'version': '1.3.0',
          'request': 'GetMap',
          'layers': layer,
          'styles': '',
          'format': 'image/png',
          'transparent': 'true',
          'crs': 'EPSG:3857',
          'bbox': bbox,
          'width': '256',
          'height': '256',
          'time': time,
        },
      )
      .toString();
}

@immutable
class PrecipTileImage extends ImageProvider<PrecipTileImage> {
  const PrecipTileImage(this.intensity, this.type, {this.dark = false});

  final String intensity, type;
  final bool dark;

  @override
  Future<PrecipTileImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(PrecipTileImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(_load(), informationCollector: () => [DiagnosticsProperty('Radar tile', intensity)]);

  Future<ImageInfo> _load() async {
    final results = await Future.wait([downloadPixels(intensity), downloadPixels(type).catchError((_) => null)]);
    final strength = results[0]!;
    final pixels = recolor(strength.$1, results[1]?.$1, dark: dark);
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, strength.$2, strength.$3, ui.PixelFormat.rgba8888, done.complete);
    return ImageInfo(image: await done.future);
  }

  @override
  bool operator ==(Object other) =>
      other is PrecipTileImage && other.intensity == intensity && other.type == type && other.dark == dark;

  @override
  int get hashCode => Object.hash(intensity, type, dark);
}

final _mapClient = http.Client();

/// Downloads a PNG and returns its RGBA bytes, width and height.
Future<(Uint8List, int, int)?> downloadPixels(String url) async {
  final response = await _mapClient.get(Uri.parse(url));
  if (response.statusCode != 200 || !(response.headers['content-type'] ?? '').startsWith('image/')) {
    throw http.ClientException('Map picture answered ${response.statusCode}', Uri.parse(url));
  }
  final codec = await ui.instantiateImageCodec(response.bodyBytes);
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final result = (data!.buffer.asUint8List(), image.width, image.height);
  image.dispose();
  return result;
}

/// Satellite clouds for the radar map: for each square it fetches the infrared and visible pictures and repaints them
/// as see-through cloud (see cloudPixels()). The addresses are tile templates with {z}, {x} and {y}.
class CloudTileProvider extends TileProvider {
  CloudTileProvider({required this.infrared, this.visible, this.dark = false});

  final String infrared;
  final String? visible;
  final bool dark;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final c = coordinates;
    String at(String template) => template.replaceAll('{z}', '${c.z}').replaceAll('{x}', '${c.x}').replaceAll('{y}', '${c.y}');
    return CloudTileImage(at(infrared), visible == null ? null : at(visible!), dark: dark);
  }
}

@immutable
class CloudTileImage extends ImageProvider<CloudTileImage> {
  const CloudTileImage(this.infrared, this.visible, {this.dark = false});

  final String infrared;
  final String? visible;
  final bool dark;

  @override
  Future<CloudTileImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(CloudTileImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(_load(), informationCollector: () => [DiagnosticsProperty('Cloud tile', infrared)]);

  Future<ImageInfo> _load() async {
    final results = await Future.wait([
      downloadPixels(infrared),
      if (visible != null) downloadPixels(visible!).catchError((_) => null), // infrared alone still shows high cloud
    ]);
    final ir = results[0]!;
    final seen = results.length > 1 && results[1]?.$2 == ir.$2 && results[1]?.$3 == ir.$3 ? results[1]!.$1 : null;
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(cloudPixels(ir.$1, seen, dark: dark), ir.$2, ir.$3, ui.PixelFormat.rgba8888, done.complete);
    return ImageInfo(image: await done.future);
  }

  @override
  bool operator ==(Object other) =>
      other is CloudTileImage && other.infrared == infrared && other.visible == visible && other.dark == dark;

  @override
  int get hashCode => Object.hash(infrared, visible, dark);
}
