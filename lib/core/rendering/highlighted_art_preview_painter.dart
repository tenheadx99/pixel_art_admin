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
  void paintContent(Canvas canvas, Size size) {
    if (highlightedColor == null) {
      super.paintContent(canvas, size);
      return;
    }

    final cellWidth = size.width / art.gridWidth;
    final cellHeight = size.height / art.gridHeight;
    final paint = Paint();

    for (var y = 0; y < art.gridHeight; y++) {
      for (var x = 0; x < art.gridWidth; x++) {
        final colorIndex = art.grid[y][x];
        if (colorIndex == 0) continue;

        final color = art.colorMap[colorIndex];
        if (color == null) continue;

        final isMatch = colorIndex == highlightedColor;
        final rect = Rect.fromLTWH(
          x * cellWidth,
          y * cellHeight,
          cellWidth,
          cellHeight,
        );

        paint.color = isMatch ? color : color.withAlpha(40); // dim non-matching
        if (gemStyle) {
          final radius =
              (cellWidth < cellHeight ? cellWidth : cellHeight) * 0.45;
          canvas.drawCircle(rect.center, radius, paint);
        } else {
          canvas.drawRect(rect, paint);
        }
      }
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
