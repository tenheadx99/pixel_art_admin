import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../models/pixel_art.dart';

/// Overlay painter that draws cell numbers and pixel grid lines over an artwork
/// preview. Supports both an overlay mode on colored artwork and an
/// "Uncolored Player View" showing how the canvas appears to players in the app.
class NumberedGridOverlayPainter extends CustomPainter {
  final PixelArt art;
  final bool showGridLines;
  final bool showNumbers;
  final bool uncoloredPlayerView;
  final int? highlightedColor;

  NumberedGridOverlayPainter({
    required this.art,
    this.showGridLines = true,
    this.showNumbers = false,
    this.uncoloredPlayerView = false,
    this.highlightedColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (!showGridLines && !showNumbers && !uncoloredPlayerView) return;

    final cw = size.width / art.gridWidth;
    final ch = size.height / art.gridHeight;
    final minCellDim = math.min(cw, ch);

    // 1. If in uncolored player view, draw light neutral background for all fillable cells
    if (uncoloredPlayerView) {
      final cellBgPaint = Paint()..style = PaintingStyle.fill;
      final highlightBgPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0xFFD6E4FF);

      for (var r = 0; r < art.gridHeight; r++) {
        final row = art.grid[r];
        for (var c = 0; c < art.gridWidth; c++) {
          final val = row[c];
          if (val <= 0) continue;

          final rect = Rect.fromLTWH(c * cw, r * ch, cw, ch);
          final isHighlighted = highlightedColor != null && val == highlightedColor;
          if (isHighlighted) {
            canvas.drawRect(rect, highlightBgPaint);
          } else {
            cellBgPaint.color = const Color(0xFFF3F3F6);
            canvas.drawRect(rect, cellBgPaint);
          }
        }
      }
    }

    // 2. Draw grid lines if enabled or in player view
    if (showGridLines || uncoloredPlayerView) {
      final gridLinePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..color = uncoloredPlayerView
            ? const Color(0xFFD0D0D8)
            : Colors.black.withValues(alpha: 0.15);

      // Vertical grid lines
      for (var c = 0; c <= art.gridWidth; c++) {
        final x = c * cw;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridLinePaint);
      }
      // Horizontal grid lines
      for (var r = 0; r <= art.gridHeight; r++) {
        final y = r * ch;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gridLinePaint);
      }
    }

    // 3. Draw numbers if enabled or in player view (and cell size is large enough to be legible)
    if ((showNumbers || uncoloredPlayerView) && minCellDim >= 7.0) {
      final fontSize = (minCellDim * 0.52).clamp(6.0, 24.0);

      // Pre-compute TextPainters for each palette number
      final textPainters = <int, TextPainter>{};
      for (final n in art.colorMap.keys) {
        final Color textColor;
        if (uncoloredPlayerView) {
          textColor = (highlightedColor != null && n == highlightedColor)
              ? const Color(0xFF0040A8)
              : const Color(0xFF6B6B78);
        } else {
          // In colored overlay mode: contrast against cell color
          final cellColor = art.colorMap[n] ?? Colors.grey;
          textColor = cellColor.computeLuminance() > 0.5
              ? Colors.black.withValues(alpha: 0.85)
              : Colors.white.withValues(alpha: 0.95);
        }

        final tp = TextPainter(
          text: TextSpan(
            text: '$n',
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainters[n] = tp;
      }

      for (var r = 0; r < art.gridHeight; r++) {
        final row = art.grid[r];
        for (var c = 0; c < art.gridWidth; c++) {
          final val = row[c];
          if (val <= 0) continue;

          final tp = textPainters[val];
          if (tp != null) {
            final x = c * cw + (cw - tp.width) / 2;
            final y = r * ch + (ch - tp.height) / 2;
            tp.paint(canvas, Offset(x, y));
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant NumberedGridOverlayPainter oldDelegate) =>
      oldDelegate.art != art ||
      oldDelegate.showGridLines != showGridLines ||
      oldDelegate.showNumbers != showNumbers ||
      oldDelegate.uncoloredPlayerView != uncoloredPlayerView ||
      oldDelegate.highlightedColor != highlightedColor;
}
