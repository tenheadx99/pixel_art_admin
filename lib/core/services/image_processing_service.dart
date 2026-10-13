import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;

/// Mirror of the app's ImageProcessingService (pixel_art_app/lib/data/
/// services/image_processing_service.dart). The quantization here MUST stay
/// identical to the app's photo importer and tool/build_artworks.py so
/// admin-published artwork is pixel-identical to locally built artwork:
/// BOX/average downscale, 32-step per-channel quantization, top-N colors,
/// alpha < 128 = empty cell, +16 half-step brightening when mapping back.
class ImageProcessingService {
  /// Calculates the perceptual difference between two RGB colors (0xRRGGBB)
  /// using the human-eye weighted Redmean color distance metric.
  static double redmeanDistance(int rgbA, int rgbB) {
    final r1 = (rgbA >> 16) & 0xFF;
    final g1 = (rgbA >> 8) & 0xFF;
    final b1 = rgbA & 0xFF;

    final r2 = (rgbB >> 16) & 0xFF;
    final g2 = (rgbB >> 8) & 0xFF;
    final b2 = rgbB & 0xFF;

    final rMean = (r1 + r2) / 2.0;
    final dr = (r1 - r2).toDouble();
    final dg = (g1 - g2).toDouble();
    final db = (b1 - b2).toDouble();

    final weightR = 2.0 + (rMean / 256.0);
    const weightG = 4.0;
    final weightB = 2.0 + ((255.0 - rMean) / 256.0);

    return math.sqrt(weightR * dr * dr + weightG * dg * dg + weightB * db * db);
  }

  Future<ui.Image> decodeImageBytes(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  img.Image loadImageFromBytes(Uint8List bytes) {
    return img.decodeImage(bytes)!;
  }

  Future<img.Image> loadImageFromAsset(String path) async {
    final data = await rootBundle.load(path);
    final bytes = data.buffer.asUint8List();
    return img.decodeImage(bytes)!;
  }

  img.Image downscaleToGrid(img.Image source, int gridWidth, int gridHeight) {
    return img.copyResize(
      source,
      width: gridWidth,
      height: gridHeight,
      interpolation: img.Interpolation.average,
    );
  }

  Map<int, int> quantizeColors(
    img.Image image,
    int maxColors, {
    double minDistance = 0.0,
  }) {
    final colorCounts = <int, int>{};
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final pixel = image.getPixel(x, y);
        final r = pixel.r.toInt();
        final g = pixel.g.toInt();
        final b = pixel.b.toInt();
        final a = pixel.a.toInt();
        if (a < 128) continue;
        final quantized =
            _quantizeChannel(r) << 16 |
            _quantizeChannel(g) << 8 |
            _quantizeChannel(b);
        colorCounts[quantized] = (colorCounts[quantized] ?? 0) + 1;
      }
    }
    final sorted = colorCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final topColors = <MapEntry<int, int>>[];
    for (final entry in sorted) {
      final color = entry.key;
      if (minDistance > 0 && topColors.isNotEmpty) {
        final isDuplicate = topColors.any((selected) =>
            redmeanDistance(selected.key, color) < minDistance);
        if (isDuplicate) continue;
      }
      topColors.add(entry);
      if (topColors.length == maxColors) break;
    }

    // Fallback: If image has fewer distinct colors under the threshold,
    // take from sorted to ensure palette is not empty.
    if (topColors.isEmpty) {
      topColors.addAll(sorted.take(maxColors));
    }

    final colorMap = <int, int>{};
    for (var i = 0; i < topColors.length; i++) {
      colorMap[topColors[i].key] = i + 1;
    }
    return colorMap;
  }

  int _quantizeChannel(int value) {
    return (value ~/ 32) * 32;
  }

  List<List<int>> buildGridFromImage(img.Image image, Map<int, int> colorMap) {
    final grid = List.generate(
      image.height,
      (_) => List.filled(image.width, 0),
    );
    // Opaque pixels whose quantized color missed the top-N palette map to
    // the NEAREST kept color instead of an empty cell — otherwise busy
    // photos at low color counts get speckled with holes.
    final nearestCache = <int, int>{};
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final pixel = image.getPixel(x, y);
        final r = pixel.r.toInt();
        final g = pixel.g.toInt();
        final b = pixel.b.toInt();
        final a = pixel.a.toInt();
        if (a < 128) {
          grid[y][x] = 0;
          continue;
        }
        final quantized =
            _quantizeChannel(r) << 16 |
            _quantizeChannel(g) << 8 |
            _quantizeChannel(b);
        grid[y][x] = colorMap[quantized] ??
            nearestCache.putIfAbsent(
                quantized, () => _nearestColorNumber(colorMap, quantized));
      }
    }
    return grid;
  }

  int _nearestColorNumber(Map<int, int> colorMap, int quantized) {
    var best = 0;
    var bestDist = double.infinity;
    for (final entry in colorMap.entries) {
      final dist = redmeanDistance(quantized, entry.key);
      if (dist < bestDist) {
        bestDist = dist;
        best = entry.value;
      }
    }
    return best;
  }

  Map<int, ui.Color> buildColorMap(Map<int, int> quantizedMap) {
    final result = <int, ui.Color>{};
    for (final entry in quantizedMap.entries) {
      final r = (entry.key >> 16) & 0xFF;
      final g = (entry.key >> 8) & 0xFF;
      final b = entry.key & 0xFF;
      result[entry.value] = ui.Color.fromARGB(255, r + 16, g + 16, b + 16);
    }
    return result;
  }
}
