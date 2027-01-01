import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:weather/radar/cloud_colors.dart';

void main() {
  // Readings from 1 January 2027, checked against airport sky reports at the same time.
  test('overcast in daytime shows as cloud, clear ground does not', () {
    expect(cloudCover(160, 160, 160, 255, 133), closeTo(0.7, 0.01)); // Kokomo, overcast at 4,400 ft
    expect(cloudCover(157, 157, 157, 255, 140), greaterThan(0.8)); // Indianapolis, overcast at 4,500 ft
    expect(cloudCover(72, 72, 72, 255, 106), lessThan(0.05)); // Dallas, a few clouds and thin cirrus
    expect(cloudCover(164, 164, 164, 255, 100), 0); // St. Louis, mostly high thin cloud
  });

  test('at night only cold cloud tops count, so cold clear ground stays clear', () {
    expect(cloudCover(180, 180, 180, 255, null), 0);
    expect(cloudCover(210, 210, 210, 255, null), closeTo(0.56, 0.01));
    expect(cloudCover(160, 0, 224, 255, null), 1); // purple: the coldest tops are coloured
    expect(cloudCover(0, 0, 0, 0, 200), 0); // outside the satellite's picture
  });

  test('cloud pixels are see-through, thicker where the cloud is', () {
    final ir = Uint8List.fromList([72, 72, 72, 255, 160, 0, 224, 255]);
    final out = cloudPixels(ir, null);
    expect(out[3], 0);
    expect(out[7], greaterThan(100));
    expect(cloudPixels(ir, null, dark: true)[4], greaterThan(200)); // white-ish on a dark map
  });
}
