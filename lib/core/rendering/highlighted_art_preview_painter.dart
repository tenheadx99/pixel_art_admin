import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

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
    paintContent(canvas, size);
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
      for (var y = 0; y < art.gridHeight; y++) {
        final row = art.grid[y];
        final cy = y * cellHeight + halfCh;
        for (var x = 0; x < art.gridWidth; x++) {
          final colorIndex = row[x];
          if (colorIndex <= 0) continue;
          final color = art.colorMap[colorIndex];
          if (color == null) continue;
          final isMatch = colorIndex == highlightedColor;
          paint.color = isMatch ? color : color.withAlpha(40);
          canvas.drawCircle(Offset(x * cellWidth + halfCw, cy), radius, paint);
        }
      }
      return;
    }

    // Flat rendering: batch cells by colorKey into Float32List for drawRawPoints.
    // Matched color gets full opacity; non-matched colors get dimmed (alpha 40).
    final batches = <int, List<double>>{};
    for (var r = 0; r < art.gridHeight; r++) {
      final row = art.grid[r];
      final y = r * cellHeight + halfCh;
      for (var c = 0; c < art.gridWidth; c++) {
        final val = row[c];
        if (val <= 0) continue;
        final baseColor = art.colorMap[val];
        if (baseColor == null) continue;

        final isMatch = val == highlightedColor;
        final effectiveColor = isMatch ? baseColor : baseColor.withAlpha(40);
        final colorKey = effectiveColor.toARGB32();
        (batches[colorKey] ??= <double>[]).addAll([c * cellWidth + halfCw, y]);
      }
    }

    final paint = Paint()
      ..strokeCap = StrokeCap.square
      ..strokeWidth = math.max(cellWidth, cellHeight);
    for (final entry in batches.entries) {
      paint.color = Color(entry.key);
      canvas.drawRawPoints(
        PointMode.points,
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
