import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/core/services/image_processing_service.dart';
import 'package:pixel_art_admin/services/converter_service.dart';

void main() {
  group('Perceptual Color Deduplication Tests', () {
    test('ImageProcessingService.redmeanDistance gives expected perceptual distance', () {
      // Identical colors -> distance = 0
      final black = 0x000000;
      expect(ImageProcessingService.redmeanDistance(black, black), equals(0.0));

      // Color #5 (#907010) vs Color #16 (#907030): only a 32-step change in blue channel
      // rgb(144, 112, 16) vs rgb(144, 112, 48)
      final oliveA = (144 << 16) | (112 << 8) | 16;
      final oliveB = (144 << 16) | (112 << 8) | 48;
      final dOlive = ImageProcessingService.redmeanDistance(oliveA, oliveB);

      // Redmean for dr=0, dg=0, db=32 with rMean=144:
      // weightB = 2.0 + (255 - 144)/256 ≈ 2.43
      // distance = sqrt(2.43 * 32^2) ≈ 50.0
      expect(dOlive, lessThan(ConverterService.defaultSimilarColorThreshold),
          reason: 'Olive minor difference should be below 55.0 threshold');
      expect(dOlive, greaterThan(35.0));

      // Truly distinct colors (e.g. olive vs bright sky blue #3399FF)
      final skyBlue = (51 << 16) | (153 << 8) | 255;
      final dDistinct = ImageProcessingService.redmeanDistance(oliveA, skyBlue);
      expect(dDistinct, greaterThan(150.0),
          reason: 'Distinct colors must have large distance');
    });

    test('quantizeColors gates near-duplicate colors when minDistance > 0', () {
      final processor = ImageProcessingService();
      final image = img.Image(width: 20, height: 20);

      // 100 pixels of olive A: (144, 112, 16) -> quantizes to (128, 96, 0)
      // 100 pixels of olive B: (144, 112, 48) -> quantizes to (128, 96, 32)
      // 100 pixels of vibrant red: (220, 20, 20) -> quantizes to (192, 0, 0)
      // 100 pixels of vibrant blue: (20, 20, 220) -> quantizes to (0, 0, 192)
      for (var y = 0; y < 10; y++) {
        for (var x = 0; x < 10; x++) {
          image.setPixelRgb(x, y, 144, 112, 16);
          image.setPixelRgb(x + 10, y, 144, 112, 48);
          image.setPixelRgb(x, y + 10, 220, 20, 20);
          image.setPixelRgb(x + 10, y + 10, 20, 20, 220);
        }
      }

      // Without deduplication (minDistance = 0.0, maxColors = 3)
      // It blindly takes top 3: olive A, olive B, and one primary color.
      final noDedup = processor.quantizeColors(image, 3, minDistance: 0.0);
      expect(noDedup.length, equals(3));
      final hasBothOlives = noDedup.containsKey((128 << 16) | (96 << 8) | 0) &&
          noDedup.containsKey((128 << 16) | (96 << 8) | 32);
      expect(hasBothOlives, isTrue,
          reason: 'Without minDistance, near-duplicates waste palette slots');

      // WITH deduplication (minDistance = 55.0, maxColors = 3)
      // The second olive candidate is rejected! The palette gets olive A, red, AND blue!
      final dedup = processor.quantizeColors(
        image,
        3,
        minDistance: ConverterService.defaultSimilarColorThreshold,
      );
      expect(dedup.length, equals(3));
      final hasOliveA = dedup.containsKey((128 << 16) | (96 << 8) | 0);
      final hasOliveB = dedup.containsKey((128 << 16) | (96 << 8) | 32);
      expect(hasOliveA ^ hasOliveB, isTrue,
          reason: 'Exactly one olive shade should be chosen, preventing duplicates');

      // The 3rd slot is now available for both red and blue!
      expect(dedup.containsKey((192 << 16) | (0 << 8) | 0), isTrue);
      expect(dedup.containsKey((0 << 16) | (0 << 8) | 192), isTrue);
    });

    test('ConverterService.convert deduplicates minor color differences by default', () {
      final converter = ConverterService();
      final image = img.Image(width: 32, height: 32);

      // Dominant olive backgrounds with slight shade variations
      for (var y = 0; y < 32; y++) {
        for (var x = 0; x < 32; x++) {
          if (x < 16 && y < 16) {
            image.setPixelRgb(x, y, 144, 112, 16); // Olive 1
          } else if (x >= 16 && y < 16) {
            image.setPixelRgb(x, y, 144, 112, 48); // Olive 2 (near duplicate)
          } else {
            image.setPixelRgb(x, y, 30, 120, 200); // Blue accent
          }
        }
      }
      final bytes = Uint8List.fromList(img.encodePng(image));

      // With default deduplicateColors = true
      final artWithDedup = converter.convert(
        bytes: bytes,
        id: 'art_dedup',
        name: 'Deduplicated Art',
        gridWidth: 16,
        gridHeight: 16,
        maxColors: 8,
      );

      // Similar pairs in audit should be 0 because duplicate was prevented at source
      final similarPairs =
          ConverterService.findSimilarColorPairs(artWithDedup);
      expect(similarPairs, isEmpty,
          reason: 'Quantization gating eliminated near-duplicates from the palette');

      // Without deduplicateColors (false)
      final artNoDedup = converter.convert(
        bytes: bytes,
        id: 'art_no_dedup',
        name: 'No Dedup Art',
        gridWidth: 16,
        gridHeight: 16,
        maxColors: 8,
        deduplicateColors: false,
      );

      final pairsNoDedup =
          ConverterService.findSimilarColorPairs(artNoDedup);
      expect(pairsNoDedup.length, equals(1),
          reason: 'Without deduplication, near duplicate olive pair appears');
    });

    test('ConverterService.mergeSimilar cleans up existing similar color pairs', () {
      final art = PixelArt(
        id: 'art_merge_test',
        name: 'Merge Test',
        category: 'test',
        gridWidth: 4,
        gridHeight: 4,
        grid: [
          [1, 1, 2, 2],
          [1, 1, 2, 2],
          [3, 3, 3, 3],
          [3, 3, 3, 3],
        ],
        colorMap: {
          1: const Color(0xFF907010), // Olive A
          2: const Color(0xFF907030), // Olive B (ΔE ≈ 50.0)
          3: const Color(0xFF1E78C8), // Blue (distinct)
        },
        difficulty: 1,
      );

      // Verify pair is detected
      final pairs = ConverterService.findSimilarColorPairs(art);
      expect(pairs.length, equals(1));
      expect(pairs.first.colorA, equals(1));
      expect(pairs.first.colorB, equals(2));

      // Auto-merge similar colors
      final merged = ConverterService.mergeSimilar(
        art,
        ConverterService.defaultSimilarColorThreshold,
      );

      expect(merged.colorMap.length, equals(2),
          reason: 'Olive pair should be merged into a single color');
      final remainingPairs = ConverterService.findSimilarColorPairs(merged);
      expect(remainingPairs, isEmpty);
    });
  });
}
