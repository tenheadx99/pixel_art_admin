import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/services/converter_service.dart';

void main() {
  Uint8List gradientPng(int size) {
    final src = img.Image(width: size, height: size);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        src.setPixelRgba(x, y, (x * 2) & 0xFF, (y * 2) & 0xFF, 128, 255);
      }
    }
    return Uint8List.fromList(img.encodePng(src));
  }

  test('convert carries split params into the artwork', () {
    final art = ConverterService().convert(
      bytes: gradientPng(96),
      id: 'p',
      name: 'n',
      gridSize: 192,
      maxColors: 16,
      partsX: 3,
      partsY: 3,
    );
    expect(art.gridWidth, 192);
    expect(art.gridHeight, 192);
    expect(art.isSplit, isTrue);
    expect(art.partCount, 9);
    expect(art.partWidth, 64);
    expect(art.partHeight, 64);
  });

  test('split fields survive the wire format round-trip', () {
    final art = ConverterService().convert(
      bytes: gradientPng(64),
      id: 'p',
      name: 'n',
      gridSize: 32,
      maxColors: 8,
      partsX: 2,
      partsY: 2,
    );
    final back = PixelArt.fromJson(art.toJson());
    expect(back.partsX, 2);
    expect(back.partsY, 2);

    final plain = ConverterService().convert(
      bytes: gradientPng(64),
      id: 'p',
      name: 'n',
      gridSize: 32,
      maxColors: 8,
    );
    expect(plain.toJson().containsKey('partsX'), isFalse);
  });
}
