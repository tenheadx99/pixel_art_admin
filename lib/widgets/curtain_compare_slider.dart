import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/models/pixel_art.dart';
import '../core/rendering/highlighted_art_preview_painter.dart';

/// An interactive split-view comparison slider ("curtain wipe") that allows
/// the user to drag a vertical divider across the canvas to seamlessly compare
/// the original source image (left) with the quantized pixel art (right).
class CurtainCompareSlider extends StatefulWidget {
  final PixelArt art;
  final Uint8List referenceBytes;
  final bool gemStyle;
  final double size;
  final int? highlightedColor;
  final Widget? overlay;

  const CurtainCompareSlider({
    super.key,
    required this.art,
    required this.referenceBytes,
    this.gemStyle = false,
    this.size = 380,
    this.highlightedColor,
    this.overlay,
  });

  @override
  State<CurtainCompareSlider> createState() => _CurtainCompareSliderState();
}

class _CurtainCompareSliderState extends State<CurtainCompareSlider> {
  double _split = 0.5; // Range 0.0 .. 1.0

  void _updateSplit(double localX, double width) {
    if (width <= 0) return;
    setState(() {
      _split = (localX / width).clamp(0.02, 0.98);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final art = widget.art;
    final targetAR = art.gridWidth / art.gridHeight;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = math.min(constraints.maxWidth, widget.size);
        final maxH = widget.size;

        double boxW;
        double boxH;
        if (maxW / maxH > targetAR) {
          boxH = maxH;
          boxW = boxH * targetAR;
        } else {
          boxW = maxW;
          boxH = boxW / targetAR;
        }

        final splitX = boxW * _split;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: boxW,
              height: boxH,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.colorScheme.outlineVariant),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (details) =>
                        _updateSplit(details.localPosition.dx, boxW),
                    onTapDown: (details) =>
                        _updateSplit(details.localPosition.dx, boxW),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Layer 1: Checkerboard backdrop for transparent cells
                        const CustomPaint(painter: CheckerboardPainter()),

                        // Layer 2: Full Pixel Art (revealed on the right side)
                        CustomPaint(
                          painter: HighlightedArtPreviewPainter(
                            art: art,
                            gemStyle: widget.gemStyle,
                            highlightedColor: widget.highlightedColor,
                          ),
                        ),
                        if (widget.overlay != null) widget.overlay!,

                        // Layer 3: Original Reference Image clipped to the left of the divider
                        ClipRect(
                          clipper: _LeftSplitClipper(splitX),
                          child: Image.memory(
                            widget.referenceBytes,
                            fit: BoxFit.cover,
                            width: boxW,
                            height: boxH,
                            errorBuilder: (context, error, stackTrace) =>
                                const Center(
                              child: Icon(Icons.broken_image_rounded),
                            ),
                          ),
                        ),

                        // Layer 4: Vertical Divider Line
                        Positioned(
                          left: splitX - 1,
                          top: 0,
                          bottom: 0,
                          width: 2,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  blurRadius: 3,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Layer 5: Drag Handle in the center of the divider
                        Positioned(
                          left: splitX - 15,
                          top: (boxH / 2) - 15,
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: theme.colorScheme.primary,
                                width: 2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                            child: Icon(
                              Icons.compare_arrows_rounded,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),

                        // Layer 6: Informational Badges
                        Positioned(
                          left: 8,
                          top: 8,
                          child: _buildBadge(
                            context,
                            'Original Photo',
                            Icons.image_outlined,
                            visible: _split > 0.15,
                          ),
                        ),
                        Positioned(
                          right: 8,
                          top: 8,
                          child: _buildBadge(
                            context,
                            'Pixel Art',
                            Icons.grid_on_rounded,
                            visible: _split < 0.85,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.touch_app_rounded,
                  size: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  'Drag divider horizontally to compare',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 10),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () => setState(() => _split = 0.5),
                  child: const Text('Reset 50%'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildBadge(
    BuildContext context,
    String label,
    IconData icon, {
    required bool visible,
  }) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 120),
      opacity: visible ? 1.0 : 0.0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: Colors.white),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LeftSplitClipper extends CustomClipper<Rect> {
  final double splitX;

  _LeftSplitClipper(this.splitX);

  @override
  Rect getClip(Size size) {
    return Rect.fromLTWH(0, 0, splitX.clamp(0.0, size.width), size.height);
  }

  @override
  bool shouldReclip(covariant _LeftSplitClipper oldClipper) =>
      oldClipper.splitX != splitX;
}
