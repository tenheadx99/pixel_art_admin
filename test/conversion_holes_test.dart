import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pixel_art_admin/services/converter_service.dart';

void main() {
  test('opaque photos convert with NO holes even at low color counts', () {
    // A busy gradient produces far more quantized colors than the palette
    // keeps; dropped colors must map to the nearest kept color, not empty.
    final src = img.Image(width: 64, height: 64);
    for (var y = 0; y < 64; y++) {
      for (var x = 0; x < 64; x++) {
        src.setPixelRgba(x, y, x * 4, y * 4, ((x + y) * 2) & 0xFF, 255);
      }
    }
    final bytes = Uint8List.fromList(img.encodePng(src));

    for (final maxColors in [4, 8, 16]) {
      final art = ConverterService().convert(
        bytes: bytes,
        id: 'p',
        name: 'n',
        gridWidth: 32,
      gridHeight: 32,
        maxColors: maxColors,
      );
      final holes =
          art.grid.expand((r) => r).where((c) => c == 0).length;
      expect(holes, 0,
          reason: '$holes empty cells leaked through at maxColors=$maxColors');
      expect(art.colorMap.length, lessThanOrEqualTo(maxColors));
    }
  });
}
