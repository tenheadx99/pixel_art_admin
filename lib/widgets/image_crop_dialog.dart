import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Interactive modal dialog for selecting a crop box on an image byte array.
/// Returns normalized [Rect] with values from 0.0 to 1.0.
class ImageCropDialog extends StatefulWidget {
  final Uint8List imageBytes;
  final Rect? initialCrop;

  /// Aspect chip pre-selected when no [initialCrop] exists ('1:1', '3:4' or
  /// '4:3') — the creator passes its own aspect preset so the default crop
  /// previews what the converter will keep.
  final String initialAspect;

  const ImageCropDialog({
    super.key,
    required this.imageBytes,
    this.initialCrop,
    this.initialAspect = '1:1',
  });

  static Future<Rect?> show(
    BuildContext context, {
    required Uint8List bytes,
    Rect? initialCrop,
    String initialAspect = '1:1',
  }) {
    return showDialog<Rect?>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ImageCropDialog(
        imageBytes: bytes,
        initialCrop: initialCrop,
        initialAspect: initialAspect,
      ),
    );
  }

  @override
  State<ImageCropDialog> createState() => _ImageCropDialogState();
}

class _ImageCropDialogState extends State<ImageCropDialog> {
  // Normalized 0..1 bounding box, relative to the IMAGE (the crop canvas is
  // laid out at the image's own aspect ratio, so these fractions map straight
  // onto source pixels in ConverterService).
  double _left = 0.0;
  double _top = 0.0;
  double _width = 1.0;
  double _height = 1.0;

  String _selectedAspect = '1:1';

  // Source dimensions, decoded async in initState. Needed both to lay out the
  // crop canvas at the true aspect ratio and to make "1:1" square in pixels.
  int? _imgW;
  int? _imgH;

  @override
  void initState() {
    super.initState();
    if (widget.initialCrop != null) {
      _left = widget.initialCrop!.left.clamp(0.0, 0.9);
      _top = widget.initialCrop!.top.clamp(0.0, 0.9);
      _width = widget.initialCrop!.width.clamp(0.08, 1.0 - _left);
      _height = widget.initialCrop!.height.clamp(0.08, 1.0 - _top);
      _selectedAspect = 'Free';
    }
    decodeImageFromList(widget.imageBytes).then((image) {
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _imgW = image.width;
        _imgH = image.height;
        if (widget.initialCrop == null) {
          _applyAspectRatio(widget.initialAspect);
        }
      });
      image.dispose();
    });
  }

  /// Pixel width/height ratio for each fixed-aspect chip; 'Free' is absent.
  static const Map<String, double> _ratioValues = {
    '1:1': 1.0,
    '3:4': 3 / 4,
    '4:3': 4 / 3,
  };

  /// Normalized aspect multiplier: how normalized width maps to normalized height
  /// when keeping fixed pixel ratio [ar].
  /// pixelAR = (wNorm * imgW) / (hNorm * imgH) == ar
  /// => hNorm = wNorm * imgW / (ar * imgH)
  /// => factor = (ar * imgH) / imgW
  /// => hNorm = wNorm / factor, and wNorm = hNorm * factor
  double? _getNormAspectFactor() {
    final ar = _ratioValues[_selectedAspect];
    if (ar == null || _imgW == null || _imgH == null || _imgW == 0) return null;
    return (ar * _imgH!) / _imgW!;
  }

  /// Shrinks the current selection to [ar] (pixel width / pixel height),
  /// keeping its center. Normalized fractions only match pixel ratios on a
  /// square source, so all math goes through image pixels.
  void _applyRatio(double ar) {
    final w = _imgW, h = _imgH;
    if (w == null || h == null) return;
    final selW = _width * w;
    final selH = _height * h;
    var newW = selW;
    var newH = selW / ar;
    if (newH > selH) {
      newH = selH;
      newW = selH * ar;
    }
    final cx = _left + _width / 2;
    final cy = _top + _height / 2;
    _width = (newW / w).clamp(0.08, 1.0);
    _height = (newH / h).clamp(0.08, 1.0);
    _left = (cx - _width / 2).clamp(0.0, 1.0 - _width);
    _top = (cy - _height / 2).clamp(0.0, 1.0 - _height);
  }

  void _applyAspectRatio(String aspect) {
    setState(() {
      _selectedAspect = aspect;
      final ar = _ratioValues[aspect];
      if (ar != null) _applyRatio(ar);
    });
  }

  void _setCropWidth(double val) {
    setState(() {
      _width = val;
      final factor = _getNormAspectFactor();
      if (factor != null) {
        _height = (_width / factor).clamp(0.08, 1.0 - _top);
        _width = (_height * factor).clamp(0.08, 1.0 - _left);
      }
      _left = _left.clamp(0.0, 1.0 - _width);
      _top = _top.clamp(0.0, 1.0 - _height);
    });
  }

  void _setCropHeight(double val) {
    setState(() {
      _height = val;
      final factor = _getNormAspectFactor();
      if (factor != null) {
        _width = (_height * factor).clamp(0.08, 1.0 - _left);
        _height = (_width / factor).clamp(0.08, 1.0 - _top);
      }
      _left = _left.clamp(0.0, 1.0 - _width);
      _top = _top.clamp(0.0, 1.0 - _height);
    });
  }

  void _resetCrop() {
    setState(() {
      _left = 0.0;
      _top = 0.0;
      _width = 1.0;
      _height = 1.0;
      _selectedAspect = 'Free';
    });
  }

  // --- Interactive Drag Resizing Handlers ---

  void _onHandleDragNW(double deltaX, double deltaY) {
    setState(() {
      final fixedRight = _left + _width;
      final fixedBottom = _top + _height;
      final factor = _getNormAspectFactor();

      if (factor != null) {
        final dW = (deltaX.abs() > (deltaY * factor).abs()) ? -deltaX : (-deltaY * factor);
        final maxW = math.min(fixedRight, fixedBottom * factor).toDouble();
        final minW = math.max(0.08, 0.08 * factor).toDouble();
        final newW = (_width + dW).clamp(minW, math.max(minW, maxW)).toDouble();
        final newH = newW / factor;
        _width = newW;
        _height = newH;
        _left = fixedRight - newW;
        _top = fixedBottom - newH;
      } else {
        final newLeft = (_left + deltaX).clamp(0.0, fixedRight - 0.08);
        final newTop = (_top + deltaY).clamp(0.0, fixedBottom - 0.08);
        _width = fixedRight - newLeft;
        _height = fixedBottom - newTop;
        _left = newLeft;
        _top = newTop;
      }
    });
  }

  void _onHandleDragNE(double deltaX, double deltaY) {
    setState(() {
      final fixedLeft = _left;
      final fixedBottom = _top + _height;
      final factor = _getNormAspectFactor();

      if (factor != null) {
        final dW = (deltaX.abs() > (deltaY * factor).abs()) ? deltaX : (-deltaY * factor);
        final maxW = math.min(1.0 - fixedLeft, fixedBottom * factor).toDouble();
        final minW = math.max(0.08, 0.08 * factor).toDouble();
        final newW = (_width + dW).clamp(minW, math.max(minW, maxW)).toDouble();
        final newH = newW / factor;
        _width = newW;
        _height = newH;
        _top = fixedBottom - newH;
      } else {
        _width = (_width + deltaX).clamp(0.08, 1.0 - fixedLeft);
        final newTop = (_top + deltaY).clamp(0.0, fixedBottom - 0.08);
        _height = fixedBottom - newTop;
        _top = newTop;
      }
    });
  }

  void _onHandleDragSW(double deltaX, double deltaY) {
    setState(() {
      final fixedRight = _left + _width;
      final fixedTop = _top;
      final factor = _getNormAspectFactor();

      if (factor != null) {
        final dW = (deltaX.abs() > (deltaY * factor).abs()) ? -deltaX : (deltaY * factor);
        final maxW = math.min(fixedRight, (1.0 - fixedTop) * factor).toDouble();
        final minW = math.max(0.08, 0.08 * factor).toDouble();
        final newW = (_width + dW).clamp(minW, math.max(minW, maxW)).toDouble();
        final newH = newW / factor;
        _width = newW;
        _height = newH;
        _left = fixedRight - newW;
      } else {
        final newLeft = (_left + deltaX).clamp(0.0, fixedRight - 0.08);
        _width = fixedRight - newLeft;
        _left = newLeft;
        _height = (_height + deltaY).clamp(0.08, 1.0 - fixedTop);
      }
    });
  }

  void _onHandleDragSE(double deltaX, double deltaY) {
    setState(() {
      final factor = _getNormAspectFactor();

      if (factor != null) {
        final dW = (deltaX.abs() > (deltaY * factor).abs()) ? deltaX : (deltaY * factor);
        final maxW = math.min(1.0 - _left, (1.0 - _top) * factor).toDouble();
        final minW = math.max(0.08, 0.08 * factor).toDouble();
        final newW = (_width + dW).clamp(minW, math.max(minW, maxW)).toDouble();
        final newH = newW / factor;
        _width = newW;
        _height = newH;
      } else {
        _width = (_width + deltaX).clamp(0.08, 1.0 - _left);
        _height = (_height + deltaY).clamp(0.08, 1.0 - _top);
      }
    });
  }

  void _onHandleDragEdge({
    required bool isTop,
    required bool isBottom,
    required bool isLeft,
    required bool isRight,
    required double deltaX,
    required double deltaY,
  }) {
    setState(() {
      final factor = _getNormAspectFactor();
      if (factor == null) {
        // Freeform edge drag
        if (isTop) {
          final newTop = (_top + deltaY).clamp(0.0, _top + _height - 0.08);
          _height = (_top + _height) - newTop;
          _top = newTop;
        } else if (isBottom) {
          _height = (_height + deltaY).clamp(0.08, 1.0 - _top);
        } else if (isLeft) {
          final newLeft = (_left + deltaX).clamp(0.0, _left + _width - 0.08);
          _width = (_left + _width) - newLeft;
          _left = newLeft;
        } else if (isRight) {
          _width = (_width + deltaX).clamp(0.08, 1.0 - _left);
        }
      } else {
        // When aspect locked, map edge delta to symmetric or directional change
        if (isRight || isBottom) {
          _onHandleDragSE(isRight ? deltaX : 0, isBottom ? deltaY : 0);
        } else if (isLeft || isTop) {
          _onHandleDragNW(isLeft ? deltaX : 0, isTop ? deltaY : 0);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final isSmallScreen = screenSize.width < 600 || screenSize.height < 700;
    final isVeryNarrow = screenSize.width < 450;

    final isFullImage =
        _left <= 0.001 && _top <= 0.001 && _width >= 0.999 && _height >= 0.999;

    // Responsive image container height
    final double canvasHeight = isSmallScreen
        ? (screenSize.height * 0.32).clamp(180.0, 260.0)
        : 320.0;

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: isSmallScreen ? 12 : 24,
        vertical: isSmallScreen ? 16 : 24,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 680,
          maxHeight: screenSize.height * 0.94,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            isSmallScreen ? 16 : 24,
            isSmallScreen ? 16 : 20,
            isSmallScreen ? 16 : 24,
            isSmallScreen ? 14 : 18,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.crop_rounded,
                      size: isSmallScreen ? 20 : 24,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Crop Source Image',
                          style: isSmallScreen
                              ? Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  )
                              : Theme.of(context).textTheme.headlineSmall,
                        ),
                        if (_imgW != null && _imgH != null)
                          Text(
                            'Original: $_imgW × $_imgH px',
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(context, widget.initialCrop),
                    tooltip: 'Close',
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Scrollable content area so it NEVER overflows vertically
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Aspect ratio selectors
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Aspect:',
                            style: TextStyle(
                              fontSize: isSmallScreen ? 12 : 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          for (final ratio in ['Free', '1:1', '3:4', '4:3'])
                            ChoiceChip(
                              label: Text(ratio),
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              labelStyle: TextStyle(
                                fontSize: isSmallScreen ? 11 : 12,
                                fontWeight: _selectedAspect == ratio
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                              selected: _selectedAspect == ratio,
                              onSelected: (selected) {
                                if (selected) _applyAspectRatio(ratio);
                              },
                            ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                            ),
                            onPressed: _resetCrop,
                            icon: const Icon(Icons.restart_alt_rounded, size: 16),
                            label: Text(
                              'Reset',
                              style: TextStyle(fontSize: isSmallScreen ? 11 : 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Interactive Crop Canvas
                      Container(
                        height: canvasHeight,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: const Color(0xFF141416),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Theme.of(context).dividerColor.withValues(alpha: 0.3),
                          ),
                        ),
                        child: _imgW == null
                            ? const Center(child: CircularProgressIndicator())
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Center(
                                  child: AspectRatio(
                                    aspectRatio: _imgW! / _imgH!,
                                    child: LayoutBuilder(
                                      builder: (context, constraints) {
                                        final boxW = constraints.maxWidth;
                                        final boxH = constraints.maxHeight;

                                        return Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            // 1. Source image
                                            Positioned.fill(
                                              child: Image.memory(
                                                widget.imageBytes,
                                                fit: BoxFit.fill,
                                              ),
                                            ),

                                            // 2. Dimmed mask overlay
                                            Positioned.fill(
                                              child: CustomPaint(
                                                painter: _CropOverlayPainter(
                                                  cropRect: Rect.fromLTWH(
                                                    _left * boxW,
                                                    _top * boxH,
                                                    _width * boxW,
                                                    _height * boxH,
                                                  ),
                                                ),
                                              ),
                                            ),

                                            // 3. Draggable & Resizable Crop Box
                                            Positioned(
                                              left: _left * boxW,
                                              top: _top * boxH,
                                              width: _width * boxW,
                                              height: _height * boxH,
                                              child: Stack(
                                                clipBehavior: Clip.none,
                                                children: [
                                                  // Center area (Pan to move)
                                                  Positioned.fill(
                                                    child: GestureDetector(
                                                      behavior: HitTestBehavior.opaque,
                                                      onPanUpdate: (details) {
                                                        setState(() {
                                                          final dx = details.delta.dx / boxW;
                                                          final dy = details.delta.dy / boxH;
                                                          _left = (_left + dx).clamp(0.0, 1.0 - _width);
                                                          _top = (_top + dy).clamp(0.0, 1.0 - _height);
                                                        });
                                                      },
                                                      child: Container(
                                                        decoration: BoxDecoration(
                                                          border: Border.all(
                                                            color: Colors.amberAccent,
                                                            width: 2.0,
                                                          ),
                                                          boxShadow: const [
                                                            BoxShadow(
                                                              color: Colors.black26,
                                                              blurRadius: 4,
                                                            ),
                                                          ],
                                                        ),
                                                        child: Stack(
                                                          children: [
                                                            // 3x3 Grid lines
                                                            Positioned.fill(
                                                              child: CustomPaint(
                                                                painter: _GridGuidePainter(),
                                                              ),
                                                            ),
                                                            // Center Drag Pill
                                                            Center(
                                                              child: Container(
                                                                padding: const EdgeInsets.symmetric(
                                                                  horizontal: 7,
                                                                  vertical: 3,
                                                                ),
                                                                decoration: BoxDecoration(
                                                                  color: Colors.black87.withValues(alpha: 0.75),
                                                                  borderRadius: BorderRadius.circular(12),
                                                                  border: Border.all(
                                                                    color: Colors.white24,
                                                                    width: 0.5,
                                                                  ),
                                                                ),
                                                                child: const Row(
                                                                  mainAxisSize: MainAxisSize.min,
                                                                  children: [
                                                                    Icon(
                                                                      Icons.open_with_rounded,
                                                                      color: Colors.amberAccent,
                                                                      size: 11,
                                                                    ),
                                                                    SizedBox(width: 4),
                                                                    Text(
                                                                      'Move',
                                                                      style: TextStyle(
                                                                        color: Colors.white,
                                                                        fontSize: 10,
                                                                        fontWeight: FontWeight.w600,
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              ),
                                                            ),
                                                            // Pixel crop badge at top-left
                                                            if (_imgW != null && _imgH != null)
                                                              Positioned(
                                                                top: 4,
                                                                left: 4,
                                                                child: Container(
                                                                  padding: const EdgeInsets.symmetric(
                                                                    horizontal: 5,
                                                                    vertical: 2,
                                                                  ),
                                                                  decoration: BoxDecoration(
                                                                    color: Colors.black.withValues(alpha: 0.65),
                                                                    borderRadius: BorderRadius.circular(4),
                                                                  ),
                                                                  child: Text(
                                                                    '${(_width * _imgW!).round()} × ${(_height * _imgH!).round()} px',
                                                                    style: const TextStyle(
                                                                      color: Colors.white70,
                                                                      fontSize: 9,
                                                                      fontWeight: FontWeight.w500,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ),

                                                  // Edge handles (N, S, W, E)
                                                  _buildEdgeHandle(
                                                    alignment: Alignment.topCenter,
                                                    isHorizontal: true,
                                                    onPan: (dx, dy) => _onHandleDragEdge(
                                                      isTop: true,
                                                      isBottom: false,
                                                      isLeft: false,
                                                      isRight: false,
                                                      deltaX: dx / boxW,
                                                      deltaY: dy / boxH,
                                                    ),
                                                  ),
                                                  _buildEdgeHandle(
                                                    alignment: Alignment.bottomCenter,
                                                    isHorizontal: true,
                                                    onPan: (dx, dy) => _onHandleDragEdge(
                                                      isTop: false,
                                                      isBottom: true,
                                                      isLeft: false,
                                                      isRight: false,
                                                      deltaX: dx / boxW,
                                                      deltaY: dy / boxH,
                                                    ),
                                                  ),
                                                  _buildEdgeHandle(
                                                    alignment: Alignment.centerLeft,
                                                    isHorizontal: false,
                                                    onPan: (dx, dy) => _onHandleDragEdge(
                                                      isTop: false,
                                                      isBottom: false,
                                                      isLeft: true,
                                                      isRight: false,
                                                      deltaX: dx / boxW,
                                                      deltaY: dy / boxH,
                                                    ),
                                                  ),
                                                  _buildEdgeHandle(
                                                    alignment: Alignment.centerRight,
                                                    isHorizontal: false,
                                                    onPan: (dx, dy) => _onHandleDragEdge(
                                                      isTop: false,
                                                      isBottom: false,
                                                      isLeft: false,
                                                      isRight: true,
                                                      deltaX: dx / boxW,
                                                      deltaY: dy / boxH,
                                                    ),
                                                  ),

                                                  // 4 Corner Handles with large touch targets
                                                  _buildCornerHandle(
                                                    alignment: Alignment.topLeft,
                                                    onPan: (dx, dy) => _onHandleDragNW(dx / boxW, dy / boxH),
                                                  ),
                                                  _buildCornerHandle(
                                                    alignment: Alignment.topRight,
                                                    onPan: (dx, dy) => _onHandleDragNE(dx / boxW, dy / boxH),
                                                  ),
                                                  _buildCornerHandle(
                                                    alignment: Alignment.bottomLeft,
                                                    onPan: (dx, dy) => _onHandleDragSW(dx / boxW, dy / boxH),
                                                  ),
                                                  _buildCornerHandle(
                                                    alignment: Alignment.bottomRight,
                                                    onPan: (dx, dy) => _onHandleDragSE(dx / boxW, dy / boxH),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(height: 6),

                      // User guidance hint
                      Row(
                        children: [
                          Icon(
                            Icons.touch_app_outlined,
                            size: 14,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Drag corners or edges to resize • Drag center to reposition',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    fontSize: isSmallScreen ? 10 : 11,
                                  ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // Sliders for Fine-Tuning
                      if (isVeryNarrow) ...[
                        _buildCompactSlider(
                          label: 'Width',
                          percent: (_width * 100).round(),
                          value: _width,
                          max: (1.0 - _left).clamp(0.08, 1.0),
                          onChanged: _setCropWidth,
                        ),
                        const SizedBox(height: 2),
                        _buildCompactSlider(
                          label: 'Height',
                          percent: (_height * 100).round(),
                          value: _height,
                          max: (1.0 - _top).clamp(0.08, 1.0),
                          onChanged: _setCropHeight,
                        ),
                      ] else ...[
                        Row(
                          children: [
                            Expanded(
                              child: _buildCompactSlider(
                                label: 'Width',
                                percent: (_width * 100).round(),
                                value: _width,
                                max: (1.0 - _left).clamp(0.08, 1.0),
                                onChanged: _setCropWidth,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _buildCompactSlider(
                                label: 'Height',
                                percent: (_height * 100).round(),
                                value: _height,
                                max: (1.0 - _top).clamp(0.08, 1.0),
                                onChanged: _setCropHeight,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // Bottom Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, widget.initialCrop),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      padding: EdgeInsets.symmetric(
                        horizontal: isSmallScreen ? 12 : 18,
                        vertical: isSmallScreen ? 8 : 10,
                      ),
                    ),
                    onPressed: () {
                      final cropResult = isFullImage
                          ? null
                          : Rect.fromLTWH(_left, _top, _width, _height);
                      Navigator.pop(context, cropResult);
                    },
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      isFullImage ? 'Use Full' : 'Apply Crop',
                      style: TextStyle(fontSize: isSmallScreen ? 12 : 14),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactSlider({
    required String label,
    required int percent,
    required double value,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
            Text(
              '$percent%',
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(
            value: value,
            min: 0.08,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _buildCornerHandle({
    required Alignment alignment,
    required void Function(double dx, double dy) onPan,
  }) {
    const double touchSize = 38.0;
    const double visualSize = 14.0;

    double? left;
    double? top;
    double? right;
    double? bottom;

    if (alignment == Alignment.topLeft) {
      left = -touchSize / 2;
      top = -touchSize / 2;
    } else if (alignment == Alignment.topRight) {
      right = -touchSize / 2;
      top = -touchSize / 2;
    } else if (alignment == Alignment.bottomLeft) {
      left = -touchSize / 2;
      bottom = -touchSize / 2;
    } else if (alignment == Alignment.bottomRight) {
      right = -touchSize / 2;
      bottom = -touchSize / 2;
    }

    return Positioned(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      width: touchSize,
      height: touchSize,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) => onPan(details.delta.dx, details.delta.dy),
        child: Center(
          child: Container(
            width: visualSize,
            height: visualSize,
            decoration: BoxDecoration(
              color: Colors.amberAccent,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.black87, width: 2.5),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black45,
                  blurRadius: 3,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEdgeHandle({
    required Alignment alignment,
    required bool isHorizontal,
    required void Function(double dx, double dy) onPan,
  }) {
    const double touchWidth = 40.0;
    const double touchHeight = 24.0;

    Widget handlePill = Center(
      child: Container(
        width: isHorizontal ? 22 : 6,
        height: isHorizontal ? 6 : 22,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: Colors.black54, width: 1),
          boxShadow: const [
            BoxShadow(
              color: Colors.black38,
              blurRadius: 2,
            ),
          ],
        ),
      ),
    );

    double? left;
    double? top;
    double? right;
    double? bottom;
    double w = isHorizontal ? touchWidth : touchHeight;
    double h = isHorizontal ? touchHeight : touchWidth;

    if (alignment == Alignment.topCenter) {
      top = -h / 2;
      left = 0;
      right = 0;
    } else if (alignment == Alignment.bottomCenter) {
      bottom = -h / 2;
      left = 0;
      right = 0;
    } else if (alignment == Alignment.centerLeft) {
      left = -w / 2;
      top = 0;
      bottom = 0;
    } else if (alignment == Alignment.centerRight) {
      right = -w / 2;
      top = 0;
      bottom = 0;
    }

    return Positioned(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      height: (alignment == Alignment.topCenter || alignment == Alignment.bottomCenter) ? h : null,
      width: (alignment == Alignment.centerLeft || alignment == Alignment.centerRight) ? w : null,
      child: Center(
        child: SizedBox(
          width: w,
          height: h,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (details) => onPan(details.delta.dx, details.delta.dy),
            child: handlePill,
          ),
        ),
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  final Rect cropRect;

  _CropOverlayPainter({required this.cropRect});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: 0.58)
      ..style = PaintingStyle.fill;

    final fullPath = Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    final cropPath = Path()..addRect(cropRect);
    final overlayPath =
        Path.combine(PathOperation.difference, fullPath, cropPath);

    canvas.drawPath(overlayPath, paint);
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) =>
      oldDelegate.cropRect != cropRect;
}

class _GridGuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.0;

    // Draw 3x3 grid lines
    canvas.drawLine(Offset(size.width / 3, 0), Offset(size.width / 3, size.height), paint);
    canvas.drawLine(Offset(2 * size.width / 3, 0), Offset(2 * size.width / 3, size.height), paint);
    canvas.drawLine(Offset(0, size.height / 3), Offset(size.width, size.height / 3), paint);
    canvas.drawLine(Offset(0, 2 * size.height / 3), Offset(size.width, 2 * size.height / 3), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
