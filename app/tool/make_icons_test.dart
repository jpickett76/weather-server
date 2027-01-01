// Draws the app's icons from AppLogoPainter. Run after changing the logo:
//   flutter test tool/make_icons_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:weather/ui/app_logo.dart';

Future<void> draw(String path, int size, {bool rounded = false, double scale = 1}) async {
  final recorder = ui.PictureRecorder();
  AppLogoPainter(rounded: rounded, scale: scale).paint(ui.Canvas(recorder), ui.Size.square(size.toDouble()));
  final image = await recorder.endRecording().toImage(size, size);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  test('app icons', () async {
    await draw('web/favicon.png', 32, rounded: true);
    await draw('web/icons/Icon-192.png', 192, rounded: true);
    await draw('web/icons/Icon-512.png', 512, rounded: true);
    await draw('web/icons/Icon-maskable-192.png', 192, scale: 0.8);
    await draw('web/icons/Icon-maskable-512.png', 512, scale: 0.8);
    await draw('web/icons/apple-touch-icon.png', 180); // iPhones round the corners themselves
    for (final (dir, size) in const [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]) {
      await draw('android/app/src/main/res/mipmap-$dir/ic_launcher.png', size, rounded: true);
    }
  });
}
