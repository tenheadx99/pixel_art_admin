import 'dart:math' as math;
import 'dart:ui' show Color, Rect;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../core/models/pixel_art.dart';
import '../core/services/image_processing_service.dart';

/// Converts an uploaded image into a [PixelArt] with the exact same pipeline
/// as the app's photo importer and tool/build_artworks.py.
///
/// Runs on the main thread — `compute` is a no-op on Flutter web. A 128-cap
/// on grid size plus a pre-shrink of huge sources keeps the stall short; the
/// UI debounces slider changes and shows a busy indicator.
class ConverterService {
  final ImageProcessingService _processor = ImageProcessingService();

  /// Sources above this edge length are pre-shrunk before quantization; the
  /// grid downscale below makes finer detail unobservable anyway.
  static const int _maxSourceEdge = 1024;

  PixelArt convert({
    required Uint8List bytes,
    required String id,
    required String name,
    required int gridWidth,
    required int gridHeight,
    required int maxColors,
    Rect? cropRect,
    double brightness = 0.0,
    double contrast = 0.0,
    String category = 'General',
    int difficulty = 1,
    bool isPremium = false,
    int? diamondCost,
    bool removeWhiteBackground = false,
    int partsX = 1,
    int partsY = 1,
  }) {
    // Decode here (not via the mirrored ImageProcessingService, whose `!`
    // would surface as a cryptic null-check error) so bad files fail clearly.
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const FormatException(
          'Unsupported or corrupt image — use a PNG or JPG file.');
    }
    var source = decoded;
    if (cropRect != null) {
      final cropX = (cropRect.left * source.width).round().clamp(0, source.width - 1);
      final cropY = (cropRect.top * source.height).round().clamp(0, source.height - 1);
      final cropW = (cropRect.width * source.width).round().clamp(1, source.width - cropX);
      final cropH = (cropRect.height * source.height).round().clamp(1, source.height - cropY);
      source = img.copyCrop(source, x: cropX, y: cropY, width: cropW, height: cropH);
    }
    if (brightness != 0.0 || contrast != 0.0) {
      source = img.adjustColor(
        source,
        brightness: 1.0 + brightness,
        contrast: 1.0 + contrast,
      );
    }
    if (source.width > _maxSourceEdge || source.height > _maxSourceEdge) {
      final landscape = source.width >= source.height;
      source = img.copyResize(
        source,
        width: landscape ? _maxSourceEdge : null,
        height: landscape ? null : _maxSourceEdge,
        interpolation: img.Interpolation.average,
      );
    }

    // Center-crop the source to the target grid's aspect ratio, so the
    // downscale never distorts (portrait/landscape presets included).
    final targetAR = gridWidth / gridHeight;
    final cropW = source.width < source.height * targetAR
        ? source.width
        : (source.height * targetAR).round().clamp(1, source.width);
    final cropH = source.height < source.width / targetAR
        ? source.height
        : (source.width / targetAR).round().clamp(1, source.height);
    if (cropW != source.width || cropH != source.height) {
      source = img.copyCrop(
        source,
        x: (source.width - cropW) ~/ 2,
        y: (source.height - cropH) ~/ 2,
        width: cropW,
        height: cropH,
      );
    }

    // Strip after the pre-shrink (cheaper, same visual result) and use an
    // alpha-weighted downscale so stripped pixels contribute no color —
    // the shared plain-average downscale would smear their RGB into cells
    // along the artwork's edge (white fringe pixels).
    if (removeWhiteBackground) {
      source = _stripWhiteBackground(source);
    }

    final scaled = removeWhiteBackground
        ? _downscaleAlphaWeighted(source, gridWidth, gridHeight)
        : _processor.downscaleToGrid(source, gridWidth, gridHeight);
    final quantized = _processor.quantizeColors(scaled, maxColors);
    final grid = _processor.buildGridFromImage(scaled, quantized);
    final colorMap = _processor.buildColorMap(quantized);

    return PixelArt(
      id: id,
      name: name,
      gridWidth: gridWidth,
      gridHeight: gridHeight,
      grid: grid,
      colorMap: colorMap,
      category: category,
      difficulty: difficulty,
      isPremium: isPremium,
      diamondCost: diamondCost,
      partsX: partsX,
      partsY: partsY,
    );
  }

  /// Makes near-white pixels transparent — for JPGs and PNGs exported on a
  /// solid white canvas, so the background becomes empty cells instead of a
  /// giant white color region.
  img.Image _stripWhiteBackground(img.Image source) {
    // JPGs decode with 3 channels; setPixelRgba silently DROPS the alpha on
    // those, leaving "stripped" pixels opaque. Force an alpha channel first.
    final out = source.numChannels < 4
        ? source.convert(numChannels: 4)
        : img.Image.from(source);
    for (var y = 0; y < out.height; y++) {
      for (var x = 0; x < out.width; x++) {
        final p = out.getPixel(x, y);
        if (p.r >= 245 && p.g >= 245 && p.b >= 245) {
          out.setPixelRgba(x, y, 255, 255, 255, 0);
        }
      }
    }
    return out;
  }

  /// BOX-average downscale like the shared pipeline's, except RGB is weighted
  /// by alpha: fully transparent (stripped) pixels contribute no color, so
  /// cells along the artwork edge keep the subject's color instead of fading
  /// toward the stripped background (white/black fringe). Cell emptiness
  /// still uses the plain alpha average, matching the shared `a < 128` rule.
  img.Image _downscaleAlphaWeighted(img.Image src, int gridW, int gridH) {
    final out = img.Image(width: gridW, height: gridH, numChannels: 4);
    final dx = src.width / gridW;
    final dy = src.height / gridH;
    for (var y = 0; y < gridH; y++) {
      final sy1 = (y * dy).toInt();
      var sy2 = ((y + 1) * dy).toInt();
      if (sy2 == sy1) sy2++;
      for (var x = 0; x < gridW; x++) {
        final sx1 = (x * dx).toInt();
        var sx2 = ((x + 1) * dx).toInt();
        if (sx2 == sx1) sx2++;

        var r = 0.0, g = 0.0, b = 0.0, aSum = 0.0;
        var n = 0;
        for (var sy = sy1; sy < sy2 && sy < src.height; sy++) {
          for (var sx = sx1; sx < sx2 && sx < src.width; sx++) {
            final p = src.getPixel(sx, sy);
            final a = p.a.toDouble();
            r += p.r.toDouble() * a;
            g += p.g.toDouble() * a;
            b += p.b.toDouble() * a;
            aSum += a;
            n++;
          }
        }
        if (aSum <= 0 || n == 0) {
          out.setPixelRgba(x, y, 0, 0, 0, 0);
        } else {
          out.setPixelRgba(
            x,
            y,
            (r / aSum).round().clamp(0, 255),
            (g / aSum).round().clamp(0, 255),
            (b / aSum).round().clamp(0, 255),
            (aSum / n).round().clamp(0, 255),
          );
        }
      }
    }
    return out;
  }

  /// Repaints every [from] cell as [to] and drops [from] from the palette —
  /// the "merge similar colors" cleanup tool. Numbers may become sparse,
  /// which the app handles (it derives the palette from the grid).
  static PixelArt mergeColors(PixelArt art, int from, int to) {
    if (from == to || !art.colorMap.containsKey(to)) return art;
    final grid = [
      for (final row in art.grid)
        [for (final cell in row) cell == from ? to : cell],
    ];
    final colorMap = Map.of(art.colorMap)..remove(from);
    return art.copyWithGrid(grid: grid, colorMap: colorMap);
  }

  /// Reassigns palette number [number] to [newColor] — every cell painted
  /// with that number changes color; the grid itself is untouched.
  static PixelArt replaceColor(PixelArt art, int number, Color newColor) {
    if (!art.colorMap.containsKey(number)) return art;
    final colorMap = Map.of(art.colorMap)..[number] = newColor;
    return art.copyWithGrid(colorMap: colorMap);
  }

  /// Erases a palette color: its cells become empty (0) and the number is
  /// dropped from the palette. Numbers may become sparse, which the app
  /// handles.
  static PixelArt removeColor(PixelArt art, int number) {
    if (!art.colorMap.containsKey(number)) return art;
    final grid = [
      for (final row in art.grid)
        [for (final cell in row) cell == number ? 0 : cell],
    ];
    final colorMap = Map.of(art.colorMap)..remove(number);
    return art.copyWithGrid(grid: grid, colorMap: colorMap);
  }

  /// Cells painted per palette number. Palette keys with no cells report 0 —
  /// those are orphans left by edits, safe to remove.
  static Map<int, int> usageCounts(PixelArt art) {
    final counts = {for (final n in art.colorMap.keys) n: 0};
    for (final row in art.grid) {
      for (final cell in row) {
        if (cell > 0 && counts.containsKey(cell)) {
          counts[cell] = counts[cell]! + 1;
        }
      }
    }
    return counts;
  }

  /// Renumbers the palette densely 1..N (keeping relative order), dropping
  /// palette entries no cell uses. Purely cosmetic for the app — it derives
  /// its palette from the grid — but keeps admin palettes tidy after merges
  /// and removals.
  static PixelArt compactPalette(PixelArt art) {
    final used = art.usedNumbers.toList()..sort();
    // Already dense 1..N with no orphan palette entries — nothing to do.
    final alreadyCompact = art.colorMap.length == used.length &&
        used.length == (used.isEmpty ? 0 : used.last);
    if (alreadyCompact) return art;
    final remap = {for (final (i, n) in used.indexed) n: i + 1};
    final grid = [
      for (final row in art.grid)
        [for (final cell in row) cell == 0 ? 0 : (remap[cell] ?? 0)],
    ];
    final colorMap = {
      for (final n in used)
        if (art.colorMap[n] != null) remap[n]!: art.colorMap[n]!,
    };
    return art.copyWithGrid(grid: grid, colorMap: colorMap);
  }

  /// Distance between two colors in RGB space, 0..~441.
  static double colorDistance(Color a, Color b) {
    final dr = (a.r - b.r) * 255.0;
    final dg = (a.g - b.g) * 255.0;
    final db = (a.b - b.b) * 255.0;
    return math.sqrt(dr * dr + dg * dg + db * db);
  }

  /// Repeatedly merges the closest palette pair while their RGB distance is
  /// at or below [threshold], folding the less-used color into the more-used
  /// one. Returns the art unchanged when nothing is close enough.
  static PixelArt mergeSimilar(PixelArt art, double threshold) {
    var current = art;
    while (current.colorMap.length > 1) {
      final counts = usageCounts(current);
      final numbers = current.colorMap.keys.toList()..sort();
      var bestDist = double.infinity;
      int? bestA, bestB;
      for (var i = 0; i < numbers.length; i++) {
        for (var j = i + 1; j < numbers.length; j++) {
          final d = colorDistance(
            current.colorMap[numbers[i]]!,
            current.colorMap[numbers[j]]!,
          );
          if (d < bestDist) {
            bestDist = d;
            bestA = numbers[i];
            bestB = numbers[j];
          }
        }
      }
      if (bestA == null || bestB == null || bestDist > threshold) break;
      // Keep the color that covers more cells.
      final keep = (counts[bestA] ?? 0) >= (counts[bestB] ?? 0) ? bestA : bestB;
      final drop = keep == bestA ? bestB : bestA;
      current = mergeColors(current, drop, keep);
    }
    return current;
  }
}
