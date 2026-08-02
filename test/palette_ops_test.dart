import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/services/converter_service.dart';

PixelArt _art() => PixelArt(
      id: 'rmt_test_1',
      name: 'Test',
      gridWidth: 4,
      gridHeight: 4,
      grid: [
        [1, 1, 2, 0],
        [1, 2, 2, 0],
        [3, 3, 2, 0],
        [3, 1, 1, 0],
      ],
      colorMap: {
        1: const Color(0xFFFF0000),
        2: const Color(0xFF00FF00),
        3: const Color(0xFFFE0101), // near-identical to color 1
      },
      availableFrom: DateTime.utc(2026),
      partsX: 2,
      partsY: 2,
    );

void main() {
  test('mergeColors preserves split layout and availability window', () {
    final merged = ConverterService.mergeColors(_art(), 3, 1);
    expect(merged.partsX, 2);
    expect(merged.partsY, 2);
    expect(merged.availableFrom, DateTime.utc(2026));
    expect(merged.colorMap.containsKey(3), isFalse);
    expect(merged.grid[2][0], 1);
    expect(merged.fillableCells, _art().fillableCells);
  });

  test('replaceColor changes only the palette entry', () {
    final art = _art();
    final replaced =
        ConverterService.replaceColor(art, 2, const Color(0xFF0000FF));
    expect(replaced.colorMap[2], const Color(0xFF0000FF));
    expect(replaced.grid, art.grid);
    expect(replaced.partsX, 2);
  });

  test('removeColor empties its cells and drops the palette key', () {
    final removed = ConverterService.removeColor(_art(), 2);
    expect(removed.colorMap.containsKey(2), isFalse);
    expect(removed.grid[0][2], 0);
    expect(removed.fillableCells, _art().fillableCells - 4);
  });

  test('usageCounts reports cells per number and 0 for orphans', () {
    final art = _art().copyWithGrid(colorMap: {
      ..._art().colorMap,
      9: const Color(0xFF123456), // orphan: no cells
    });
    final counts = ConverterService.usageCounts(art);
    expect(counts[1], 5);
    expect(counts[2], 4);
    expect(counts[3], 3);
    expect(counts[9], 0);
  });

  test('compactPalette renumbers densely and drops orphans', () {
    // Remove color 2 → numbers {1, 3} are sparse.
    final sparse = ConverterService.removeColor(_art(), 2);
    final compact = ConverterService.compactPalette(sparse);
    expect(compact.colorMap.keys.toList()..sort(), [1, 2]);
    expect(compact.colorMap[2], sparse.colorMap[3]);
    expect(compact.usedNumbers, {1, 2});
    // Already-compact art is returned unchanged (identity).
    expect(identical(ConverterService.compactPalette(compact), compact),
        isTrue);
  });

  test('mergeSimilar folds near-identical colors into the more-used one', () {
    // Colors 1 (5 cells) and 3 (3 cells) differ by ~2 RGB units.
    final merged = ConverterService.mergeSimilar(_art(), 10);
    expect(merged.colorMap.length, 2);
    expect(merged.colorMap.containsKey(1), isTrue);
    expect(merged.colorMap.containsKey(3), isFalse);
    expect(merged.grid[2][0], 1);
    // Distant colors survive an aggressive-but-sane threshold.
    expect(merged.colorMap.containsKey(2), isTrue);
  });
}
