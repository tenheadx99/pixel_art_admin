import 'package:flutter/material.dart';

import '../core/models/pixel_art.dart';
import '../core/rendering/art_preview_painter.dart';
import '../core/rendering/highlighted_art_preview_painter.dart';

/// Renders a [PixelArt] preview at its own aspect ratio on a light backdrop,
/// gem-styled for the Gem Art flavor. Supports dimming non-matching cells when
/// [highlightedColor] is specified.
class ArtPreview extends StatelessWidget {
  final PixelArt art;
  final bool gemStyle;
  final double size;
  final int? highlightedColor;

  /// Optional widget stacked over the artwork itself, inside its aspect box —
  /// e.g. split tile boundaries. Stacking over the outer square container
  /// instead would misalign on letterboxed portrait/landscape art.
  final Widget? overlay;

  const ArtPreview({
    super.key,
    required this.art,
    this.gemStyle = false,
    this.size = 96,
    this.highlightedColor,
    this.overlay,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F0F0),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Center(
        child: RepaintBoundary(
          child: AspectRatio(
            aspectRatio: art.gridWidth / art.gridHeight,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const CustomPaint(painter: CheckerboardPainter()),
                  CustomPaint(
                    painter: highlightedColor != null
                        ? HighlightedArtPreviewPainter(
                            art: art,
                            gemStyle: gemStyle,
                            highlightedColor: highlightedColor,
                          )
                        : ArtPreviewPainter(art: art, gemStyle: gemStyle),
                  ),
                  ?overlay,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

