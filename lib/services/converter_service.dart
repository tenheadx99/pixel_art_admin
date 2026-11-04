import 'dart:math' as math;
import 'dart:ui' show Color, Rect;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../core/models/pixel_art.dart';
import '../core/services/image_processing_service.dart';

enum DitherMode {
  none('None (Flat)'),
  floydSteinberg('Floyd-Steinberg (Smooth)'),
  bayer('Bayer (Retro)');

  final String label;
  const DitherMode(this.label);
}

/// Converts an uploaded image into a [PixelArt] with the exact same pipeline
/// as the app's photo importer and tool/build_artworks.py, with optional
/// Floyd-Steinberg and Bayer dithering and smart edge-inward background removal.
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
    double saturation = 0.0,
    String category = 'General',
    int difficulty = 1,
    bool isPremium = false,
    int? diamondCost,
    DateTime? availableFrom,
    DateTime? availableUntil,
    bool removeWhiteBackground = false,
    bool floodFillBackground = true,
    double bgTolerance = 25.0,
    double outlineBoost = 0.0,
    DitherMode ditherMode = DitherMode.none,
    double ditherIntensity = 0.8,
    int partsX = 1,
    int partsY = 1,
    bool deduplicateColors = true,
    double deduplicateThreshold = defaultSimilarColorThreshold,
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
    if (brightness != 0.0 || contrast != 0.0 || saturation != 0.0) {
      source = img.adjustColor(
        source,
        brightness: 1.0 + brightness,
        contrast: 1.0 + contrast,
        saturation: 1.0 + saturation,
      );
    }
    if (outlineBoost > 0.0) {
      source = _applyOutlineBoost(source, outlineBoost);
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
      source = _stripBackground(
        source,
        floodFill: floodFillBackground,
        tolerance: bgTolerance,
      );
    }

    final scaled = removeWhiteBackground
        ? _downscaleAlphaWeighted(source, gridWidth, gridHeight)
        : _processor.downscaleToGrid(source, gridWidth, gridHeight);
    final quantized = _processor.quantizeColors(
      scaled,
      maxColors,
      minDistance: deduplicateColors ? deduplicateThreshold : 0.0,
    );
    final grid = _buildGrid(scaled, quantized, ditherMode, ditherIntensity);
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
      availableFrom: availableFrom,
      availableUntil: availableUntil,
      partsX: partsX,
      partsY: partsY,
    );
  }

  /// Builds the grid of color indices using either flat nearest-neighbor
  /// quantization or dithering.
  List<List<int>> _buildGrid(
    img.Image image,
    Map<int, int> quantizedMap,
    DitherMode mode,
    double intensity,
  ) {
    if (mode == DitherMode.none || intensity <= 0) {
      return _processor.buildGridFromImage(image, quantizedMap);
    }
    if (mode == DitherMode.floydSteinberg) {
      return _buildGridFloydSteinberg(image, quantizedMap, intensity);
    }
    return _buildGridBayer(image, quantizedMap, intensity);
  }

  /// Floyd-Steinberg error diffusion dithering: distributes quantization error
  /// to neighboring cells (7/16 right, 3/16 down-left, 5/16 down, 1/16 down-right).
  List<List<int>> _buildGridFloydSteinberg(
    img.Image image,
    Map<int, int> quantizedMap,
    double intensity,
  ) {
    final w = image.width;
    final h = image.height;
    final grid = List.generate(h, (_) => List.filled(w, 0));

    final paletteColors = <({int r, int g, int b, int number})>[];
    for (final entry in quantizedMap.entries) {
      final key = entry.key;
      paletteColors.add((
        r: (key >> 16) & 0xFF,
        g: (key >> 8) & 0xFF,
        b: key & 0xFF,
        number: entry.value,
      ));
    }
    if (paletteColors.isEmpty) return grid;

    final rBuf = List.generate(h, (_) => Float64List(w));
    final gBuf = List.generate(h, (_) => Float64List(w));
    final bBuf = List.generate(h, (_) => Float64List(w));

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = image.getPixel(x, y);
        rBuf[y][x] = p.r.toDouble();
        gBuf[y][x] = p.g.toDouble();
        bBuf[y][x] = p.b.toDouble();
      }
    }

    final factor = intensity.clamp(0.0, 1.0);

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = image.getPixel(x, y);
        if (p.a < 128) {
          grid[y][x] = 0;
          continue;
        }

        final curR = rBuf[y][x].clamp(0.0, 255.0);
        final curG = gBuf[y][x].clamp(0.0, 255.0);
        final curB = bBuf[y][x].clamp(0.0, 255.0);

        var bestNum = paletteColors.first.number;
        var bestPalR = paletteColors.first.r;
        var bestPalG = paletteColors.first.g;
        var bestPalB = paletteColors.first.b;
        var bestDist = double.infinity;

        for (final pal in paletteColors) {
          final dr = curR - pal.r;
          final dg = curG - pal.g;
          final db = curB - pal.b;
          final d = dr * dr + dg * dg + db * db;
          if (d < bestDist) {
            bestDist = d;
            bestNum = pal.number;
            bestPalR = pal.r;
            bestPalG = pal.g;
            bestPalB = pal.b;
          }
        }

        grid[y][x] = bestNum;

        final errR = (curR - bestPalR) * factor;
        final errG = (curG - bestPalG) * factor;
        final errB = (curB - bestPalB) * factor;

        void distribute(int nx, int ny, double weight) {
          if (nx >= 0 && nx < w && ny >= 0 && ny < h) {
            if (image.getPixel(nx, ny).a >= 128) {
              rBuf[ny][nx] += errR * weight;
              gBuf[ny][nx] += errG * weight;
              bBuf[ny][nx] += errB * weight;
            }
          }
        }

        distribute(x + 1, y, 7.0 / 16.0);
        distribute(x - 1, y + 1, 3.0 / 16.0);
        distribute(x, y + 1, 5.0 / 16.0);
        distribute(x + 1, y + 1, 1.0 / 16.0);
      }
    }

    return grid;
  }

  static const List<List<double>> _bayerMatrix4x4 = [
    [0.0 / 16.0, 8.0 / 16.0, 2.0 / 16.0, 10.0 / 16.0],
    [12.0 / 16.0, 4.0 / 16.0, 14.0 / 16.0, 6.0 / 16.0],
    [3.0 / 16.0, 11.0 / 16.0, 1.0 / 16.0, 9.0 / 16.0],
    [15.0 / 16.0, 7.0 / 16.0, 13.0 / 16.0, 5.0 / 16.0],
  ];

  /// Bayer 4x4 matrix ordered dithering: produces clean, retro crosshatching.
  List<List<int>> _buildGridBayer(
    img.Image image,
    Map<int, int> quantizedMap,
    double intensity,
  ) {
    final w = image.width;
    final h = image.height;
    final grid = List.generate(h, (_) => List.filled(w, 0));

    final paletteColors = <({int r, int g, int b, int number})>[];
    for (final entry in quantizedMap.entries) {
      final key = entry.key;
      paletteColors.add((
        r: (key >> 16) & 0xFF,
        g: (key >> 8) & 0xFF,
        b: key & 0xFF,
        number: entry.value,
      ));
    }
    if (paletteColors.isEmpty) return grid;

    final spread = 32.0 * intensity.clamp(0.0, 1.0);

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = image.getPixel(x, y);
        if (p.a < 128) {
          grid[y][x] = 0;
          continue;
        }

        final bayerVal = _bayerMatrix4x4[y % 4][x % 4] - 0.5;
        final offset = bayerVal * spread;

        final curR = (p.r.toDouble() + offset).clamp(0.0, 255.0);
        final curG = (p.g.toDouble() + offset).clamp(0.0, 255.0);
        final curB = (p.b.toDouble() + offset).clamp(0.0, 255.0);

        var bestNum = paletteColors.first.number;
        var bestDist = double.infinity;

        for (final pal in paletteColors) {
          final dr = curR - pal.r;
          final dg = curG - pal.g;
          final db = curB - pal.b;
          final d = dr * dr + dg * dg + db * db;
          if (d < bestDist) {
            bestDist = d;
            bestNum = pal.number;
          }
        }

        grid[y][x] = bestNum;
      }
    }

    return grid;
  }

  /// Detects the dominant background color by sampling corners, edge midpoints,
  /// and quarter-points along all four borders.
  ({int r, int g, int b}) _detectBackgroundColor(img.Image source) {
    final w = source.width, h = source.height;
    final points = <(int, int)>[
      // corners
      (0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1),
      // edge midpoints
      (w ~/ 2, 0), (w ~/ 2, h - 1), (0, h ~/ 2), (w - 1, h ~/ 2),
      // edge quarter-points
      (w ~/ 4, 0), (3 * w ~/ 4, 0),
      (w ~/ 4, h - 1), (3 * w ~/ 4, h - 1),
      (0, h ~/ 4), (0, 3 * h ~/ 4),
      (w - 1, h ~/ 4), (w - 1, 3 * h ~/ 4),
    ];

    // Group sampled pixels into coarse 32-step color buckets.
    final buckets = <int, List<(int, int, int)>>{};
    for (final (px, py) in points) {
      final cx = px.clamp(0, w - 1);
      final cy = py.clamp(0, h - 1);
      final p = source.getPixel(cx, cy);
      final r = p.r.toInt(), g = p.g.toInt(), b = p.b.toInt();
      final key = ((r ~/ 32) << 16) | ((g ~/ 32) << 8) | (b ~/ 32);
      (buckets[key] ??= []).add((r, g, b));
    }

    // Average the colors in the largest bucket.
    var best = buckets.values.first;
    for (final bucket in buckets.values) {
      if (bucket.length > best.length) best = bucket;
    }
    var rS = 0, gS = 0, bS = 0;
    for (final (r, g, b) in best) {
      rS += r;
      gS += g;
      bS += b;
    }
    final n = best.length;
    return (r: rS ~/ n, g: gS ~/ n, b: bS ~/ n);
  }

  /// Strips background pixels into transparent cells using auto-detected
  /// background color and perceptual Euclidean RGB distance.
  /// When [floodFill] is true, only pixels contiguous with the outer image
  /// borders are stripped (8-connected), preserving interior regions of
  /// similar color (eyes, shirts, logos). Edge pixels receive feathered
  /// alpha for smoother boundaries.
  img.Image _stripBackground(
    img.Image source, {
    bool floodFill = true,
    double tolerance = 25.0,
  }) {
    final out = source.numChannels < 4
        ? source.convert(numChannels: 4)
        : img.Image.from(source);
    final w = out.width;
    final h = out.height;

    // Auto-detect background color from edge/corner samples.
    final bg = _detectBackgroundColor(source);
    final tolSq = tolerance * tolerance;

    double distSq(img.Pixel p) {
      final dr = p.r.toInt() - bg.r;
      final dg = p.g.toInt() - bg.g;
      final db = p.b.toInt() - bg.b;
      return (dr * dr + dg * dg + db * db).toDouble();
    }

    bool isBackground(img.Pixel p) => distSq(p) <= tolSq;

    /// Feathered alpha: core background (≤60 % of tolerance) is fully
    /// transparent; the 60 %–100 % band fades linearly from 0→255.
    int featheredAlpha(img.Pixel p) {
      final d = distSq(p);
      if (d <= tolSq * 0.36) return 0; // 0.6² = 0.36
      final t = ((d - tolSq * 0.36) / (tolSq * 0.64)).clamp(0.0, 1.0);
      return (t * 255).round();
    }

    void strip(int x, int y) {
      final p = out.getPixel(x, y);
      final alpha = featheredAlpha(p);
      out.setPixelRgba(x, y, p.r.toInt(), p.g.toInt(), p.b.toInt(), alpha);
    }

    if (!floodFill) {
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (isBackground(out.getPixel(x, y))) strip(x, y);
        }
      }
      return out;
    }

    // 8-connected flood fill from the image borders.
    final visited = List.generate(h, (_) => Uint8List(w));
    final queueX = <int>[];
    final queueY = <int>[];

    void enqueue(int x, int y) {
      if (x < 0 || x >= w || y < 0 || y >= h) return;
      if (visited[y][x] != 0) return;
      visited[y][x] = 1;
      if (isBackground(out.getPixel(x, y))) {
        queueX.add(x);
        queueY.add(y);
        strip(x, y);
      }
    }

    // Seed all border pixels.
    for (var x = 0; x < w; x++) {
      enqueue(x, 0);
      enqueue(x, h - 1);
    }
    for (var y = 1; y < h - 1; y++) {
      enqueue(0, y);
      enqueue(w - 1, y);
    }

    var head = 0;
    while (head < queueX.length) {
      final cx = queueX[head];
      final cy = queueY[head];
      head++;

      // Cardinal directions
      enqueue(cx + 1, cy);
      enqueue(cx - 1, cy);
      enqueue(cx, cy + 1);
      enqueue(cx, cy - 1);
      // Diagonal directions
      enqueue(cx + 1, cy + 1);
      enqueue(cx - 1, cy - 1);
      enqueue(cx + 1, cy - 1);
      enqueue(cx - 1, cy + 1);
    }

    return out;
  }

  /// Enhances edge sharpness and dark outlines prior to downscaling/quantization.
  /// This prevents character outlines, text, and fine line art from washing out
  /// or blurring into muddy intermediate colors.
  img.Image _applyOutlineBoost(img.Image source, double boost) {
    final w = source.width;
    final h = source.height;
    if (w < 3 || h < 3) return source;

    final out = img.Image.from(source);
    final factor = boost.clamp(0.0, 1.0);

    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final p = source.getPixel(x, y);
        if (p.a < 128) continue;

        // 4-neighbor cross luminance
        final up = source.getPixel(x, y - 1);
        final down = source.getPixel(x, y + 1);
        final left = source.getPixel(x - 1, y);
        final right = source.getPixel(x + 1, y);

        final lum = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
        final neighborLum = (0.299 * (up.r + down.r + left.r + right.r) +
                0.587 * (up.g + down.g + left.g + right.g) +
                0.114 * (up.b + down.b + left.b + right.b)) /
            4.0;

        final diff = lum - neighborLum;
        // If center is significantly darker than neighbors, boost darkness (dark outline enhancement)
        if (diff < -15) {
          final darkMult = (1.0 - factor * 0.55).clamp(0.2, 1.0);
          final r = (p.r * darkMult).round().clamp(0, 255);
          final g = (p.g * darkMult).round().clamp(0, 255);
          final b = (p.b * darkMult).round().clamp(0, 255);
          out.setPixelRgba(x, y, r, g, b, p.a.toInt());
        } else if (diff > 15) {
          // If center is brighter than dark edges, keep contrast crisp
          final brightBoost = (1.0 + factor * 0.25).clamp(1.0, 1.35);
          final r = (p.r * brightBoost).round().clamp(0, 255);
          final g = (p.g * brightBoost).round().clamp(0, 255);
          final b = (p.b * brightBoost).round().clamp(0, 255);
          out.setPixelRgba(x, y, r, g, b, p.a.toInt());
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

  /// Default perceptual distance threshold (Redmean metric) below which two
  /// colors are considered visually indistinguishable.
  static const double defaultSimilarColorThreshold = 55.0;

  /// Perceptual distance between two colors using the human-eye weighted
  /// Redmean color distance metric (0..~765).
  static double colorDistance(Color a, Color b) {
    final r1 = (a.r * 255.0).round();
    final g1 = (a.g * 255.0).round();
    final b1 = (a.b * 255.0).round();
    final r2 = (b.r * 255.0).round();
    final g2 = (b.g * 255.0).round();
    final b2 = (b.b * 255.0).round();
    final rgbA = (r1 << 16) | (g1 << 8) | b1;
    final rgbB = (r2 << 16) | (g2 << 8) | b2;
    return ImageProcessingService.redmeanDistance(rgbA, rgbB);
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

  /// Counts isolated "orphan" single pixels (cells with 0 matching orthogonal
  /// neighbors). In color-by-number games, stray orphans make hunting tedious.
  static int countOrphanPixels(PixelArt art) {
    final h = art.gridHeight;
    final w = art.gridWidth;
    var count = 0;
    for (var y = 0; y < h; y++) {
      final row = art.grid[y];
      for (var x = 0; x < w; x++) {
        final val = row[x];
        if (val <= 0) continue;
        var hasMatchingNeighbor = false;
        if (x > 0 && row[x - 1] == val) hasMatchingNeighbor = true;
        if (!hasMatchingNeighbor && x < w - 1 && row[x + 1] == val) {
          hasMatchingNeighbor = true;
        }
        if (!hasMatchingNeighbor && y > 0 && art.grid[y - 1][x] == val) {
          hasMatchingNeighbor = true;
        }
        if (!hasMatchingNeighbor && y < h - 1 && art.grid[y + 1][x] == val) {
          hasMatchingNeighbor = true;
        }
        if (!hasMatchingNeighbor) {
          count++;
        }
      }
    }
    return count;
  }

  /// Automatically eliminates isolated single 1x1 orphan pixels by folding them
  /// into the dominant surrounding neighbor color.
  static PixelArt despeckle(PixelArt art, {int passes = 1}) {
    var currentGrid = [
      for (final row in art.grid) List<int>.from(row),
    ];
    final h = art.gridHeight;
    final w = art.gridWidth;

    for (var pass = 0; pass < passes; pass++) {
      var changed = false;
      final nextGrid = [
        for (final row in currentGrid) List<int>.from(row),
      ];

      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final val = currentGrid[y][x];
          if (val <= 0) continue;

          // Check orthogonal neighbors
          var matchingOrthogonal = 0;
          if (x > 0 && currentGrid[y][x - 1] == val) matchingOrthogonal++;
          if (x < w - 1 && currentGrid[y][x + 1] == val) matchingOrthogonal++;
          if (y > 0 && currentGrid[y - 1][x] == val) matchingOrthogonal++;
          if (y < h - 1 && currentGrid[y + 1][x] == val) matchingOrthogonal++;

          if (matchingOrthogonal == 0) {
            // Isolated single pixel! Find dominant neighbor among orthogonal + diagonal
            final neighborCounts = <int, int>{};
            void addNeighbor(int nx, int ny) {
              if (nx >= 0 && nx < w && ny >= 0 && ny < h) {
                final nVal = currentGrid[ny][nx];
                if (nVal > 0 && nVal != val) {
                  neighborCounts[nVal] = (neighborCounts[nVal] ?? 0) + 1;
                }
              }
            }

            addNeighbor(x - 1, y);
            addNeighbor(x + 1, y);
            addNeighbor(x, y - 1);
            addNeighbor(x, y + 1);

            // If empty or tied, check diagonal neighbors
            if (neighborCounts.isEmpty) {
              addNeighbor(x - 1, y - 1);
              addNeighbor(x + 1, y - 1);
              addNeighbor(x - 1, y + 1);
              addNeighbor(x + 1, y + 1);
            }

            if (neighborCounts.isNotEmpty) {
              var dominant = val;
              var maxCount = 0;
              for (final entry in neighborCounts.entries) {
                if (entry.value > maxCount) {
                  maxCount = entry.value;
                  dominant = entry.key;
                }
              }
              if (dominant != val) {
                nextGrid[y][x] = dominant;
                changed = true;
              }
            }
          }
        }
      }

      currentGrid = nextGrid;
      if (!changed) break;
    }

    return art.copyWithGrid(grid: currentGrid);
  }

  /// Identifies distinct palette pairs whose visual distance is below [threshold],
  /// which can confuse players trying to distinguish numbers on mobile screens.
  static List<({int colorA, int colorB, double distance})> findSimilarColorPairs(
    PixelArt art, {
    double threshold = defaultSimilarColorThreshold,
  }) {
    final pairs = <({int colorA, int colorB, double distance})>[];
    final numbers = art.colorMap.keys.toList()..sort();
    for (var i = 0; i < numbers.length; i++) {
      for (var j = i + 1; j < numbers.length; j++) {
        final a = numbers[i];
        final b = numbers[j];
        final colA = art.colorMap[a]!;
        final colB = art.colorMap[b]!;
        final d = colorDistance(colA, colB);
        if (d <= threshold) {
          pairs.add((colorA: a, colorB: b, distance: d));
        }
      }
    }
    return pairs;
  }

  /// Estimates gameplay metrics (estimated play time in minutes and suggested difficulty).
  static ({int minMinutes, int maxMinutes, int suggestedDifficulty}) estimatePlayability(
      PixelArt art) {
    final cells = art.fillableCells;
    final colors = art.colorCount;

    final minMinutes = math.max(1, (cells / 150).round());
    final maxMinutes = math.max(1, (cells / 85).round());

    final int difficulty;
    if (cells <= 900 && colors <= 12) {
      difficulty = 1; // Easy
    } else if (cells <= 2800 && colors <= 22) {
      difficulty = 2; // Medium
    } else {
      difficulty = 3; // Hard
    }

    return (
      minMinutes: minMinutes,
      maxMinutes: maxMinutes,
      suggestedDifficulty: difficulty,
    );
  }
}

