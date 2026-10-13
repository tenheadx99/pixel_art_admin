import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pixel_art_admin/services/converter_service.dart';

void main() {
  group('Phase 2 Dithering Tests', () {
    late Uint8List gradientBytes;

    setUp(() {
      // Create a smooth horizontal grayscale gradient (0 to 255)
      final src = img.Image(width: 64, height: 32);
      for (var y = 0; y < 32; y++) {
        for (var x = 0; x < 64; x++) {
          final val = (x * 255 ~/ 63).clamp(0, 255);
          src.setPixelRgb(x, y, val, val, val);
        }
      }
      gradientBytes = Uint8List.fromList(img.encodePng(src));
    });

    test('Floyd-Steinberg error diffusion converts cleanly with rich palette', () {
      final converter = ConverterService();
      final art = converter.convert(
        bytes: gradientBytes,
        id: 'test_floyd',
        name: 'Gradient Floyd',
        gridWidth: 32,
        gridHeight: 16,
        maxColors: 8,
        ditherMode: DitherMode.floydSteinberg,
        ditherIntensity: 0.8,
      );

      expect(art.gridWidth, equals(32));
      expect(art.gridHeight, equals(16));
      expect(art.colorMap.length, greaterThan(1));

      final allCells = art.grid.expand((r) => r).toList();
      expect(allCells.length, equals(32 * 16));
      expect(allCells.every((c) => c > 0), isTrue,
          reason: 'Opaque gradient should have no empty cells');
    });

    test('Bayer matrix ordered dithering converts cleanly', () {
      final converter = ConverterService();
      final art = converter.convert(
        bytes: gradientBytes,
        id: 'test_bayer',
        name: 'Gradient Bayer',
        gridWidth: 32,
        gridHeight: 16,
        maxColors: 8,
        ditherMode: DitherMode.bayer,
        ditherIntensity: 0.8,
      );

      expect(art.gridWidth, equals(32));
      expect(art.gridHeight, equals(16));
      expect(art.colorMap.length, greaterThan(1));

      final allCells = art.grid.expand((r) => r).toList();
      expect(allCells.every((c) => c > 0), isTrue);
    });
  });

  group('Phase 2 Smart Background Removal Tests', () {
    late Uint8List doughnutBytes;

    setUp(() {
      // Create a 64x64 image with:
      // Outer canvas: White (255, 255, 255)
      // Red ring / frame: (200, 30, 40) from 12..51
      // Inner island: White (255, 255, 255) from 24..39 (e.g. white eye or shirt)
      final src = img.Image(width: 64, height: 64, numChannels: 4);
      img.fill(src, color: img.ColorRgba8(255, 255, 255, 255));
      img.fillRect(src,
          x1: 12, y1: 12, x2: 51, y2: 51, color: img.ColorRgba8(200, 30, 40, 255));
      img.fillRect(src,
          x1: 24, y1: 24, x2: 39, y2: 39, color: img.ColorRgba8(255, 255, 255, 255));
      doughnutBytes = Uint8List.fromList(img.encodePng(src));
    });

    test('Edge-inward flood fill strips outer border but PRESERVES interior white island', () {
      final converter = ConverterService();
      final art = converter.convert(
        bytes: doughnutBytes,
        id: 'test_flood',
        name: 'Flood Ring',
        gridWidth: 16,
        gridHeight: 16,
        maxColors: 8,
        removeWhiteBackground: true,
        floodFillBackground: true,
        bgTolerance: 15.0,
      );

      // Border cells should be empty (0)
      final topLeftCell = art.grid[0][0];
      final topRightCell = art.grid[0][15];
      expect(topLeftCell, equals(0), reason: 'outer top-left must be transparent');
      expect(topRightCell, equals(0), reason: 'outer top-right must be transparent');

      // The center (rows 7..8, cols 7..8) is the interior white island surrounded by red
      final centerCell = art.grid[8][8];
      expect(centerCell, greaterThan(0),
          reason: 'interior white island must NOT be stripped by edge-inward flood fill');

      // White color must exist in the palette because the interior island survived!
      final hasWhiteInPalette = art.colorMap.values.any((c) =>
          (c.r * 255).round() >= 235 &&
          (c.g * 255).round() >= 235 &&
          (c.b * 255).round() >= 235);
      expect(hasWhiteInPalette, isTrue,
          reason: 'surviving interior white island should be in the palette');
    });

    test('Global background removal strips BOTH outer border and interior island', () {
      final converter = ConverterService();
      final art = converter.convert(
        bytes: doughnutBytes,
        id: 'test_global',
        name: 'Global Ring',
        gridWidth: 16,
        gridHeight: 16,
        maxColors: 8,
        removeWhiteBackground: true,
        floodFillBackground: false, // Global mode
        bgTolerance: 15.0,
      );

      // Border cells are empty
      expect(art.grid[0][0], equals(0));

      // In global mode, interior white island is ALSO stripped
      final centerCell = art.grid[8][8];
      expect(centerCell, equals(0),
          reason: 'global mode strips all near-white pixels everywhere');
    });
  });
}
