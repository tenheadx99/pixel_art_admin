import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'art_preview_painter.dart';

/// [ArtPreviewPainter] variant that dims every cell not painted with
/// [highlightedColor] — used by the preview dialog's palette inspector and
/// the artwork editor to show where a color lives on the grid.
class HighlightedArtPreviewPainter extends ArtPreviewPainter {
  final int? highlightedColor;

  HighlightedArtPreviewPainter({
    required super.art,
    super.gemStyle = false,
    this.highlightedColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (highlightedColor == null) {
      super.paint(canvas, size);
      return;
    }

    final cacheable = !art.id.startsWith('preview') && art.id.isNotEmpty;
    if (!cacheable) {
      paintContent(canvas, size);
      return;
    }

    final w = size.width.round();
    final h = size.height.round();
    if (w <= 0 || h <= 0) return;

    final key = '${art.id}_${w}x${h}_${dimmed}_${gemStyle}_hl_$highlightedColor';
    final cached = ArtPreviewPainter.getCachedImage(key);
    if (cached != null) {
      canvas.drawImageRect(
        cached,
        Rect.fromLTWH(0, 0, cached.width.toDouble(), cached.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.low,
      );
      return;
    }

    final recorder = ui.PictureRecorder();
    paintContent(Canvas(recorder), size);
    final picture = recorder.endRecording();

    ui.Image? image;
    try {
      image = picture.toImageSync(w, h);
    } catch (_) {
      // Fallback if toImageSync is unsupported
    }

    if (image != null) {
      picture.dispose();
      ArtPreviewPainter.putCachedImage(key, image);
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.low,
      );
    } else {
      canvas.drawPicture(picture);
      picture.dispose();
    }
  }

  @override
  void paintContent(Canvas canvas, Size size) {
    if (highlightedColor == null) {
      super.paintContent(canvas, size);
      return;
    }

    final cellWidth = size.width / art.gridWidth;
    final cellHeight = size.height / art.gridHeight;
    final halfCw = cellWidth / 2;
    final halfCh = cellHeight / 2;

    if (gemStyle) {
      final paint = Paint()..style = PaintingStyle.fill;
      final radius = (cellWidth < cellHeight ? cellWidth : cellHeight) * 0.45;
      final resolvedColors = <int, Color>{};
      for (final entry in art.colorMap.entries) {
        final isMatch = entry.key == highlightedColor;
        resolvedColors[entry.key] =
            isMatch ? entry.value : entry.value.withAlpha(40);
      }

      for (var y = 0; y < art.gridHeight; y++) {
        final row = art.grid[y];
        final cy = y * cellHeight + halfCh;
        for (var x = 0; x < art.gridWidth; x++) {
          final colorIndex = row[x];
          if (colorIndex <= 0) continue;
          final color = resolvedColors[colorIndex];
          if (color == null) continue;
          paint.color = color;
          canvas.drawCircle(Offset(x * cellWidth + halfCw, cy), radius, paint);
        }
      }
      return;
    }

    // Flat rendering: pre-resolve effective colors so we don't compute withAlpha
    // or lookups inside the cell loop.
    final effectivePalette = <int, int>{};
    for (final entry in art.colorMap.entries) {
      final isMatch = entry.key == highlightedColor;
      final effective = isMatch ? entry.value : entry.value.withAlpha(40);
      effectivePalette[entry.key] = effective.toARGB32();
    }

    final batches = <int, List<double>>{};
    for (var r = 0; r < art.gridHeight; r++) {
      final row = art.grid[r];
      final y = r * cellHeight + halfCh;
      for (var c = 0; c < art.gridWidth; c++) {
        final val = row[c];
        if (val <= 0) continue;
        final colorKey = effectivePalette[val];
        if (colorKey == null || colorKey == 0) continue;

        final list = (batches[colorKey] ??= <double>[]);
        list.add(c * cellWidth + halfCw);
        list.add(y);
      }
    }

    final paint = Paint()
      ..strokeCap = StrokeCap.square
      ..strokeWidth = math.max(cellWidth, cellHeight) + 0.1;
    for (final entry in batches.entries) {
      paint.color = Color(entry.key);
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(entry.value),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant ArtPreviewPainter oldDelegate) =>
      super.shouldRepaint(oldDelegate) ||
      (oldDelegate is! HighlightedArtPreviewPainter) ||
      oldDelegate.highlightedColor != highlightedColor;
}

/// Light checkerboard — the universal "this area is transparent" backdrop
/// painted behind artwork canvases.
class CheckerboardPainter extends CustomPainter {
  const CheckerboardPainter();

  static const double _cell = 10.0;

  @override
  void paint(Canvas canvas, Size size) {
    final light = Paint()..color = const Color(0xFFF5F5F7);
    final dark = Paint()..color = const Color(0xFFE3E3E8);
    canvas.drawRect(Offset.zero & size, light);
    for (var y = 0; y * _cell < size.height; y++) {
      for (var x = 0; x * _cell < size.width; x++) {
        if ((x + y).isEven) continue;
        canvas.drawRect(
            Rect.fromLTWH(x * _cell, y * _cell, _cell, _cell), dark);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CheckerboardPainter oldDelegate) => false;
}
