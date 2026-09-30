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
      gridWidth: 192,
      gridHeight: 192,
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

  test('portrait conversion crops to 3:4 and keeps square tiles', () {
    final art = ConverterService().convert(
      bytes: gradientPng(96), // square source, center-cropped to 3:4
      id: 'p',
      name: 'n',
      gridWidth: 36,
      gridHeight: 48,
      maxColors: 8,
      partsX: 3,
      partsY: 4,
    );
    expect(art.gridWidth, 36);
    expect(art.gridHeight, 48);
    expect(art.partCount, 12);
    expect(art.partWidth, 12);
    expect(art.partHeight, 12);
    // Fully opaque source: the aspect crop must not create holes.
    expect(art.fillableCells, 36 * 48);

    final back = PixelArt.fromJson(art.toJson());
    expect(back.gridWidth, 36);
    expect(back.gridHeight, 48);
    expect(back.partsX, 3);
    expect(back.partsY, 4);
  });

  test('split fields survive the wire format round-trip', () {
    final art = ConverterService().convert(
      bytes: gradientPng(64),
      id: 'p',
      name: 'n',
      gridWidth: 32,
      gridHeight: 32,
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
      gridWidth: 32,
      gridHeight: 32,
      maxColors: 8,
    );
    expect(plain.toJson().containsKey('partsX'), isFalse);
  });

  test('PixelArt.fromJson correctly rejects mismatched grid dimensions', () {
    expect(
      () => PixelArt.fromJson({
        'id': 'test',
        'name': 'test',
        'gridWidth': 3,
        'gridHeight': 2,
        'grid': '1,2;3,4', // only 2 cols per row, expected 3
        'colorMap': {'1': 0xFF000000, '2': 0xFF111111, '3': 0xFF222222, '4': 0xFF333333},
      }),
      throwsFormatException,
    );

    expect(
      () => PixelArt.fromJson({
        'id': 'test',
        'name': 'test',
        'gridWidth': 2,
        'gridHeight': 3,
        'grid': '1,2;3,4', // only 2 rows, expected 3
        'colorMap': {'1': 0xFF000000, '2': 0xFF111111, '3': 0xFF222222, '4': 0xFF333333},
      }),
      throwsFormatException,
    );
  });
}
