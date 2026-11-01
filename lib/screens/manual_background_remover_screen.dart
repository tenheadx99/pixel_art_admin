import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../core/rendering/highlighted_art_preview_painter.dart';

enum BgRemovalMode {
  edgeFloodFill('Edge Inward (Flood Fill)', Icons.border_outer_rounded),
  global('Entire Image (Global)', Icons.select_all_rounded),
  eraserBrush('Eraser Brush', Icons.brush_rounded);

  final String label;
  final IconData icon;
  const BgRemovalMode(this.label, this.icon);
}

/// Dedicated screen for precise manual background removal.
///
/// Features:
/// - Interactive Eyedropper: tap anywhere on the image canvas to pick the background color.
/// - Quick-select suggested swatches (corners, white, black).
/// - 3 Modes: Edge Flood-fill, Global replacement, and Manual Eraser Brush.
/// - Live tolerance slider with real-time checkerboard transparency preview.
/// - Hold-to-compare button to view the original image.
/// - Undo history & Reset to original.
class ManualBackgroundRemoverScreen extends StatefulWidget {
  final Uint8List imageBytes;
  final String imageName;

  const ManualBackgroundRemoverScreen({
    super.key,
    required this.imageBytes,
    this.imageName = 'Artwork',
  });

  @override
  State<ManualBackgroundRemoverScreen> createState() =>
      _ManualBackgroundRemoverScreenState();
}

class _ManualBackgroundRemoverScreenState
    extends State<ManualBackgroundRemoverScreen> {
  img.Image? _originalImage;
  img.Image? _processedImage;
  Uint8List? _previewBytes;

  Color _selectedColor = const Color(0xFFFFFFFF);
  double _tolerance = 25.0;
  BgRemovalMode _mode = BgRemovalMode.edgeFloodFill;
  double _brushRadius = 16.0;

  bool _isProcessing = false;
  bool _showOriginal = false;
  Timer? _debounceTimer;

  // History for undo
  final List<Uint8List> _undoStack = [];

  // Corner colors extracted from image
  final List<Color> _suggestedColors = [];

  // Key to measure the rendered image layout inside the canvas
  final GlobalKey _imageKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _initImage();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  void _initImage() {
    final decoded = img.decodeImage(widget.imageBytes);
    if (decoded == null) return;

    _originalImage = decoded;
    _extractCornerColors(decoded);

    // Default to the most common corner color or white
    if (_suggestedColors.isNotEmpty) {
      _selectedColor = _suggestedColors.first;
    }

    _applyRemoval(recordHistory: false);
  }

  void _extractCornerColors(img.Image image) {
    _suggestedColors.clear();
    final w = image.width;
    final h = image.height;

    final corners = [
      image.getPixel(0, 0),
      image.getPixel(w - 1, 0),
      image.getPixel(0, h - 1),
      image.getPixel(w - 1, h - 1),
    ];

    for (final p in corners) {
      final c = Color.fromARGB(255, p.r.toInt(), p.g.toInt(), p.b.toInt());
      if (!_suggestedColors.any((sc) => _colorDistance(sc, c) < 15)) {
        _suggestedColors.add(c);
      }
    }

    // Always include White & Black if not already present
    const white = Color(0xFFFFFFFF);
    const black = Color(0xFF000000);
    if (!_suggestedColors.any((c) => _colorDistance(c, white) < 15)) {
      _suggestedColors.add(white);
    }
    if (!_suggestedColors.any((c) => _colorDistance(c, black) < 15)) {
      _suggestedColors.add(black);
    }
  }

  double _colorDistance(Color a, Color b) {
    final dr = a.r - b.r;
    final dg = a.g - b.g;
    final db = a.b - b.b;
    return (dr * dr + dg * dg + db * db) * 255.0;
  }

  void _scheduleRemoval() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 60), () {
      _applyRemoval(recordHistory: false);
    });
  }

  void _applyRemoval({bool recordHistory = true}) {
    final source = _originalImage;
    if (source == null) return;

    setState(() => _isProcessing = true);

    if (_mode == BgRemovalMode.eraserBrush) {
      // In brush mode, we keep current processed image and only erase on tap/drag
      if (_processedImage == null) {
        _processedImage = img.Image.from(source);
        _previewBytes = Uint8List.fromList(img.encodePng(_processedImage!));
      }
      setState(() => _isProcessing = false);
      return;
    }

    final out = _executeBgRemoval(
      source: source,
      targetR: (_selectedColor.r * 255).round(),
      targetG: (_selectedColor.g * 255).round(),
      targetB: (_selectedColor.b * 255).round(),
      tolerance: _tolerance,
      floodFill: _mode == BgRemovalMode.edgeFloodFill,
    );

    final pngBytes = Uint8List.fromList(img.encodePng(out));

    if (recordHistory && _previewBytes != null) {
      _undoStack.add(_previewBytes!);
      if (_undoStack.length > 10) _undoStack.removeAt(0);
    }

    setState(() {
      _processedImage = out;
      _previewBytes = pngBytes;
      _isProcessing = false;
    });
  }

  img.Image _executeBgRemoval({
    required img.Image source,
    required int targetR,
    required int targetG,
    required int targetB,
    required double tolerance,
    required bool floodFill,
  }) {
    final out = source.numChannels < 4
        ? source.convert(numChannels: 4)
        : img.Image.from(source);
    final w = out.width;
    final h = out.height;

    final tolSq = tolerance * tolerance;

    double distSq(img.Pixel p) {
      final dr = p.r.toInt() - targetR;
      final dg = p.g.toInt() - targetG;
      final db = p.b.toInt() - targetB;
      return (dr * dr + dg * dg + db * db).toDouble();
    }

    bool isBackground(img.Pixel p) => distSq(p) <= tolSq;

    int featheredAlpha(img.Pixel p) {
      final d = distSq(p);
      if (d <= tolSq * 0.36) return 0;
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
          if (isBackground(out.getPixel(x, y))) {
            strip(x, y);
          }
        }
      }
      return out;
    }

    // 8-connected flood fill from image borders
    final visited = Uint8List(w * h);
    final queue = <int>[];

    void enqueue(int x, int y) {
      if (x < 0 || x >= w || y < 0 || y >= h) return;
      final idx = y * w + x;
      if (visited[idx] != 0) return;
      visited[idx] = 1;
      if (isBackground(out.getPixel(x, y))) {
        queue.add(idx);
        strip(x, y);
      }
    }

    for (var x = 0; x < w; x++) {
      enqueue(x, 0);
      enqueue(x, h - 1);
    }
    for (var y = 1; y < h - 1; y++) {
      enqueue(0, y);
      enqueue(w - 1, y);
    }

    var head = 0;
    while (head < queue.length) {
      final idx = queue[head++];
      final cx = idx % w;
      final cy = idx ~/ w;

      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          if (dx == 0 && dy == 0) continue;
          enqueue(cx + dx, cy + dy);
        }
      }
    }

    return out;
  }

  void _onCanvasTapOrDrag(Offset localPos, {bool isBrush = false}) {
    final renderBox =
        _imageKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || _originalImage == null) return;

    final size = renderBox.size;
    final imgW = _originalImage!.width;
    final imgH = _originalImage!.height;

    // Map widget coordinate to image pixel coordinate
    final scaleX = imgW / size.width;
    final scaleY = imgH / size.height;

    final px = (localPos.dx * scaleX).clamp(0, imgW - 1).toInt();
    final py = (localPos.dy * scaleY).clamp(0, imgH - 1).toInt();

    if (isBrush && _mode == BgRemovalMode.eraserBrush) {
      _eraseAt(px, py);
    } else {
      // Eyedropper: pick color at tapped location
      final pixel = _originalImage!.getPixel(px, py);
      final picked = Color.fromARGB(
        255,
        pixel.r.toInt(),
        pixel.g.toInt(),
        pixel.b.toInt(),
      );

      setState(() {
        _selectedColor = picked;
      });
      _applyRemoval();
    }
  }

  void _eraseAt(int cx, int cy) {
    if (_processedImage == null) return;
    final out = _processedImage!;
    final radius = _brushRadius.round();
    final rSq = radius * radius;

    final minX = (cx - radius).clamp(0, out.width - 1);
    final maxX = (cx + radius).clamp(0, out.width - 1);
    final minY = (cy - radius).clamp(0, out.height - 1);
    final maxY = (cy + radius).clamp(0, out.height - 1);

    for (var y = minY; y <= maxY; y++) {
      final dy = y - cy;
      for (var x = minX; x <= maxX; x++) {
        final dx = x - cx;
        if (dx * dx + dy * dy <= rSq) {
          final p = out.getPixel(x, y);
          out.setPixelRgba(x, y, p.r.toInt(), p.g.toInt(), p.b.toInt(), 0);
        }
      }
    }

    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 40), () {
      setState(() {
        _previewBytes = Uint8List.fromList(img.encodePng(out));
      });
    });
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final previous = _undoStack.removeLast();
    setState(() {
      _previewBytes = previous;
      _processedImage = img.decodeImage(previous);
    });
  }

  void _reset() {
    if (_originalImage == null) return;
    _undoStack.clear();
    setState(() {
      _tolerance = 25.0;
      _processedImage = img.Image.from(_originalImage!);
      _previewBytes = widget.imageBytes;
    });
    _applyRemoval(recordHistory: false);
  }

  void _saveAndApply() {
    final result = _previewBytes ?? widget.imageBytes;
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMobile = MediaQuery.of(context).size.width < 600;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Manual Background Remover',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            Text(
              widget.imageName,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Undo',
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: 'Reset to Original',
            onPressed: _reset,
            icon: const Icon(Icons.restart_alt_rounded),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: _saveAndApply,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Apply'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // --- 1. Interactive Preview Canvas ---
            Expanded(
              flex: isMobile ? 3 : 4,
              child: Container(
                color: scheme.surfaceContainerLowest,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Transparency Checkerboard Backdrop
                    const CustomPaint(painter: CheckerboardPainter()),

                    // Interactive image view
                    Center(
                      child: GestureDetector(
                        onTapDown: (details) {
                          _onCanvasTapOrDrag(
                            details.localPosition,
                            isBrush: _mode == BgRemovalMode.eraserBrush,
                          );
                        },
                        onPanUpdate: (details) {
                          if (_mode == BgRemovalMode.eraserBrush) {
                            _onCanvasTapOrDrag(
                              details.localPosition,
                              isBrush: true,
                            );
                          }
                        },
                        child: Container(
                          key: _imageKey,
                          constraints: BoxConstraints(
                            maxWidth: isMobile ? 340 : 500,
                            maxHeight: isMobile ? 300 : 420,
                          ),
                          child: _showOriginal
                              ? Image.memory(
                                  widget.imageBytes,
                                  fit: BoxFit.contain,
                                )
                              : _previewBytes != null
                                  ? Image.memory(
                                      _previewBytes!,
                                      fit: BoxFit.contain,
                                    )
                                  : const Center(
                                      child: CircularProgressIndicator(),
                                    ),
                        ),
                      ),
                    ),

                    if (_isProcessing)
                      Positioned(
                        top: 12,
                        right: 12,
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),

                    // Canvas Top Bar Overlay: Eyedropper Hint & Compare Button
                    Positioned(
                      top: 10,
                      left: 12,
                      right: 12,
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surface.withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.1),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _mode == BgRemovalMode.eraserBrush
                                      ? Icons.brush_rounded
                                      : Icons.colorize_rounded,
                                  size: 14,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  _mode == BgRemovalMode.eraserBrush
                                      ? 'Drag finger to erase background'
                                      : 'Tap image to select background color',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTapDown: (_) =>
                                setState(() => _showOriginal = true),
                            onTapUp: (_) =>
                                setState(() => _showOriginal = false),
                            onTapCancel: () =>
                                setState(() => _showOriginal = false),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surface.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: _showOriginal
                                      ? scheme.primary
                                      : scheme.outlineVariant,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.compare_rounded,
                                    size: 14,
                                    color: _showOriginal
                                        ? scheme.primary
                                        : scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Hold: Original',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: _showOriginal
                                          ? scheme.primary
                                          : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // --- 2. Bottom Controls Sheet ---
            Container(
              decoration: BoxDecoration(
                color: scheme.surface,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 8,
                    offset: const Offset(0, -2),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Mode Selector Chips
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final m in BgRemovalMode.values) ...[
                            ChoiceChip(
                              avatar: Icon(m.icon, size: 14),
                              label: Text(m.label,
                                  style: const TextStyle(fontSize: 12)),
                              selected: _mode == m,
                              onSelected: (sel) {
                                if (sel) {
                                  setState(() => _mode = m);
                                  _applyRemoval();
                                }
                              },
                            ),
                            const SizedBox(width: 6),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Color Picker Swatches (when not in pure eraser brush mode)
                    if (_mode != BgRemovalMode.eraserBrush) ...[
                      Row(
                        children: [
                          // Active Selected Color
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: _selectedColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: scheme.outline,
                                width: 2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Target Color:',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final c in _suggestedColors)
                                    GestureDetector(
                                      onTap: () {
                                        setState(() => _selectedColor = c);
                                        _applyRemoval();
                                      },
                                      child: Container(
                                        margin: const EdgeInsets.only(right: 6),
                                        width: 24,
                                        height: 24,
                                        decoration: BoxDecoration(
                                          color: c,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: _selectedColor == c
                                                ? scheme.primary
                                                : scheme.outlineVariant,
                                            width: _selectedColor == c ? 2 : 1,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),

                      // Tolerance Slider
                      Row(
                        children: [
                          Text('Tolerance',
                              style: Theme.of(context).textTheme.labelMedium),
                          const Spacer(),
                          Text(
                            '${_tolerance.round()}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 7,
                          ),
                        ),
                        child: Slider(
                          value: _tolerance,
                          min: 0,
                          max: 100,
                          divisions: 50,
                          onChanged: (v) {
                            setState(() => _tolerance = v);
                            _scheduleRemoval();
                          },
                        ),
                      ),
                    ] else ...[
                      // Brush Size Slider (when in eraser mode)
                      Row(
                        children: [
                          Text('Eraser Brush Radius',
                              style: Theme.of(context).textTheme.labelMedium),
                          const Spacer(),
                          Text(
                            '${_brushRadius.round()} px',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 7,
                          ),
                        ),
                        child: Slider(
                          value: _brushRadius,
                          min: 4,
                          max: 48,
                          divisions: 22,
                          onChanged: (v) => setState(() => _brushRadius = v),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

