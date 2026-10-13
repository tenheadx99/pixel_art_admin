import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/services/converter_service.dart';

void main() {
  group('Phase 3 Playability & Quality Audits Tests', () {
    test('countOrphanPixels identifies isolated 1x1 cells correctly', () {
      // 3x3 grid:
      // [1, 1, 2] -> (0,2) is isolated '2'
      // [1, 1, 1]
      // [3, 1, 1] -> (2,0) is isolated '3'
      final art = PixelArt(
        id: 'orphan_test',
        name: 'Orphan Test',
        category: 'test',
        gridWidth: 3,
        gridHeight: 3,
        grid: [
          [1, 1, 2],
          [1, 1, 1],
          [3, 1, 1],
        ],
        colorMap: {
          1: const Color(0xFF0000FF),
          2: const Color(0xFFFF0000),
          3: const Color(0xFF00FF00),
        },
        difficulty: 1,
      );

      final count = ConverterService.countOrphanPixels(art);
      expect(count, equals(2),
          reason: 'Cells (0,2) with val 2 and (2,0) with val 3 have 0 matching orthogonal neighbors');
    });

    test('despeckle folds isolated orphan pixel into dominant neighbor color', () {
      // 3x3 grid with isolated red '2' surrounded by blue '1's
      final art = PixelArt(
        id: 'despeckle_test',
        name: 'Despeckle Test',
        category: 'test',
        gridWidth: 3,
        gridHeight: 3,
        grid: [
          [1, 1, 1],
          [1, 2, 1],
          [1, 1, 1],
        ],
        colorMap: {
          1: const Color(0xFF0000FF),
          2: const Color(0xFFFF0000),
        },
        difficulty: 1,
      );

      expect(ConverterService.countOrphanPixels(art), equals(1));

      final cleaned = ConverterService.despeckle(art);
      expect(ConverterService.countOrphanPixels(cleaned), equals(0));
      expect(cleaned.grid[1][1], equals(1),
          reason: 'Isolated pixel (1,1) should be converted to surrounding dominant color 1');
    });

    test('findSimilarColorPairs detects nearly identical colors', () {
      final art = PixelArt(
        id: 'similar_colors_test',
        name: 'Similar Colors',
        category: 'test',
        gridWidth: 2,
        gridHeight: 2,
        grid: [
          [1, 2],
          [3, 1],
        ],
        colorMap: {
          1: const Color(0xFF202020), // Near black
          2: const Color(0xFF222222), // Very similar near black (low delta E)
          3: const Color(0xFFFFFFFF), // Pure white (high delta E)
        },
        difficulty: 1,
      );

      final pairs = ConverterService.findSimilarColorPairs(art, threshold: 14.0);
      expect(pairs.length, equals(1));
      expect(pairs.first.colorA, equals(1));
      expect(pairs.first.colorB, equals(2));
      expect(pairs.first.distance, lessThan(14.0));
    });

    test('estimatePlayability calculates playtime and suggests difficulty tier', () {
      // Easy art: 10x10 = 100 cells, 4 colors
      final easyArt = PixelArt(
        id: 'easy_art',
        name: 'Easy',
        category: 'test',
        gridWidth: 10,
        gridHeight: 10,
        grid: List.generate(10, (_) => List.filled(10, 1)),
        colorMap: {
          1: const Color(0xFF000000),
          2: const Color(0xFFFFFFFF),
          3: const Color(0xFFFF0000),
          4: const Color(0xFF0000FF),
        },
        difficulty: 1,
      );

      final easyAudit = ConverterService.estimatePlayability(easyArt);
      expect(easyAudit.suggestedDifficulty, equals(1));
      expect(easyAudit.minMinutes, greaterThanOrEqualTo(1));
      expect(easyAudit.maxMinutes, greaterThanOrEqualTo(easyAudit.minMinutes));

      // Hard art: 60x60 = 3600 cells, 25 colors
      final hardArt = PixelArt(
        id: 'hard_art',
        name: 'Hard',
        category: 'test',
        gridWidth: 60,
        gridHeight: 60,
        grid: List.generate(60, (_) => List.filled(60, 1)),
        colorMap: {
          for (var i = 1; i <= 25; i++) i: Color(0xFF000000 + i * 1000),
        },
        difficulty: 1,
      );

      final hardAudit = ConverterService.estimatePlayability(hardArt);
      expect(hardAudit.suggestedDifficulty, equals(3),
          reason: '>2800 cells and >22 colors qualifies as Hard');
      expect(hardAudit.minMinutes, greaterThan(10));
    });
  });
}
