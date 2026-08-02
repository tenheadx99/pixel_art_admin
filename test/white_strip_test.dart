import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pixel_art_admin/services/converter_service.dart';

void main() {
  test('removeWhiteBackground empties JPG (no-alpha) backgrounds', () {
    // JPGs decode with 3 channels; stripping must still produce transparency.
    final src = img.Image(width: 64, height: 64);
    img.fill(src, color: img.ColorRgb8(255, 255, 255));
    img.fillRect(src,
        x1: 16, y1: 16, x2: 47, y2: 47, color: img.ColorRgb8(200, 30, 40));
    final bytes = Uint8List.fromList(img.encodeJpg(src, quality: 95));

    final art = ConverterService().convert(
      bytes: bytes,
      id: 'p',
      name: 'n',
      gridWidth: 16,
      gridHeight: 16,
      maxColors: 8,
      removeWhiteBackground: true,
    );

    final cells = art.grid.expand((r) => r).toList();
    expect(cells.where((c) => c == 0).length, greaterThan(0),
        reason: 'white JPG background should become empty cells');
    expect(cells.where((c) => c > 0).length, greaterThan(0),
        reason: 'the subject should survive the strip');
  });

  test('stripped background leaves no white fringe in the palette', () {
    // Lossless PNG with a real alpha channel: white background, red square.
    final src = img.Image(width: 64, height: 64, numChannels: 4);
    img.fill(src, color: img.ColorRgba8(255, 255, 255, 255));
    img.fillRect(src,
        x1: 13, y1: 13, x2: 50, y2: 50, color: img.ColorRgba8(200, 30, 40, 255));
    final bytes = Uint8List.fromList(img.encodePng(src));

    final art = ConverterService().convert(
      bytes: bytes,
      id: 'p',
      name: 'n',
      gridWidth: 16,
      gridHeight: 16,
      maxColors: 8,
      removeWhiteBackground: true,
    );

    expect(art.colorMap, isNotEmpty);
    for (final color in art.colorMap.values) {
      final r = (color.r * 255).round();
      final g = (color.g * 255).round();
      final b = (color.b * 255).round();
      expect(r > 200 && g > 200 && b > 200, isFalse,
          reason: 'white-ish palette entry rgb($r,$g,$b) — background bled '
              'into edge cells');
    }
  });
}
