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

  String _selectedAspect = '1:1'; // Default to 1:1 Square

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
      _width = widget.initialCrop!.width.clamp(0.1, 1.0 - _left);
      _height = widget.initialCrop!.height.clamp(0.1, 1.0 - _top);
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
    _width = (newW / w).clamp(0.1, 1.0);
    _height = (newH / h).clamp(0.1, 1.0);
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

  /// Slider updates: while a fixed aspect is active the other axis follows so
  /// the selection keeps that pixel ratio.
  void _setCropWidth(double val) {
    setState(() {
      _width = val;
      final ar = _ratioValues[_selectedAspect];
      if (ar != null && _imgW != null) {
        _height = (_width * _imgW! / (ar * _imgH!)).clamp(0.1, 1.0 - _top);
        _width = (_height * ar * _imgH! / _imgW!).clamp(0.1, 1.0 - _left);
      }
      _left = _left.clamp(0.0, 1.0 - _width);
      _top = _top.clamp(0.0, 1.0 - _height);
    });
  }

  void _setCropHeight(double val) {
    setState(() {
      _height = val;
      final ar = _ratioValues[_selectedAspect];
      if (ar != null && _imgW != null) {
        _width = (_height * ar * _imgH! / _imgW!).clamp(0.1, 1.0 - _left);
        _height = (_width * _imgW! / (ar * _imgH!)).clamp(0.1, 1.0 - _top);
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

  @override
  Widget build(BuildContext context) {
    final isFullImage =
        _left == 0.0 && _top == 0.0 && _width == 1.0 && _height == 1.0;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 680,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.crop_rounded, size: 28),
                const SizedBox(width: 12),
                Text(
                  'Crop Source Image',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context, widget.initialCrop),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Aspect ratio selectors
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Aspect Ratio:',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                for (final ratio in ['Free', '1:1', '3:4', '4:3'])
                  ChoiceChip(
                    label: Text(ratio),
                    selected: _selectedAspect == ratio,
                    onSelected: (selected) {
                      if (selected) _applyAspectRatio(ratio);
                    },
                  ),
                OutlinedButton.icon(
                  onPressed: _resetCrop,
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('Reset Crop'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Interactive Crop Container
            Container(
              height: 320,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(12),
              ),
              child: _imgW == null
                  ? const Center(child: CircularProgressIndicator())
                  : ClipRRect(
                borderRadius: BorderRadius.circular(12),
                // The crop canvas matches the image's aspect ratio exactly, so
                // normalized overlay coordinates ARE image coordinates — the
                // letterbox bars around it are not croppable area.
                child: Center(
                  child: AspectRatio(
                  aspectRatio: _imgW! / _imgH!,
                  child: LayoutBuilder(
                  builder: (context, constraints) {
                    final boxW = constraints.maxWidth;
                    final boxH = constraints.maxHeight;

                    return Stack(
                      children: [
                        Positioned.fill(
                          child: Image.memory(
                            widget.imageBytes,
                            fit: BoxFit.fill,
                          ),
                        ),
                        // Semi-transparent overlay mask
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
                        // Draggable Crop Box overlay
                        Positioned(
                          left: _left * boxW,
                          top: _top * boxH,
                          width: _width * boxW,
                          height: _height * boxH,
                          child: GestureDetector(
                            onPanUpdate: (details) {
                              setState(() {
                                final deltaX = details.delta.dx / boxW;
                                final deltaY = details.delta.dy / boxH;
                                _left = (_left + deltaX).clamp(0.0, 1.0 - _width);
                                _top = (_top + deltaY).clamp(0.0, 1.0 - _height);
                              });
                            },
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border.all(
                                    color: Colors.amberAccent, width: 2),
                                color: Colors.white.withAlpha(20),
                              ),
                              child: Stack(
                                children: [
                                  // Grid guide lines
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _GridGuidePainter(),
                                    ),
                                  ),
                                  // Drag indicator label
                                  Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      decoration: const BoxDecoration(
                                        color: Colors.black54,
                                        borderRadius: BorderRadius.all(
                                            Radius.circular(4)),
                                      ),
                                      child: const Text(
                                        'Drag to Move Crop Area',
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
            const SizedBox(height: 8),
            Text(
              'The final artwork is always square — non-square crops are '
              'center-cropped during conversion.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            // Crop Region Sliders (X, Y, Width, Height controls for fine tuning)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Crop Width: ${(_width * 100).round()}%',
                          style: Theme.of(context).textTheme.bodySmall),
                      Slider(
                        value: _width,
                        min: 0.1,
                        max: (1.0 - _left).clamp(0.1, 1.0),
                        onChanged: _setCropWidth,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Crop Height: ${(_height * 100).round()}%',
                          style: Theme.of(context).textTheme.bodySmall),
                      Slider(
                        value: _height,
                        min: 0.1,
                        max: (1.0 - _top).clamp(0.1, 1.0),
                        onChanged: _setCropHeight,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(context, widget.initialCrop),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: () {
                    final cropResult = isFullImage
                        ? null
                        : Rect.fromLTWH(_left, _top, _width, _height);
                    Navigator.pop(context, cropResult);
                  },
                  icon: const Icon(Icons.check_rounded),
                  label: Text(isFullImage ? 'Use Full Image' : 'Apply Crop'),
                ),
              ],
            ),
          ],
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
      ..color = Colors.black54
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
      ..color = Colors.white38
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
