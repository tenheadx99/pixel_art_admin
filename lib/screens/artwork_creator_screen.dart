import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/models/pixel_art.dart';
import '../core/rendering/art_preview_painter.dart';
import '../core/rendering/numbered_grid_overlay_painter.dart';
import '../core/schema/firestore_paths.dart';
import '../core/schema/remote_artwork.dart';
import '../services/catalog_service.dart';
import '../services/converter_service.dart';
import '../state/admin_state.dart';
import '../core/flavors.dart';
import '../widgets/art_preview.dart';
import '../widgets/artwork_preview_dialog.dart';
import '../widgets/category_dropdown_field.dart';
import '../widgets/color_picker_dialog.dart';
import '../widgets/curtain_compare_slider.dart';
import '../widgets/flavor_icon.dart';
import '../widgets/image_crop_dialog.dart';
import 'manual_background_remover_screen.dart';


/// Upload one or many PNGs/JPGs, tune grid size and color count with a live
/// preview (same quantization as the app's photo importer), optionally merge
/// similar palette colors, and publish — live or as a draft — to the
/// selected flavor's remote catalog. Settings apply to the whole batch.
class ArtworkCreatorScreen extends StatefulWidget {
  final int? initialStep;
  const ArtworkCreatorScreen({super.key, this.initialStep});

  @override
  State<ArtworkCreatorScreen> createState() => _ArtworkCreatorScreenState();
}

class _QueuedImage {
  final String fileName;
  Uint8List bytes;
  final Uint8List originalBytes;
  String name;
  Rect? cropRect;

  _QueuedImage({required this.fileName, required this.bytes, this.cropRect})
      : originalBytes = bytes,
        name = fileName
            .replaceAll(RegExp(r'\.[^.]+$'), '')
            .replaceAll(RegExp(r'[_-]+'), ' ');
}

class _ArtworkCreatorScreenState extends State<ArtworkCreatorScreen> {
  final _converter = ConverterService();
  final _category = TextEditingController(text: 'General');
  String _selectedTag = 'NEW';
  int? _tagDurationDays = 7;

  int? _computeTagExpiresAt() {
    if (_selectedTag == 'None' || _tagDurationDays == null) return null;
    return DateTime.now()
        .add(Duration(days: _tagDurationDays!))
        .millisecondsSinceEpoch;
  }
  final _nameEditor = TextEditingController();

  final List<_QueuedImage> _queue = [];
  int _selected = 0;
  PixelArt? _preview;
  String? _convertError;
  bool _converting = false;
  bool _publishing = false;
  Timer? _debounce;

  /// Palette number currently selected to highlight cells & inspect.
  int? _selectedColor;

  /// When true, next tapped color swatch absorbs `_selectedColor`.
  bool _mergeMode = false;

  /// Undo and redo history stacks for palette edits on `_preview`.
  static const int _undoCap = 50;
  final List<PixelArt> _undo = [];
  final List<PixelArt> _redo = [];

  /// When true, palette studio filters swatches to singletons / low cell count (< 1% or <= 2 cells).
  bool _filterLowUsageColors = false;

  /// Swatch density mode in palette studio (compact 36x36 vs standard 42x42).
  bool _compactSwatches = false;


  // Grid sizes the app supports plus larger showcase sizes; 128 caps the
  // Firestore doc at ~48 KB and the main-thread conversion stall. Larger art
  // is only published via the split toggle below, which the app colors one
  // 64x64 tile at a time.
  static const _gridSizes = [16, 24, 32, 48, 64, 96, 128];
  int _gridSize = 32;

  /// Split-artwork mode: one large doc (120→~42 KB … 192→~110 KB) the app
  /// slices into NxN tiles. Conversion stalls the main thread up to ~2x
  /// longer than 128 — one-time, behind the busy indicator.
  ///
  /// Sizes are multiples of 12 (LCM of 2/3/4) so every grid supports all
  /// three part layouts.
  static const _splitGridSizes = [120, 144, 168, 192];
  int _splitGridSize = 192;
  int _splitPartsX = 4;
  int _splitPartsY = 4;

  /// Artwork aspect preset; the source is center-cropped to it. The 3:4
  /// short edge stays a whole number for every offered grid size (all are
  /// multiples of 4).
  _ArtAspect _aspect = _ArtAspect.square;

  /// Target grid dims for a given long edge under the current aspect.
  (int, int) _dimsFor(int longEdge) => switch (_aspect) {
        _ArtAspect.square => (longEdge, longEdge),
        _ArtAspect.portrait => (longEdge * 3 ~/ 4, longEdge),
        _ArtAspect.landscape => (longEdge, longEdge * 3 ~/ 4),
      };

  (int, int) get _targetDims =>
      _dimsFor(_splitLarge ? _splitGridSize : _gridSize);

  (int, int) get _splitDims => _dimsFor(_splitGridSize);

  /// Split layouts valid for a w×h grid: candidates match the aspect (3×4
  /// only on portrait, 4×3 on landscape), divide each axis evenly, and keep
  /// tiles at or below 96px — the largest canvas the app has shipped.
  List<(int, int)> _validSplitLayouts(int w, int h) {
    final candidates = switch (_aspect) {
      _ArtAspect.square => const [(2, 2), (3, 3), (4, 4)],
      _ArtAspect.portrait => const [(2, 2), (3, 3), (3, 4), (4, 4)],
      _ArtAspect.landscape => const [(2, 2), (3, 3), (4, 3), (4, 4)],
    };
    return [
      for (final (px, py) in candidates)
        if (w % px == 0 && h % py == 0 && w ~/ px <= 96 && h ~/ py <= 96)
          (px, py),
    ];
  }

  /// Keeps the selected split layout valid when the aspect or grid changes,
  /// preferring the aspect-matched layout (3×4 portrait / 4×3 landscape —
  /// square tiles).
  void _fixSplitLayout() {
    final (w, h) = _splitDims;
    final valid = _validSplitLayouts(w, h);
    if (valid.contains((_splitPartsX, _splitPartsY))) return;
    final preferred = switch (_aspect) {
      _ArtAspect.square => (4, 4),
      _ArtAspect.portrait => (3, 4),
      _ArtAspect.landscape => (4, 3),
    };
    final (px, py) = valid.contains(preferred) ? preferred : valid.last;
    _splitPartsX = px;
    _splitPartsY = py;
  }

  bool _splitLarge = false;
  double _maxColors = 16;
  double _brightness = 0.0;
  double _contrast = 0.0;
  double _saturation = 0.0;
  int _difficulty = 1;
  bool _isPremium = false;
  bool _publishAsDraft = false;
  bool _removeWhiteBg = false;
  bool _floodFillBg = true;
  double _bgTolerance = 25.0;
  DitherMode _ditherMode = DitherMode.none;
  double _ditherIntensity = 0.8;
  double _outlineBoost = 0.0;
  bool _deduplicateColors = true;
  double _deduplicateThreshold = ConverterService.defaultSimilarColorThreshold;

  // Seasonal availability window
  bool _isSeasonal = false;
  DateTime? _availableFrom;
  DateTime? _availableUntil;

  // Additional target flavors to copy artwork to on publish
  final Set<String> _additionalTargetFlavors = {};

  // Phase 3: Grid, Numbers & Player View Overlay Toggles
  bool _showGridLines = false;
  bool _showNumbers = false;
  bool _uncoloredPlayerView = false;

  final _diamondCost = TextEditingController(text: '100');
  int _previewTab = 0; // 0 = Pixel Art, 1 = Reference, 2 = Side-by-Side, 3 = Curtain Split
  int _mobileTabIndex = 0; // 0 = Art & Palette, 1 = Settings, 2 = Publish
  int _desktopStepIndex = 0; // 0 = Source & Crop, 1 = Settings, 2 = Publish, 3 = View All
  bool _colorGradingExpanded = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialStep != null) {
      _desktopStepIndex = widget.initialStep!;
      _mobileTabIndex = widget.initialStep!;
    }
  }

  bool _isPresetActive(ColorPreset preset) {
    return (_brightness - preset.brightness).abs() < 0.01 &&
        (_contrast - preset.contrast).abs() < 0.01 &&
        (_saturation - preset.saturation).abs() < 0.01;
  }

  void _applyColorPreset(ColorPreset preset) {
    setState(() {
      _brightness = preset.brightness;
      _contrast = preset.contrast;
      _saturation = preset.saturation;
    });
    _scheduleConvert();
  }

  static String _formatDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _startNewArtwork() {
    setState(() {
      _queue.clear();
      _preview = null;
      _selected = 0;
      _nameEditor.clear();
      _selectedColor = null;
      _mergeMode = false;
      _undo.clear();
      _redo.clear();
      _convertError = null;
      _mobileTabIndex = 0;
      _desktopStepIndex = 0;
    });
    ArtPreviewPainter.clearCache();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _category.dispose();
    _nameEditor.dispose();
    _diamondCost.dispose();
    super.dispose();
  }

  _QueuedImage? get _current =>
      _queue.isEmpty ? null : _queue[_selected.clamp(0, _queue.length - 1)];

  Future<void> _pickImages() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.image,
      allowMultiple: true,
      withData: true,
    );
    if (picked == null) return;
    setState(() {
      for (final file in picked.files) {
        if (file.bytes != null) {
          _queue.add(_QueuedImage(
            fileName: file.name,
            bytes: file.bytes!,
            cropRect: null,
          ));
        }
      }
      if (_queue.isNotEmpty) _select(_queue.length - 1);
    });
    _scheduleConvert(immediate: true);
  }

  Future<void> _cropSelectedImage() async {
    final item = _current;
    if (item == null) return;
    final cropResult = await ImageCropDialog.show(
      context,
      bytes: item.bytes,
      initialCrop: item.cropRect,
      initialAspect: switch (_aspect) {
        _ArtAspect.square => '1:1',
        _ArtAspect.portrait => '3:4',
        _ArtAspect.landscape => '4:3',
      },
    );
    setState(() {
      item.cropRect = cropResult;
    });
    _scheduleConvert(immediate: true);
  }

  Future<void> _openManualBgRemover() async {
    final item = _current;
    if (item == null) return;
    final resultBytes = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (context) => ManualBackgroundRemoverScreen(
          imageBytes: item.bytes,
          imageName: item.name,
        ),
      ),
    );
    if (resultBytes != null && mounted) {
      setState(() {
        item.bytes = resultBytes;
      });
      _scheduleConvert(immediate: true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Manual background removal applied'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  void _select(int index) {
    _selected = index;
    _nameEditor.text = _queue[index].name;
    _selectedColor = null;
    _mergeMode = false;
    _undo.clear();
    _redo.clear();
  }

  /// Debounced so slider drags don't re-run main-thread quantization per tick.
  void _scheduleConvert({bool immediate = false}) {
    _debounce?.cancel();
    if (_current == null) return;
    setState(() {
      _converting = true;
      _selectedColor = null;
      _mergeMode = false;
    });
    _debounce = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 350),
      _convert,
    );
  }

  Future<void> _convert() async {
    final item = _current;
    if (item == null) return;
    // Let the busy indicator paint before the synchronous conversion stall.
    await Future<void>.delayed(const Duration(milliseconds: 16));
    if (!mounted) return;
    try {
      final art = _convertOne(item, id: 'preview_${DateTime.now().microsecondsSinceEpoch}');
      if (mounted) {
        setState(() {
          _preview = art;
          _undo.clear();
          _redo.clear();
          _selectedColor = null;
          _mergeMode = false;
          _convertError = null;
        });
      }

    } catch (e) {
      // Shown persistently in the preview area — a transient snackbar is too
      // easy to miss, leaving the preview inexplicably blank.
      if (mounted) {
        setState(() {
          _preview = null;
          _convertError = '$e';
        });
      }
    } finally {
      if (mounted) setState(() => _converting = false);
    }
  }

  PixelArt _convertOne(_QueuedImage item, {required String id}) {
    final (gridWidth, gridHeight) = _targetDims;
    final cost = _isPremium ? int.tryParse(_diamondCost.text.trim()) : null;
    final convertedArt = _converter.convert(
      bytes: item.bytes,
      id: id,
      name: item.name.isEmpty ? 'Untitled' : item.name,
      gridWidth: gridWidth,
      gridHeight: gridHeight,
      partsX: _splitLarge ? _splitPartsX : 1,
      partsY: _splitLarge ? _splitPartsY : 1,
      maxColors: _maxColors.round(),
      cropRect: item.cropRect,
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
      category: _category.text.trim().isEmpty ? 'General' : _category.text.trim(),
      difficulty: _difficulty,
      isPremium: _isPremium,
      diamondCost: cost,
      availableFrom: _isSeasonal ? _availableFrom : null,
      availableUntil: _isSeasonal ? _availableUntil : null,
      removeWhiteBackground: _removeWhiteBg,
      floodFillBackground: _floodFillBg,
      bgTolerance: _bgTolerance,
      outlineBoost: _outlineBoost,
      ditherMode: _ditherMode,
      ditherIntensity: _ditherIntensity,
      deduplicateColors: _deduplicateColors,
      deduplicateThreshold: _deduplicateThreshold,
    );
    return convertedArt.copyWith(
      tag: _selectedTag == 'None' ? null : _selectedTag,
      tagExpiresAt: _computeTagExpiresAt(),
      clearTag: _selectedTag == 'None',
      clearTagExpiresAt: _tagDurationDays == null,
    );
  }

  void _exportJsonDialog() {
    final preview = _preview;
    if (preview == null) return;
    final jsonString = const JsonEncoder.withIndent('  ').convert(preview.toJson());

    showDialog(
      context: context,
      builder: (context) {
        final screen = MediaQuery.of(context).size;
        return AlertDialog(
          title: Text('JSON Artwork Spec — ${preview.name}'),
          content: SizedBox(
            width: math.min(540, screen.width - 80),
            height: math.min(360, screen.height - 220),
            child: SelectableText(
              jsonString,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy JSON'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: jsonString));
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('JSON copied to clipboard')),
                );
              },
            ),
          ],
        );
      },
    );
  }

  static String _hexOf(Color c) {
    final argb = c.toARGB32();
    return (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
  }

  void _applyPaletteEdit(PixelArt next) {
    if (identical(next, _preview)) return;
    setState(() {
      if (_preview != null) {
        _undo.add(_preview!);
        if (_undo.length > _undoCap) _undo.removeAt(0);
      }
      _redo.clear();
      _preview = next;
      _mergeMode = false;
      if (_selectedColor != null && !next.colorMap.containsKey(_selectedColor)) {
        _selectedColor = null;
      }
    });
  }

  void _undoPaletteEdit() {
    if (_undo.isEmpty || _preview == null) return;
    setState(() {
      _redo.add(_preview!);
      _preview = _undo.removeLast();
      _mergeMode = false;
      if (_selectedColor != null && !_preview!.colorMap.containsKey(_selectedColor)) {
        _selectedColor = null;
      }
    });
  }

  void _redoPaletteEdit() {
    if (_redo.isEmpty || _preview == null) return;
    setState(() {
      _undo.add(_preview!);
      _preview = _redo.removeLast();
      _mergeMode = false;
      if (_selectedColor != null && !_preview!.colorMap.containsKey(_selectedColor)) {
        _selectedColor = null;
      }
    });
  }

  void _onSwatchTap(int number) {
    final preview = _preview;
    if (preview == null) return;
    HapticFeedback.selectionClick();
    if (_mergeMode && _selectedColor != null) {
      if (number == _selectedColor) {
        setState(() => _mergeMode = false); // Cancel merge
        return;
      }
      final merged = ConverterService.mergeColors(preview, _selectedColor!, number);
      _applyPaletteEdit(merged);
      setState(() => _selectedColor = number);
      return;
    }
    setState(() {
      _selectedColor = _selectedColor == number ? null : number;
      _mergeMode = false;
    });
  }

  Future<void> _replaceSelectedColor() async {
    final preview = _preview;
    final number = _selectedColor;
    if (preview == null || number == null) return;
    final current = preview.colorMap[number];
    if (current == null) return;
    final picked = await ColorPickerDialog.show(context, initial: current);
    if (picked == null) return;
    _applyPaletteEdit(ConverterService.replaceColor(preview, number, picked));
  }

  Future<void> _removeSelectedColor() async {
    final preview = _preview;
    final number = _selectedColor;
    if (preview == null || number == null || preview.colorMap.length <= 1) return;
    final count = ConverterService.usageCounts(preview)[number] ?? 0;
    if (count > 20) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Remove color $number?'),
          content: Text(
              '$count cells become empty (transparent). You can undo this afterwards.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    _applyPaletteEdit(ConverterService.removeColor(preview, number));
  }

  Future<void> _autoMergeDialog() async {
    final preview = _preview;
    if (preview == null || preview.colorMap.length <= 1) return;
    var threshold = 24.0;
    var after = ConverterService.mergeSimilar(preview, threshold).colorMap.length;
    final apply = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Auto-merge similar colors'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Merges palette colors closer than the threshold, '
                  'keeping the more-used color of each pair.'),
              const SizedBox(height: 12),
              Text('Threshold: ${threshold.round()} (RGB distance)'),
              Slider(
                value: threshold,
                min: 4,
                max: 96,
                divisions: 23,
                label: '${threshold.round()}',
                onChanged: (v) => setLocal(() => threshold = v),
                onChangeEnd: (v) => setLocal(() {
                  after = ConverterService.mergeSimilar(preview, v).colorMap.length;
                }),
              ),
              Text(
                '${preview.colorMap.length} colors → $after colors',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Merge'),
            ),
          ],
        ),
      ),
    );
    if (apply != true || _preview == null) return;
    final merged = ConverterService.mergeSimilar(_preview!, threshold);
    if (merged.colorMap.length == _preview!.colorMap.length) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No colors close enough to merge at this threshold')),
        );
      }
      return;
    }
    _applyPaletteEdit(merged);
  }

  void _compactPalette() {
    final preview = _preview;
    if (preview == null) return;
    final compacted = ConverterService.compactPalette(preview);
    if (identical(compacted, preview)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Palette is already compact (1..N)')),
      );
      return;
    }
    _applyPaletteEdit(compacted);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Palette renumbered 1–${compacted.colorMap.length}')),
    );
  }

  void _cleanOrphanPixels() {
    final preview = _preview;
    if (preview == null) return;
    final orphansBefore = ConverterService.countOrphanPixels(preview);
    if (orphansBefore == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No orphan pixels detected')),
      );
      return;
    }
    final cleaned = ConverterService.despeckle(preview);
    final orphansAfter = ConverterService.countOrphanPixels(cleaned);
    final removed = orphansBefore - orphansAfter;
    _applyPaletteEdit(cleaned);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Cleaned $removed orphan pixel(s)'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _mergeSimilarColorPair(int colorA, int colorB) {
    final preview = _preview;
    if (preview == null) return;
    final counts = ConverterService.usageCounts(preview);
    final keep = (counts[colorA] ?? 0) >= (counts[colorB] ?? 0) ? colorA : colorB;
    final drop = keep == colorA ? colorB : colorA;
    final merged = ConverterService.mergeColors(preview, drop, keep);
    _applyPaletteEdit(merged);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Merged color #$drop into #$keep'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _mergeAllSimilarColors() {
    final preview = _preview;
    if (preview == null) return;
    final merged = ConverterService.mergeSimilar(
      preview,
      ConverterService.defaultSimilarColorThreshold,
    );
    final countBefore = preview.colorMap.length;
    final countAfter = merged.colorMap.length;
    final mergedCount = countBefore - countAfter;
    if (mergedCount <= 0) return;
    _applyPaletteEdit(merged);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Merged $mergedCount similar color(s)'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget? _buildGridNumbersOverlay(PixelArt art) {
    final hasNumberedOverlay =
        _showGridLines || _showNumbers || _uncoloredPlayerView;
    final hasSplit = art.isSplit;
    if (!hasNumberedOverlay && !hasSplit) return null;

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasNumberedOverlay)
            CustomPaint(
              painter: NumberedGridOverlayPainter(
                art: art,
                showGridLines: _showGridLines,
                showNumbers: _showNumbers,
                uncoloredPlayerView: _uncoloredPlayerView,
                highlightedColor: _selectedColor,
              ),
            ),
          if (hasSplit)
            CustomPaint(
              painter: _TileBoundaryPainter(
                partsX: art.partsX,
                partsY: art.partsY,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPlayabilityAuditCard(BuildContext context, PixelArt preview) {
    final scheme = Theme.of(context).colorScheme;
    final audit = ConverterService.estimatePlayability(preview);
    final orphanCount = ConverterService.countOrphanPixels(preview);
    final similarPairs =
        ConverterService.findSimilarColorPairs(preview);

    final suggestedDiffName = switch (audit.suggestedDifficulty) {
      1 => 'Easy',
      2 => 'Medium',
      3 => 'Hard',
      _ => 'Custom',
    };
    final currentDiffName = switch (_difficulty) {
      1 => 'Easy',
      2 => 'Medium',
      3 => 'Hard',
      _ => 'Custom',
    };

    final hasIssues = orphanCount > 0 || similarPairs.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hasIssues
              ? Colors.amber.shade700.withValues(alpha: 0.4)
              : scheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with status indicator
          Row(
            children: [
              Icon(
                hasIssues
                    ? Icons.health_and_safety_outlined
                    : Icons.verified_outlined,
                size: 16,
                color: hasIssues ? Colors.amber.shade800 : Colors.green.shade700,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Playability & Quality Audit',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: hasIssues
                      ? Colors.amber.withValues(alpha: 0.15)
                      : Colors.green.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  hasIssues ? 'Needs Attention' : 'Optimal',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color:
                        hasIssues ? Colors.amber.shade900 : Colors.green.shade800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // 1. Playtime & Difficulty recommendation
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.schedule_rounded,
                            size: 14, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Est. Playtime: ${audit.minMinutes}–${audit.maxMinutes} mins',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Suggested Difficulty: $suggestedDiffName (Current: $currentDiffName)',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              if (_difficulty != audit.suggestedDifficulty) ...[
                const SizedBox(width: 6),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                  ),
                  onPressed: () {
                    setState(() {
                      _difficulty = audit.suggestedDifficulty;
                      if (_preview != null) {
                        _preview = _preview!.copyWith(
                          difficulty: audit.suggestedDifficulty,
                        );
                      }
                    });
                  },
                  child: Text('Set $suggestedDiffName'),
                ),
              ],
            ],
          ),
          const Divider(height: 16),

          // 2. Orphan pixel analysis
          Row(
            children: [
              Icon(
                orphanCount > 0
                    ? Icons.warning_amber_rounded
                    : Icons.check_circle_outline_rounded,
                size: 16,
                color:
                    orphanCount > 0 ? Colors.orange.shade800 : Colors.green.shade700,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  orphanCount > 0
                      ? '$orphanCount isolated orphan pixel(s)'
                      : '0 orphan pixels — clean patches',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: orphanCount > 0
                            ? Colors.orange.shade900
                            : scheme.onSurface,
                        fontWeight: orphanCount > 0
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                ),
              ),
              if (orphanCount > 0) ...[
                const SizedBox(width: 6),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                    backgroundColor: Colors.orange.shade800,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
                  label: const Text('Despeckle'),
                  onPressed: _cleanOrphanPixels,
                ),
              ],
            ],
          ),

          // 3. Similar color pairs analysis
          if (similarPairs.isNotEmpty) ...[
            const Divider(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.palette_outlined,
                    size: 16, color: Colors.amber.shade900),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Text(
                            '${similarPairs.length} visually indistinguishable color pair(s):',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: Colors.amber.shade900,
                                ),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 0),
                              backgroundColor: Colors.amber.shade800,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.merge_type_rounded, size: 14),
                            label: const Text('Merge All'),
                            onPressed: _mergeAllSimilarColors,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final pair in similarPairs.take(4))
                            ActionChip(
                              avatar: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: preview.colorMap[pair.colorA] ??
                                          Colors.transparent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      color: preview.colorMap[pair.colorB] ??
                                          Colors.transparent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                              ),
                              label: Text(
                                '#${pair.colorA} & #${pair.colorB} (ΔE ${pair.distance.toStringAsFixed(1)}) — Merge',
                                style: const TextStyle(fontSize: 11),
                              ),
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              onPressed: () => _mergeSimilarColorPair(
                                  pair.colorA, pair.colorB),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _slug(String name) => name
      .toLowerCase()
      .trim()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  /// Publishes the whole queue. The currently selected image keeps its
  /// (possibly color-merged) preview; the rest are converted fresh with the
  /// shared settings.
  Future<void> _publishAll() async {
    if (_queue.isEmpty) return;
    setState(() => _publishing = true);
    final catalog = context.read<CatalogService>();
    final flavorId = context.read<AdminState>().flavor.id;

    try {
      // Convert everything first, then commit the whole queue as ONE batch
      // (one round trip, one catalogVersion bump, all-or-nothing).
      final toPublish = <RemoteArtwork>[];
      for (var i = 0; i < _queue.length; i++) {
        final item = _queue[i];
        final id = '${FirestorePaths.remoteArtIdPrefix}${_slug(item.name)}_'
            '${DateTime.now().millisecondsSinceEpoch + i}';
        PixelArt art;
        if (i == _selected && _preview != null) {
          final p = _preview!;
          final cost =
              _isPremium ? int.tryParse(_diamondCost.text.trim()) : null;
          art = PixelArt(
            id: id,
            name: item.name,
            gridWidth: p.gridWidth,
            gridHeight: p.gridHeight,
            grid: p.grid,
            colorMap: p.colorMap,
            category: _category.text.trim().isEmpty
                ? 'General'
                : _category.text.trim(),
            difficulty: _difficulty,
            isPremium: _isPremium,
            tag: _selectedTag == 'None' ? null : _selectedTag,
            tagExpiresAt: _computeTagExpiresAt(),
            diamondCost: cost,
            availableFrom: _isSeasonal ? _availableFrom : null,
            availableUntil: _isSeasonal ? _availableUntil : null,
            partsX: p.partsX,
            partsY: p.partsY,
          );
        } else {
          art = _convertOne(item, id: id);
        }
        toPublish.add(RemoteArtwork(
          art: art,
          visible: !_publishAsDraft,
          minAppVersion: RemoteArtwork.requiredMinAppVersion(art, flavorId: flavorId),
        ));
      }
      await catalog.publishArtworks(flavorId, toPublish);

      // Also copy to additional target flavors if selected
      if (_additionalTargetFlavors.isNotEmpty) {
        for (final targetFlavor in _additionalTargetFlavors) {
          final copyPublish = <RemoteArtwork>[];
          final timestamp = DateTime.now().millisecondsSinceEpoch;
          for (var i = 0; i < toPublish.length; i++) {
            final orig = toPublish[i];
            final copyId =
                '${FirestorePaths.remoteArtIdPrefix}${_slug(orig.art.name)}_'
                '${timestamp + i + 1000}';
            final artCopy = PixelArt(
              id: copyId,
              name: orig.art.name,
              gridWidth: orig.art.gridWidth,
              gridHeight: orig.art.gridHeight,
              grid: orig.art.grid.map((r) => List<int>.from(r)).toList(),
              colorMap: Map<int, Color>.from(orig.art.colorMap),
              thumbnailPath: orig.art.thumbnailPath,
              category: orig.art.category,
              difficulty: orig.art.difficulty,
              isPremium: orig.art.isPremium,
              tag: orig.art.tag,
              tagExpiresAt: orig.art.tagExpiresAt,
              diamondCost: orig.art.diamondCost,
              availableFrom: orig.art.availableFrom,
              availableUntil: orig.art.availableUntil,
              partsX: orig.art.partsX,
              partsY: orig.art.partsY,
            );
            copyPublish.add(RemoteArtwork(
              art: artCopy,
              visible: !_publishAsDraft,
              minAppVersion: RemoteArtwork.requiredMinAppVersion(
                artCopy,
                flavorId: targetFlavor,
              ),
            ));
          }
          await catalog.publishArtworks(targetFlavor, copyPublish);
        }
      }

      if (mounted) {
        final currentName = flavorById(flavorId).displayName;
        final extraNames = _additionalTargetFlavors
            .map((id) => flavorById(id).displayName)
            .join(', ');
        final msg = _additionalTargetFlavors.isEmpty
            ? (_publishAsDraft
                ? 'Saved ${toPublish.length} draft(s) to $currentName'
                : 'Published ${toPublish.length} artwork(s) to $currentName')
            : (_publishAsDraft
                ? 'Saved ${toPublish.length} draft(s) to $currentName and $extraNames'
                : 'Published ${toPublish.length} artwork(s) to $currentName and $extraNames');

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Colors.green.shade700,
          ),
        );
        setState(() {
          _queue.clear();
          _additionalTargetFlavors.clear();
          _preview = null;
          _selected = 0;
          _nameEditor.clear();
          _selectedColor = null;
          _mergeMode = false;
          _undo.clear();
          _redo.clear();
        });
        ArtPreviewPainter.clearCache();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Publish failed — nothing was written: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  // ─── UI building blocks ────────────────────────────────────────────────

  Widget _sectionCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }

  /// Labeled slider row with a value badge and an optional reset button that
  /// appears only when the value differs from its default.
  Widget _sliderRow(
    BuildContext context, {
    required String label,
    required String value,
    VoidCallback? onReset,
    required Widget slider,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                value,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            if (onReset != null)
              IconButton(
                onPressed: onReset,
                icon: const Icon(Icons.replay_rounded, size: 18),
                tooltip: 'Reset',
                visualDensity: VisualDensity.compact,
                constraints:
                    const BoxConstraints(minWidth: 32, minHeight: 32),
              ),
          ],
        ),
        slider,
      ],
    );
  }

  Widget _statChip(BuildContext context, IconData icon, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.primary),
          const SizedBox(width: 5),
          Text(text, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }

  Widget _imagesSection(BuildContext context) {
    return _sectionCard(
      context,
      icon: Icons.photo_library_rounded,
      title: _queue.isEmpty
          ? 'Images'
          : 'Images (${_queue.length} in batch)',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _pickImages,
              icon: const Icon(Icons.add_photo_alternate_rounded),
              label: Text(
                  _queue.isEmpty ? 'Choose images (PNG/JPG)' : 'Add more'),
            ),
            if (_queue.isNotEmpty)
              Tooltip(
                message: 'Clear queue and start a fresh artwork',
                child: OutlinedButton.icon(
                  onPressed: _startNewArtwork,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('New artwork'),
                ),
              ),
            if (_current != null)
              OutlinedButton.icon(
                onPressed: _cropSelectedImage,
                icon: Icon(
                  Icons.crop_rounded,
                  color: _current?.cropRect != null ? Colors.amber : null,
                ),
                label: Text(
                  _current?.cropRect != null ? 'Cropped' : 'Crop image',
                ),
              ),
          ],
        ),
        if (_queue.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < _queue.length; i++)
                InputChip(
                  avatar: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.memory(
                      _queue[i].bytes,
                      width: 20,
                      height: 20,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          const Icon(Icons.image_outlined, size: 16),
                    ),
                  ),
                  label: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      _queue[i].name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  selected: i == _selected,
                  onSelected: (_) {
                    setState(() => _select(i));
                    _scheduleConvert(immediate: true);
                  },
                  onDeleted: () {
                    setState(() {
                      _queue.removeAt(i);
                      if (_queue.isEmpty) {
                        _preview = null;
                      } else {
                        _select(_selected.clamp(0, _queue.length - 1));
                      }
                    });
                    if (_queue.isNotEmpty) {
                      _scheduleConvert(immediate: true);
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _nameEditor,
            decoration: const InputDecoration(
              labelText: 'Name (selected image)',
              prefixIcon: Icon(Icons.badge_rounded),
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) {
              _current?.name = v;
              if (_preview != null) {
                setState(() {
                  _preview = _preview!.copyWith(
                    name: v.trim().isEmpty ? 'Untitled' : v.trim(),
                  );
                });
              }
            },
          ),
        ],
      ],
    );
  }

  Widget _conversionSection(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMobile = MediaQuery.of(context).size.width < 600;

    return _sectionCard(
      context,
      icon: Icons.tune_rounded,
      title: 'Conversion settings',
      children: [
        // --- 1. Core Dimensions & Grid ---
        if (isMobile) ...[
          Text('Aspect', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<_ArtAspect>(
              segments: [
                for (final a in _ArtAspect.values)
                  ButtonSegment(value: a, label: Text(a.label)),
              ],
              selected: {_aspect},
              onSelectionChanged: (s) {
                setState(() {
                  _aspect = s.first;
                  _fixSplitLayout();
                });
                _scheduleConvert();
              },
            ),
          ),
        ] else ...[
          Row(
            children: [
              Text('Aspect', style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(width: 12),
              Expanded(
                child: SegmentedButton<_ArtAspect>(
                  segments: [
                    for (final a in _ArtAspect.values)
                      ButtonSegment(value: a, label: Text(a.label)),
                  ],
                  selected: {_aspect},
                  onSelectionChanged: (s) {
                    setState(() {
                      _aspect = s.first;
                      _fixSplitLayout();
                    });
                    _scheduleConvert();
                  },
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enable Split Mode'),
          value: _splitLarge,
          onChanged: (v) {
            setState(() => _splitLarge = v);
            _scheduleConvert();
          },
        ),
        if (_splitLarge)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Split grid',
                    style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final size in _splitGridSizes)
                      ChoiceChip(
                        label: Text(
                            '${_dimsFor(size).$1}×${_dimsFor(size).$2}'),
                        selected: _splitGridSize == size,
                        onSelected: (_) {
                          setState(() {
                            _splitGridSize = size;
                            _fixSplitLayout();
                          });
                          _scheduleConvert();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text('Parts', style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (px, py)
                        in _validSplitLayouts(_splitDims.$1, _splitDims.$2))
                      ChoiceChip(
                        label: Text('$px×$py · '
                            '${_splitDims.$1 ~/ px}×${_splitDims.$2 ~/ py}px'),
                        selected: _splitPartsX == px && _splitPartsY == py,
                        onSelected: (_) {
                          setState(() {
                            _splitPartsX = px;
                            _splitPartsY = py;
                          });
                          _scheduleConvert();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        if (!_splitLarge) ...[
          Text('Grid presets', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final size in _gridSizes)
                ChoiceChip(
                  label: Text('${_dimsFor(size).$1}×${_dimsFor(size).$2}'),
                  selected: _gridSize == size,
                  onSelected: (selected) {
                    if (selected) {
                      setState(() => _gridSize = size);
                      _scheduleConvert(immediate: true);
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        _sliderRow(
          context,
          label: 'Max colors',
          value: '${_maxColors.round()}',
          slider: Slider(
            value: _maxColors,
            min: 4,
            max: 32,
            divisions: 28,
            label: '${_maxColors.round()}',
            onChanged: (v) {
              setState(() => _maxColors = v);
              _scheduleConvert();
            },
          ),
        ),

        const Divider(height: 24),

        // --- 2. Color Mood & Grading ---
        Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Column(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(
                    () => _colorGradingExpanded = !_colorGradingExpanded),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      Icon(Icons.palette_outlined,
                          size: 16, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Color grading preset',
                          style:
                              Theme.of(context).textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                      if (_brightness != 0 ||
                          _contrast != 0 ||
                          _saturation != 0) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Active',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Icon(
                        _colorGradingExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              if (_colorGradingExpanded) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final preset in ColorPreset.values)
                            ChoiceChip(
                              label: Text(preset.label),
                              selected: _isPresetActive(preset),
                              onSelected: (_) => _applyColorPreset(preset),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _sliderRow(
                        context,
                        label: 'Brightness',
                        value: '${(_brightness * 100).round()}%',
                        onReset: _brightness == 0
                            ? null
                            : () {
                                setState(() => _brightness = 0);
                                _scheduleConvert();
                              },
                        slider: Slider(
                          value: _brightness,
                          min: -0.5,
                          max: 0.5,
                          divisions: 20,
                          label: '${(_brightness * 100).round()}%',
                          onChanged: (v) {
                            setState(() => _brightness = v);
                            _scheduleConvert();
                          },
                        ),
                      ),
                      _sliderRow(
                        context,
                        label: 'Contrast',
                        value: '${(_contrast * 100).round()}%',
                        onReset: _contrast == 0
                            ? null
                            : () {
                                setState(() => _contrast = 0);
                                _scheduleConvert();
                              },
                        slider: Slider(
                          value: _contrast,
                          min: -0.5,
                          max: 0.5,
                          divisions: 20,
                          label: '${(_contrast * 100).round()}%',
                          onChanged: (v) {
                            setState(() => _contrast = v);
                            _scheduleConvert();
                          },
                        ),
                      ),
                      _sliderRow(
                        context,
                        label: 'Saturation',
                        value: '${(_saturation * 100).round()}%',
                        onReset: _saturation == 0
                            ? null
                            : () {
                                setState(() => _saturation = 0);
                                _scheduleConvert();
                              },
                        slider: Slider(
                          value: _saturation,
                          min: -0.5,
                          max: 0.5,
                          divisions: 20,
                          label: '${(_saturation * 100).round()}%',
                          onChanged: (v) {
                            setState(() => _saturation = v);
                            _scheduleConvert();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        const Divider(height: 24),

        // --- 3. Background Clean-up ---
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Remove background'),
          value: _removeWhiteBg,
          onChanged: (v) {
            setState(() => _removeWhiteBg = v);
            _scheduleConvert();
          },
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _current == null ? null : _openManualBgRemover,
                icon: const Icon(Icons.colorize_rounded, size: 16),
                label: const Text('Manual Background Remover'),
              ),
              if (_current != null &&
                  _current!.bytes != _current!.originalBytes) ...[
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _current!.bytes = _current!.originalBytes;
                    });
                    _scheduleConvert(immediate: true);
                  },
                  icon: const Icon(Icons.undo_rounded, size: 14),
                  label: const Text('Revert to original',
                      style: TextStyle(fontSize: 11)),
                ),
              ],
            ],
          ),
        ),
        if (_removeWhiteBg)
          Container(
            margin: const EdgeInsets.only(top: 4, bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Material(
                  color: Colors.transparent,
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Edge-inward only (flood fill)'),
                    subtitle: const Text(
                        'Strips from outer borders inward; preserves interior regions of similar color'),
                    value: _floodFillBg,
                    onChanged: (v) {
                      setState(() => _floodFillBg = v);
                      _scheduleConvert();
                    },
                  ),
                ),
                _sliderRow(
                  context,
                  label: 'Color tolerance',
                  value: '${_bgTolerance.round()}',
                  onReset: _bgTolerance == 25.0
                      ? null
                      : () {
                          setState(() => _bgTolerance = 25.0);
                          _scheduleConvert();
                        },
                  slider: Slider(
                    value: _bgTolerance,
                    min: 0,
                    max: 100,
                    divisions: 20,
                    label: '${_bgTolerance.round()}',
                    onChanged: (v) {
                      setState(() => _bgTolerance = v);
                      _scheduleConvert();
                    },
                  ),
                ),
              ],
            ),
          ),

        const Divider(height: 24),

        // --- 4. Dithering & Deduplication ---
        Row(
          children: [
            Icon(Icons.blur_on_rounded, size: 16, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Dithering & Deduplication',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text('Dithering', style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<DitherMode>(
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 4, vertical: 0),
              ),
            ),
            segments: const [
              ButtonSegment(
                value: DitherMode.none,
                label: Text('Flat'),
                icon: Icon(Icons.crop_square_rounded, size: 14),
              ),
              ButtonSegment(
                value: DitherMode.floydSteinberg,
                label: Text('Smooth'),
                icon: Icon(Icons.gradient_rounded, size: 14),
              ),
              ButtonSegment(
                value: DitherMode.bayer,
                label: Text('Retro'),
                icon: Icon(Icons.grid_4x4_rounded, size: 14),
              ),
            ],
            selected: {_ditherMode},
            onSelectionChanged: (s) {
              setState(() => _ditherMode = s.first);
              _scheduleConvert();
            },
          ),
        ),
        if (_ditherMode != DitherMode.none) ...[
          const SizedBox(height: 8),
          _sliderRow(
            context,
            label: 'Dither intensity',
            value: '${(_ditherIntensity * 100).round()}%',
            onReset: _ditherIntensity == 0.8
                ? null
                : () {
                    setState(() => _ditherIntensity = 0.8);
                    _scheduleConvert();
                  },
            slider: Slider(
              value: _ditherIntensity,
              min: 0.1,
              max: 1.0,
              divisions: 18,
              label: '${(_ditherIntensity * 100).round()}%',
              onChanged: (v) {
                setState(() => _ditherIntensity = v);
                _scheduleConvert();
              },
            ),
          ),
        ],
        const SizedBox(height: 8),
        _sliderRow(
          context,
          label: 'Outline boost (sharp edges)',
          value: '${(_outlineBoost * 100).round()}%',
          onReset: _outlineBoost == 0.0
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  setState(() => _outlineBoost = 0.0);
                  _scheduleConvert();
                },
          slider: Slider(
            value: _outlineBoost,
            min: 0.0,
            max: 1.0,
            divisions: 10,
            label: '${(_outlineBoost * 100).round()}%',
            onChanged: (v) {
              setState(() => _outlineBoost = v);
              _scheduleConvert();
            },
          ),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Deduplicate similar colors'),
          subtitle: const Text(
              'Treats near-identical shades as a single color to keep palette distinct'),
          value: _deduplicateColors,
          onChanged: (v) {
            setState(() => _deduplicateColors = v);
            _scheduleConvert();
          },
        ),
        if (_deduplicateColors)
          _sliderRow(
            context,
            label: 'Similarity tolerance',
            value: '${_deduplicateThreshold.round()}',
            onReset: _deduplicateThreshold ==
                    ConverterService.defaultSimilarColorThreshold
                ? null
                : () {
                    setState(() => _deduplicateThreshold =
                        ConverterService.defaultSimilarColorThreshold);
                    _scheduleConvert();
                  },
            slider: Slider(
              value: _deduplicateThreshold,
              min: 20,
              max: 90,
              divisions: 70,
              label: '${_deduplicateThreshold.round()}',
              onChanged: (v) {
                setState(() => _deduplicateThreshold = v);
                _scheduleConvert();
              },
            ),
          ),
      ],
    );
  }

  Widget _publishSection(BuildContext context, {required bool showButtons}) {
    final flavor = context.watch<AdminState>().flavor;
    final isMobile = MediaQuery.of(context).size.width < 600;
    return _sectionCard(
      context,
      icon: Icons.rocket_launch_rounded,
      title: 'Catalog details & publish',
      children: [
        CategoryDropdownField(
          controller: _category,
          labelText: 'Category (whole batch)',
          onChanged: (v) {
            if (_preview != null) {
              setState(() {
                _preview = _preview!.copyWith(
                  category: v.trim().isEmpty ? 'General' : v.trim(),
                );
              });
            }
          },
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _selectedTag,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Artwork Tag (Default: NEW)',
            prefixIcon: Icon(Icons.label_rounded, color: Colors.blueAccent),
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: const [
            DropdownMenuItem(value: 'NEW', child: Text('NEW (Default)')),
            DropdownMenuItem(value: 'HOT', child: Text('HOT')),
            DropdownMenuItem(value: 'POPULAR', child: Text('POPULAR')),
            DropdownMenuItem(value: 'TRENDING', child: Text('TRENDING')),
            DropdownMenuItem(value: 'None', child: Text('None (No Tag)')),
          ],
          onChanged: (v) {
            setState(() {
              _selectedTag = v ?? 'NEW';
              _tagDurationDays = _selectedTag == 'NEW' ? 7 : null;
              if (_preview != null) {
                _preview = _preview!.copyWith(
                  tag: _selectedTag == 'None' ? null : _selectedTag,
                  tagExpiresAt: _computeTagExpiresAt(),
                  clearTag: _selectedTag == 'None',
                  clearTagExpiresAt: _tagDurationDays == null,
                );
              }
            });
          },
        ),
        if (_selectedTag != 'None') ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<int?>(
            key: ValueKey('tag_duration_$_selectedTag'),
            initialValue: _tagDurationDays,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Tag Expiration',
              prefixIcon: Icon(Icons.timer_outlined, color: Colors.blueAccent),
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: const [
              DropdownMenuItem<int?>(value: 7, child: Text('7 days (Recommended for NEW)')),
              DropdownMenuItem<int?>(value: 14, child: Text('14 days')),
              DropdownMenuItem<int?>(value: 30, child: Text('30 days')),
              DropdownMenuItem<int?>(value: null, child: Text('Never expire (Always shown)')),
            ],
            onChanged: (days) {
              setState(() {
                _tagDurationDays = days;
                if (_preview != null) {
                  _preview = _preview!.copyWith(
                    tagExpiresAt: _computeTagExpiresAt(),
                    clearTagExpiresAt: days == null,
                  );
                }
              });
            },
          ),
        ],
        const SizedBox(height: 14),
        if (isMobile) ...[
          Text('Difficulty', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('Easy')),
                ButtonSegment(value: 2, label: Text('Medium')),
                ButtonSegment(value: 3, label: Text('Hard')),
              ],
              selected: {_difficulty},
              onSelectionChanged: (s) => setState(() {
                _difficulty = s.first;
                if (_preview != null) {
                  _preview = _preview!.copyWith(difficulty: s.first);
                }
              }),
            ),
          ),
        ] else ...[
          Row(
            children: [
              const Text('Difficulty'),
              const SizedBox(width: 12),
              Expanded(
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 1, label: Text('Easy')),
                    ButtonSegment(value: 2, label: Text('Medium')),
                    ButtonSegment(value: 3, label: Text('Hard')),
                  ],
                  selected: {_difficulty},
                  onSelectionChanged: (s) => setState(() {
                    _difficulty = s.first;
                    if (_preview != null) {
                      _preview = _preview!.copyWith(difficulty: s.first);
                    }
                  }),
                ),
              ),
            ],
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Premium artwork'),
          value: _isPremium,
          onChanged: (v) => setState(() {
            _isPremium = v;
            if (_preview != null) {
              final cost = v ? int.tryParse(_diamondCost.text.trim()) : null;
              _preview = _preview!.copyWith(isPremium: v, diamondCost: cost);
            }
          }),
        ),
        if (_isPremium)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: TextField(
              controller: _diamondCost,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Diamond unlock cost (default 100)',
                prefixIcon: Icon(Icons.diamond_rounded),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) {
                if (_preview != null && _isPremium) {
                  final cost = int.tryParse(_diamondCost.text.trim());
                  setState(() {
                    _preview = _preview!.copyWith(diamondCost: cost);
                  });
                }
              },
            ),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Seasonal / Limited-time artwork'),
          subtitle: Text(_isSeasonal && _availableFrom != null && _availableUntil != null
              ? 'Active: ${_formatDate(_availableFrom!)} to ${_formatDate(_availableUntil!)}'
              : 'Appears in catalog only between specified dates'),
          value: _isSeasonal,
          onChanged: (v) async {
            if (v && (_availableFrom == null || _availableUntil == null)) {
              final range = await showDateRangePicker(
                context: context,
                firstDate: DateTime.now().subtract(const Duration(days: 30)),
                lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
                initialDateRange: DateTimeRange(
                  start: DateTime.now(),
                  end: DateTime.now().add(const Duration(days: 14)),
                ),
              );
              if (range != null) {
                setState(() {
                  _isSeasonal = true;
                  _availableFrom = range.start;
                  _availableUntil = range.end;
                  if (_preview != null) {
                    _preview = _preview!.copyWith(
                      availableFrom: range.start,
                      availableUntil: range.end,
                    );
                  }
                });
              }
            } else {
              setState(() {
                _isSeasonal = v;
                if (!v) {
                  _availableFrom = null;
                  _availableUntil = null;
                  if (_preview != null) {
                    _preview = _preview!.copyWith(
                      availableFrom: null,
                      availableUntil: null,
                    );
                  }
                }
              });
            }
          },
        ),
        if (_isSeasonal && _availableFrom != null && _availableUntil != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.date_range_rounded, size: 16),
              label: Text(
                  'Change dates (${_formatDate(_availableFrom!)} – ${_formatDate(_availableUntil!)})'),
              onPressed: () async {
                final range = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime.now().subtract(const Duration(days: 30)),
                  lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
                  initialDateRange: DateTimeRange(
                    start: _availableFrom!,
                    end: _availableUntil!,
                  ),
                );
                if (range != null) {
                  setState(() {
                    _availableFrom = range.start;
                    _availableUntil = range.end;
                    if (_preview != null) {
                      _preview = _preview!.copyWith(
                        availableFrom: range.start,
                        availableUntil: range.end,
                      );
                    }
                  });
                }
              },
            ),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Publish as draft'),
          subtitle:
              const Text('Hidden from users until made visible in Artworks'),
          value: _publishAsDraft,
          onChanged: (v) => setState(() => _publishAsDraft = v),
        ),
        const SizedBox(height: 8),
        Text(
          'Also Publish to Other Apps:',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final f in kFlavors.where((f) => f.id != flavor.id))
              FilterChip(
                avatar: FlavorIcon(flavor: f, size: 16),
                label:
                    Text(f.displayName, style: const TextStyle(fontSize: 12)),
                selected: _additionalTargetFlavors.contains(f.id),
                selectedColor: f.brandColor.withValues(alpha: 0.18),
                checkmarkColor: f.brandColor,
                onSelected: _publishing
                    ? null
                    : (selected) {
                        setState(() {
                          if (selected) {
                            _additionalTargetFlavors.add(f.id);
                          } else {
                            _additionalTargetFlavors.remove(f.id);
                          }
                        });
                      },
              ),
          ],
        ),
        if (showButtons) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: (_queue.isEmpty || _converting || _publishing)
                    ? null
                    : _publishAll,
                icon: _publishing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_upload_rounded),
                label: Text(_publishing
                    ? 'Publishing…'
                    : _queue.length > 1
                        ? 'Publish ${_queue.length} to ${flavor.displayName}${_additionalTargetFlavors.isNotEmpty ? ' + ${_additionalTargetFlavors.length} apps' : ''}'
                        : 'Publish to ${flavor.displayName}${_additionalTargetFlavors.isNotEmpty ? ' + ${_additionalTargetFlavors.length} apps' : ''}'),
              ),
              OutlinedButton.icon(
                onPressed: _preview == null ? null : _exportJsonDialog,
                icon: const Icon(Icons.code_rounded),
                label: const Text('Export JSON'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _previewPlaceholder(BuildContext context, {required bool isMobile}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: isMobile ? 220 : 360,
      width: double.infinity,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: _convertError == null
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.image_outlined,
                    size: 44, color: scheme.outline),
                const SizedBox(height: 10),
                Text(
                  _queue.isEmpty
                      ? 'No images yet'
                      : 'Preview appears here',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
                if (_queue.isEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Pick one or more PNG/JPG files to see the live '
                    'pixel-art conversion',
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: _pickImages,
                    icon: const Icon(Icons.add_photo_alternate_rounded),
                    label: const Text('Choose images'),
                  ),
                ],
              ],
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.broken_image_rounded,
                    size: 40, color: scheme.error),
                const SizedBox(height: 8),
                Text(
                  'Conversion failed',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: scheme.error,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _convertError!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
    );
  }

  Widget _previewPanel(BuildContext context, {required bool isMobile}) {
    final flavor = context.watch<AdminState>().flavor;
    final preview = _preview;
    final scheme = Theme.of(context).colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.visibility_rounded,
                    size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Live preview',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (_converting)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            if (_current != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<int>(
                  style: const ButtonStyle(
                      visualDensity: VisualDensity.compact),
                  segments: isMobile
                      ? const [
                          ButtonSegment(
                            value: 0,
                            label: Text('Pixel'),
                            icon: Icon(Icons.grid_on_rounded, size: 14),
                          ),
                          ButtonSegment(
                            value: 1,
                            label: Text('Ref'),
                            icon: Icon(Icons.image_outlined, size: 14),
                          ),
                          ButtonSegment(
                            value: 3,
                            label: Text('Split'),
                            icon: Icon(Icons.splitscreen_rounded, size: 14),
                          ),
                        ]
                      : const [
                          ButtonSegment(
                            value: 0,
                            label: Text('Pixel Art'),
                            icon: Icon(Icons.grid_on_rounded, size: 14),
                          ),
                          ButtonSegment(
                            value: 1,
                            label: Text('Reference'),
                            icon: Icon(Icons.image_outlined, size: 14),
                          ),
                          ButtonSegment(
                            value: 2,
                            label: Text('Side by Side'),
                            icon: Icon(Icons.compare_arrows_rounded, size: 14),
                          ),
                          ButtonSegment(
                            value: 3,
                            label: Text('Curtain Split'),
                            icon: Icon(Icons.splitscreen_rounded, size: 14),
                          ),
                        ],
                  selected: {
                    isMobile && _previewTab == 2 ? 0 : _previewTab
                  },
                  onSelectionChanged: (s) =>
                      setState(() => _previewTab = s.first),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.layers_outlined,
                          size: 14, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Text(
                        'Overlay:',
                        style:
                            Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                      ),
                    ],
                  ),
                  FilterChip(
                    label: const Text('Grid'),
                    avatar: const Icon(Icons.grid_3x3_rounded, size: 14),
                    selected: _showGridLines,
                    visualDensity: VisualDensity.compact,
                    onSelected: (val) =>
                        setState(() => _showGridLines = val),
                    tooltip: 'Toggle cell grid lines',
                  ),
                  FilterChip(
                    label: const Text('Numbers'),
                    avatar: const Icon(Icons.pin_rounded, size: 14),
                    selected: _showNumbers,
                    visualDensity: VisualDensity.compact,
                    onSelected: (val) => setState(() => _showNumbers = val),
                    tooltip: 'Overlay color numbers on cells',
                  ),
                  FilterChip(
                    label: const Text('Player View'),
                    avatar:
                        const Icon(Icons.sports_esports_rounded, size: 14),
                    selected: _uncoloredPlayerView,
                    visualDensity: VisualDensity.compact,
                    onSelected: (val) =>
                        setState(() => _uncoloredPlayerView = val),
                    tooltip:
                        'Simulate uncolored player canvas with numbers',
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            if (preview == null)
              _previewPlaceholder(context, isMobile: isMobile)
            else if (_previewTab == 1 && _current != null) ...[
              Center(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = math.min(
                      constraints.maxWidth,
                      isMobile ? 280.0 : 380.0,
                    );
                    final (w, h) = _targetDims;
                    return Container(
                      width: size,
                      height: size,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F0F0),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: w / h,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.memory(
                              _current!.bytes,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: _statChip(
                  context,
                  Icons.image_outlined,
                  'Reference: ${_current!.fileName}',
                ),
              ),
            ] else if (_previewTab == 2 && _current != null && !isMobile) ...[
              LayoutBuilder(
                builder: (context, constraints) {
                  final halfSize = math.min(
                    (constraints.maxWidth - 20) / 2,
                    280.0,
                  );
                  final (w, h) = _targetDims;
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Column(
                        children: [
                          Text('Original Reference',
                              style: Theme.of(context).textTheme.labelSmall),
                          const SizedBox(height: 6),
                          Container(
                            width: halfSize,
                            height: halfSize,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0F0F0),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Center(
                              child: AspectRatio(
                                aspectRatio: w / h,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: Image.memory(
                                    _current!.bytes,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 16),
                      Column(
                        children: [
                          Text('Pixel Art Preview',
                              style: Theme.of(context).textTheme.labelSmall),
                          const SizedBox(height: 6),
                          ArtPreview(
                            art: preview,
                            gemStyle: flavor.gemStyle,
                            size: halfSize,
                            highlightedColor: _selectedColor,
                            overlay: _buildGridNumbersOverlay(preview),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  _statChip(context, Icons.grid_on_rounded,
                      '${preview.gridWidth}×${preview.gridHeight}'),
                  _statChip(context, Icons.palette_rounded,
                      '${preview.colorCount} colors'),
                  _statChip(context, Icons.apps_rounded,
                      '${preview.fillableCells} cells'),
                  if (preview.isSplit)
                    _statChip(context, Icons.grid_view_rounded,
                        '${preview.partsX}×${preview.partsY} split'),
                ],
              ),
              _buildPlayabilityAuditCard(context, preview),
              _buildPaletteStudioSection(context, preview),
            ] else if (_previewTab == 3 && _current != null) ...[
              Center(
                child: CurtainCompareSlider(
                  art: preview,
                  referenceBytes: _current!.bytes,
                  gemStyle: flavor.gemStyle,
                  size: isMobile ? 280.0 : 380.0,
                  highlightedColor: _selectedColor,
                  overlay: _buildGridNumbersOverlay(preview),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  _statChip(context, Icons.grid_on_rounded,
                      '${preview.gridWidth}×${preview.gridHeight}'),
                  _statChip(context, Icons.palette_rounded,
                      '${preview.colorCount} colors'),
                  _statChip(context, Icons.apps_rounded,
                      '${preview.fillableCells} cells'),
                  if (preview.isSplit)
                    _statChip(context, Icons.grid_view_rounded,
                        '${preview.partsX}×${preview.partsY} split'),
                ],
              ),
              _buildPlayabilityAuditCard(context, preview),
              _buildPaletteStudioSection(context, preview),
            ] else ...[
              Center(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = math.min(
                      constraints.maxWidth,
                      isMobile ? 280.0 : 380.0,
                    );
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.outlineVariant.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Stack(
                          children: [
                            InteractiveViewer(
                              minScale: 1.0,
                              maxScale: 4.0,
                              clipBehavior: Clip.hardEdge,
                              child: AnimatedOpacity(
                                opacity: _converting ? 0.55 : 1,
                                duration: const Duration(milliseconds: 150),
                                child: ArtPreview(
                                  art: preview,
                                  gemStyle: flavor.gemStyle,
                                  size: size,
                                  highlightedColor: _selectedColor,
                                  overlay: _buildGridNumbersOverlay(preview),
                                ),
                              ),
                            ),
                            Positioned(
                              right: 8,
                              bottom: 8,
                              child: Tooltip(
                                message: 'Enlarge in full dialog',
                                child: InkWell(
                                  onTap: () => ArtworkPreviewDialog.show(
                                    context,
                                    art: preview,
                                    gemStyle: flavor.gemStyle,
                                    subtitle: 'Live Conversion Preview',
                                    referenceBytes: _current?.bytes,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: const BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.fullscreen_rounded,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  _statChip(context, Icons.grid_on_rounded,
                      '${preview.gridWidth}×${preview.gridHeight}'),
                  _statChip(context, Icons.palette_rounded,
                      '${preview.colorCount} colors'),
                  _statChip(context, Icons.apps_rounded,
                      '${preview.fillableCells} cells'),
                  if (preview.isSplit)
                    _statChip(context, Icons.grid_view_rounded,
                        '${preview.partsX}×${preview.partsY} split'),
                ],
              ),
              if (ConverterService.countOrphanPixels(preview) > 0) ...[
                const SizedBox(height: 8),
                Center(
                  child: ActionChip(
                    avatar: const Icon(Icons.auto_fix_high_rounded,
                        size: 15, color: Colors.deepOrange),
                    backgroundColor: Colors.amber.shade50,
                    side: BorderSide(
                        color: Colors.amber.shade700.withValues(alpha: 0.6)),
                    label: Text(
                      'Auto-Clean ${ConverterService.countOrphanPixels(preview)} Orphan(s)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.brown.shade900,
                      ),
                    ),
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      final count =
                          ConverterService.countOrphanPixels(preview);
                      _cleanOrphanPixels();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              'Auto-cleaned $count orphan pixel(s) into neighboring colors'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                ),
              ],
              _buildPlayabilityAuditCard(context, preview),
              _buildPaletteStudioSection(context, preview),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPaletteStudioSection(BuildContext context, PixelArt preview) {
    final scheme = Theme.of(context).colorScheme;
    final counts = ConverterService.usageCounts(preview);
    final numbers = preview.colorMap.keys.toList()..sort();
    final selectedNum = _selectedColor;
    final selectedColor =
        selectedNum != null ? preview.colorMap[selectedNum] : null;
    final selectedCount = selectedNum != null ? (counts[selectedNum] ?? 0) : 0;
    final selectedPercent = preview.fillableCells > 0
        ? (selectedCount / preview.fillableCells * 100).toStringAsFixed(1)
        : '0.0';
    final isMobile = MediaQuery.of(context).size.width < 768;

    final lowThreshold = math.max(2, (preview.fillableCells * 0.01).round());
    final lowCountNumbers =
        numbers.where((n) => (counts[n] ?? 0) <= lowThreshold).toList();
    final displayedNumbers = _filterLowUsageColors
        ? (lowCountNumbers.isNotEmpty ? lowCountNumbers : numbers)
        : numbers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        // Palette Header & Actions Toolbar
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.palette_rounded, size: 16, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Palette (${numbers.length} colors)',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 2,
              runSpacing: 4,
              children: [
                Tooltip(
                  message: 'Undo palette edit',
                  child: IconButton(
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: _undo.isEmpty ? null : _undoPaletteEdit,
                  ),
                ),
                Tooltip(
                  message: 'Redo palette edit',
                  child: IconButton(
                    icon: const Icon(Icons.redo_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: _redo.isEmpty ? null : _redoPaletteEdit,
                  ),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                  ),
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
                  label: const Text('Auto-merge'),
                  onPressed: _autoMergeDialog,
                ),
                Tooltip(
                  message: 'Renumber palette densely 1–N',
                  child: IconButton(
                    icon: const Icon(Icons.low_priority_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: _compactPalette,
                  ),
                ),
                Tooltip(
                  message: _compactSwatches ? 'Standard swatches' : 'Compact swatches',
                  child: IconButton(
                    icon: Icon(
                        _compactSwatches
                            ? Icons.grid_view_rounded
                            : Icons.view_comfy_alt_rounded,
                        size: 18),
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        setState(() => _compactSwatches = !_compactSwatches),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Context / Active Color Inspector Bar
        if (_mergeMode && selectedNum != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: scheme.primary.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                Icon(Icons.merge_rounded,
                    size: 18, color: scheme.onPrimaryContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Merging color $selectedNum — tap the target color swatch to absorb it into',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: scheme.onPrimaryContainer,
                  ),
                  onPressed: () => setState(() => _mergeMode = false),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          )
        else if (selectedNum != null && selectedColor != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: selectedColor,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.black26),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '$selectedNum',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: selectedColor.computeLuminance() > 0.5
                              ? Colors.black
                              : Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '#${_hexOf(selectedColor)} • $selectedCount cells ($selectedPercent%)',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.colorize_rounded, size: 14),
                      label: const Text('Replace'),
                      onPressed: _replaceSelectedColor,
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.merge_rounded, size: 14),
                      label: const Text('Merge'),
                      onPressed: () => setState(() => _mergeMode = true),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: scheme.error,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 14),
                      label: const Text('Erase'),
                      onPressed: _removeSelectedColor,
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 16),
                      tooltip: 'Clear selection',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        _selectedColor = null;
                        _mergeMode = false;
                      }),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(Icons.touch_app_rounded,
                    size: 16, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tap a swatch to highlight its cells, replace its color, or merge it.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),

        // Quick Filter Chips (All vs Low Usage)
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text('All (${numbers.length})'),
              selected: !_filterLowUsageColors,
              onSelected: (_) => setState(() => _filterLowUsageColors = false),
            ),
            FilterChip(
              visualDensity: VisualDensity.compact,
              avatar: const Icon(Icons.filter_alt_outlined, size: 14),
              label: Text(
                  'Low usage (<1%) ${lowCountNumbers.isNotEmpty ? "(${lowCountNumbers.length})" : ""}'),
              selected: _filterLowUsageColors,
              onSelected: (selected) =>
                  setState(() => _filterLowUsageColors = selected),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Swatches grid (scroll-bounded on mobile to eliminate page bloat)
        numbers.length > 20
            ? ConstrainedBox(
                constraints: BoxConstraints(maxHeight: isMobile ? 260 : 360),
                child: Scrollbar(
                  thumbVisibility: numbers.length > 24,
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: _compactSwatches ? 4 : 6,
                      runSpacing: _compactSwatches ? 4 : 6,
                      children: [
                        for (final number in displayedNumbers)
                          _buildPaletteSwatch(
                            context,
                            preview: preview,
                            number: number,
                            count: counts[number] ?? 0,
                            color: preview.colorMap[number]!,
                            compact: _compactSwatches,
                          ),
                      ],
                    ),
                  ),
                ),
              )
            : Wrap(
                spacing: _compactSwatches ? 4 : 6,
                runSpacing: _compactSwatches ? 4 : 6,
                children: [
                  for (final number in displayedNumbers)
                    _buildPaletteSwatch(
                      context,
                      preview: preview,
                      number: number,
                      count: counts[number] ?? 0,
                      color: preview.colorMap[number]!,
                      compact: _compactSwatches,
                    ),
                ],
              ),
      ],
    );
  }

  Widget _buildPaletteSwatch(
    BuildContext context, {
    required PixelArt preview,
    required int number,
    required int count,
    required Color color,
    bool compact = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final isSelected = _selectedColor == number;
    final isMergeTarget = _mergeMode && _selectedColor != number;
    final percent = preview.fillableCells > 0
        ? (count / preview.fillableCells * 100).toStringAsFixed(1)
        : '0.0';
    final swatchSize = compact ? 34.0 : 42.0;

    return Tooltip(
      message:
          'Color $number • $count cells ($percent%) • #${_hexOf(color)}\nTap to select / highlight',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _onSwatchTap(number),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: swatchSize,
          height: swatchSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              width: isSelected ? 3 : (isMergeTarget ? 2 : 1),
              color: isSelected
                  ? scheme.primary
                  : (isMergeTarget
                      ? Colors.amber
                      : scheme.outline.withValues(alpha: 0.4)),
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.4),
                      blurRadius: 6,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Text(
            '$number',
            style: TextStyle(
              fontSize: compact ? 10 : 12,
              fontWeight: FontWeight.w800,
              color: color.computeLuminance() > 0.5
                  ? Colors.black
                  : Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileEmptyState(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.4),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.add_photo_alternate_rounded,
                size: 36,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'No images yet',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              'Pick one or more PNG/JPG files to see the live pixel-art conversion and adjust styling.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
              onPressed: _pickImages,
              icon: const Icon(Icons.file_upload_rounded),
              label: const Text('Choose images (PNG/JPG)'),
            ),
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded,
                    size: 16, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Creator Studio Features',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _featureBullet(context, Icons.auto_fix_high_rounded,
                'Auto background removal & flood fill'),
            _featureBullet(context, Icons.palette_outlined,
                'Palette studio with color merge & renumbering'),
            _featureBullet(context, Icons.health_and_safety_outlined,
                'Playability audit & orphan pixel despeckling'),
            _featureBullet(context, Icons.splitscreen_rounded,
                'Multi-part split canvas for large artwork'),
          ],
        ),
      ),
    );
  }

  Widget _featureBullet(BuildContext context, IconData icon, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileTuningMiniPreview(BuildContext context) {
    final preview = _preview;
    final flavor = context.watch<AdminState>().flavor;
    final scheme = Theme.of(context).colorScheme;
    if (preview == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              color: const Color(0xFFF0F0F0),
              child: ArtPreview(
                art: preview,
                gemStyle: flavor.gemStyle,
                size: 76,
                highlightedColor: _selectedColor,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Live Result',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const Spacer(),
                    if (_converting)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${preview.gridWidth}×${preview.gridHeight} • ${preview.colorCount} colors • ${preview.fillableCells} cells',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                  ),
                  icon: const Icon(Icons.palette_outlined, size: 14),
                  label: const Text('View Art & Palette'),
                  onPressed: () => setState(() => _mobileTabIndex = 0),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobilePublishSummary(BuildContext context) {
    final preview = _preview;
    final flavor = context.watch<AdminState>().flavor;
    final scheme = Theme.of(context).colorScheme;
    if (preview == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              color: const Color(0xFFF0F0F0),
              child: ArtPreview(
                art: preview,
                gemStyle: flavor.gemStyle,
                size: 64,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  preview.name.isEmpty ? 'Untitled' : preview.name,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${preview.gridWidth}×${preview.gridHeight} • ${preview.colorCount} colors',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                if (_queue.length > 1) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Queue item ${_selected + 1} of ${_queue.length}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Sticky bottom action bar on mobile so publish is always reachable
  /// without scrolling back through the settings.
  Widget _mobilePublishBar(BuildContext context) {
    final flavor = context.watch<AdminState>().flavor;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 8,
      color: scheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_preview != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                              color: scheme.outlineVariant.withValues(alpha: 0.5)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.grid_on_rounded,
                                size: 12, color: scheme.primary),
                            const SizedBox(width: 4),
                            Text(
                              '${_preview!.gridWidth}×${_preview!.gridHeight}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                              color: scheme.outlineVariant.withValues(alpha: 0.5)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.palette_outlined,
                                size: 12, color: scheme.primary),
                            const SizedBox(width: 4),
                            Text(
                              '${_preview!.colorMap.length} colors',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      if (_queue.length > 1)
                        Text(
                          '${_queue.length} in queue',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: scheme.outline,
                          ),
                        ),
                    ],
                  ),
                ),
              if (_mobileTabIndex == 0) ...[
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: FilledButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(() => _mobileTabIndex = 1);
                        },
                        icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                        label: const Text(
                          'Next: Settings ➔',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: (_queue.isEmpty || _converting || _publishing)
                            ? null
                            : () {
                                HapticFeedback.mediumImpact();
                                _publishAll();
                              },
                        child: Text(
                          'Publish to ${flavor.displayName}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                    ),
                  ],
                ),
              ] else if (_mobileTabIndex == 1) ...[
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _mobileTabIndex = 0);
                      },
                      icon: const Icon(Icons.arrow_back_rounded, size: 16),
                      label: const Text('Back'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(() => _mobileTabIndex = 2);
                        },
                        icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                        label: const Text(
                          'Next: Publish ➔',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _mobileTabIndex = 1);
                      },
                      icon: const Icon(Icons.arrow_back_rounded, size: 16),
                      label: const Text('Back'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: (_queue.isEmpty || _converting || _publishing)
                            ? null
                            : _publishAll,
                        icon: _publishing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.cloud_upload_rounded),
                        label: Text(
                          _publishing
                              ? 'Publishing…'
                              : _queue.length > 1
                                  ? 'Publish ${_queue.length} to '
                                      '${flavor.displayName}${_additionalTargetFlavors.isNotEmpty ? ' + ${_additionalTargetFlavors.length} apps' : ''}'
                                  : 'Publish to ${flavor.displayName}${_additionalTargetFlavors.isNotEmpty ? ' + ${_additionalTargetFlavors.length} apps' : ''}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      onPressed: _preview == null ? null : _exportJsonDialog,
                      icon: const Icon(Icons.code_rounded),
                      tooltip: 'Export JSON',
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final flavor = context.watch<AdminState>().flavor;
    final isMobile = MediaQuery.of(context).size.width < 768;

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Artwork creator',
          style: isMobile
              ? Theme.of(context).textTheme.titleLarge
              : Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 2),
        Text(
          'Convert images to pixel art and publish to '
          '${flavor.displayName}',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );

    if (isMobile) {
      if (_queue.isEmpty) {
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            header,
            const SizedBox(height: 16),
            _buildMobileEmptyState(context),
          ],
        );
      }

      return Column(
        children: [
          Material(
            elevation: 2,
            color: Theme.of(context).colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  header,
                  const SizedBox(height: 8),
                  _buildMobileStepHeader(context),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<int>(
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        padding: WidgetStateProperty.all(
                          const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 0),
                        ),
                      ),
                      segments: const [
                        ButtonSegment(
                          value: 0,
                          icon: Icon(Icons.palette_outlined, size: 16),
                          label: Text('Art'),
                        ),
                        ButtonSegment(
                          value: 1,
                          icon: Icon(Icons.tune_rounded, size: 16),
                          label: Text('Settings'),
                        ),
                        ButtonSegment(
                          value: 2,
                          icon: Icon(Icons.cloud_upload_outlined, size: 16),
                          label: Text('Publish'),
                        ),
                      ],
                      selected: {_mobileTabIndex},
                      onSelectionChanged: (s) {
                        HapticFeedback.selectionClick();
                        setState(() => _mobileTabIndex = s.first);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity < -250 && _mobileTabIndex < 2) {
                  HapticFeedback.selectionClick();
                  setState(() => _mobileTabIndex++);
                } else if (velocity > 250 && _mobileTabIndex > 0) {
                  HapticFeedback.selectionClick();
                  setState(() => _mobileTabIndex--);
                }
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  if (_mobileTabIndex == 0) ...[
                    _imagesSection(context),
                    const SizedBox(height: 12),
                    _previewPanel(context, isMobile: true),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _mobileTabIndex = 1);
                      },
                      icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: const Text('Next: Tune Settings ➔'),
                    ),
                  ] else if (_mobileTabIndex == 1) ...[
                    _buildMobileTuningMiniPreview(context),
                    _conversionSection(context),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              setState(() => _mobileTabIndex = 0);
                            },
                            icon: const Icon(Icons.arrow_back_rounded, size: 16),
                            label: const Text('⬅ Back to Art'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              setState(() => _mobileTabIndex = 2);
                            },
                            icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                            label: const Text('Next: Catalog & Publish ➔'),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    _buildMobilePublishSummary(context),
                    _publishSection(context, showButtons: false),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _mobileTabIndex = 1);
                      },
                      icon: const Icon(Icons.arrow_back_rounded, size: 16),
                      label: const Text('⬅ Back to Settings'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_queue.isNotEmpty) _mobilePublishBar(context),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        header,
        const SizedBox(height: 16),
        _buildDesktopStepper(context),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                children: [
                  if (_desktopStepIndex == 0) ...[
                    _imagesSection(context),
                    _buildStep1Footer(context),
                  ] else if (_desktopStepIndex == 1) ...[
                    _conversionSection(context),
                    _buildStep2Footer(context),
                  ] else if (_desktopStepIndex == 2) ...[
                    _publishSection(context, showButtons: true),
                    _buildStep3Footer(context),
                  ] else ...[
                    _imagesSection(context),
                    const SizedBox(height: 16),
                    _conversionSection(context),
                    const SizedBox(height: 16),
                    _publishSection(context, showButtons: true),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 24),
            Expanded(child: _previewPanel(context, isMobile: false)),
          ],
        ),
      ],
    );
  }

  Widget _buildMobileStepHeader(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stepSubtitle = switch (_mobileTabIndex) {
      0 => _queue.isEmpty
          ? 'Select image and crop'
          : '${_queue.length} in batch • ${_preview?.colorCount ?? 0} colors',
      1 =>
          '${_targetDims.$1}×${_targetDims.$2} grid • ${_splitLarge ? 'Split mode' : 'Single'}',
      _ =>
          _nameEditor.text.isEmpty ? 'Set details & pricing' : _nameEditor.text,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'Step ${_mobileTabIndex + 1} of 3',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: scheme.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              stepSubtitle,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopStepper(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Step 1: Source & Crop
            _buildStepItem(
              context,
              index: 0,
              stepNumber: '1',
              label: 'Source',
              title: 'Source & Crop',
              subtitle: _queue.isEmpty
                  ? 'No images'
                  : '${_queue.length} in batch',
              icon: Icons.photo_library_outlined,
              isActive: _desktopStepIndex == 0,
              isCompleted: _queue.isNotEmpty,
            ),
            _buildStepArrow(context, isCompleted: _queue.isNotEmpty),
            // Step 2: Conversion Tuning
            _buildStepItem(
              context,
              index: 1,
              stepNumber: '2',
              label: 'Settings',
              title: 'Tune & Pixelate',
              subtitle: _preview == null
                  ? 'Pending'
                  : '${_preview!.gridWidth}×${_preview!.gridHeight} • ${_preview!.colorMap.length} colors',
              icon: Icons.tune_rounded,
              isActive: _desktopStepIndex == 1,
              isCompleted: _preview != null,
            ),
            _buildStepArrow(context, isCompleted: _preview != null),
            // Step 3: Catalog & Publish
            _buildStepItem(
              context,
              index: 2,
              stepNumber: '3',
              label: 'Publish',
              title: 'Catalog & Publish',
              subtitle: _nameEditor.text.isEmpty
                  ? 'Details'
                  : _nameEditor.text,
              icon: Icons.cloud_upload_outlined,
              isActive: _desktopStepIndex == 2,
              isCompleted: false,
            ),
            const SizedBox(width: 16),
            // Mode switch button: Guided vs View All
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor:
                    _desktopStepIndex == 3 ? scheme.primary : scheme.outline,
                side: BorderSide(
                  color: _desktopStepIndex == 3
                      ? scheme.primary
                      : scheme.outlineVariant.withValues(alpha: 0.6),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
              icon: Icon(
                _desktopStepIndex == 3
                    ? Icons.view_carousel_rounded
                    : Icons.view_agenda_outlined,
                size: 16,
              ),
              label: Text(_desktopStepIndex == 3 ? 'Guided Mode' : 'View All'),
              onPressed: () {
                setState(() {
                  _desktopStepIndex = (_desktopStepIndex == 3) ? 0 : 3;
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepItem(
    BuildContext context, {
    required int index,
    required String stepNumber,
    required String label,
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isActive,
    required bool isCompleted,
  }) {
    final scheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: () => setState(() => _desktopStepIndex = index),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isActive
              ? scheme.primaryContainer.withValues(alpha: 0.6)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isActive
                ? scheme.primary.withValues(alpha: 0.6)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isActive
                    ? scheme.primary
                    : isCompleted
                        ? scheme.secondaryContainer
                        : scheme.surfaceContainerHighest,
              ),
              child: Center(
                child: isCompleted && !isActive
                    ? Icon(Icons.check_rounded,
                        size: 16, color: scheme.onSecondaryContainer)
                    : Text(
                        stepNumber,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isActive
                              ? scheme.onPrimary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
                    color: isActive ? scheme.primary : scheme.onSurface,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 10,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepArrow(BuildContext context, {required bool isCompleted}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Icon(
        Icons.chevron_right_rounded,
        size: 18,
        color: isCompleted
            ? scheme.primary.withValues(alpha: 0.7)
            : scheme.outlineVariant,
      ),
    );
  }

  Widget _buildStep1Footer(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _queue.isEmpty
                  ? 'Step 1: Choose image(s) to convert to pixel art'
                  : 'Image loaded • Ready to configure grid & tuning',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
          FilledButton.icon(
            onPressed: _queue.isEmpty
                ? null
                : () => setState(() => _desktopStepIndex = 1),
            icon: const Icon(Icons.arrow_forward_rounded, size: 16),
            label: const Text('Next: Tune Settings ➔'),
          ),
        ],
      ),
    );
  }

  Widget _buildStep2Footer(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          OutlinedButton.icon(
            onPressed: () => setState(() => _desktopStepIndex = 0),
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: const Text('⬅ Back to Source'),
          ),
          const Spacer(),
          FilledButton.icon(
            onPressed: () => setState(() => _desktopStepIndex = 2),
            icon: const Icon(Icons.arrow_forward_rounded, size: 16),
            label: const Text('Next: Catalog & Publish ➔'),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3Footer(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          OutlinedButton.icon(
            onPressed: () => setState(() => _desktopStepIndex = 1),
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: const Text('⬅ Back to Settings'),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              'Final Step: Verify playability and publish',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: scheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dashed-free simple tile boundary lines drawn over the split-artwork
/// preview so the admin sees how the app will cut it into parts.
/// Aspect presets for converted artwork. The short edge is 3/4 of the long
/// edge, which stays a whole number for every offered grid size.
enum _ArtAspect {
  square('Square'),
  portrait('Portrait'),
  landscape('Landscape');

  const _ArtAspect(this.label);
  final String label;
}

/// Color grading presets that simultaneously adjust brightness, contrast,
/// and saturation for specific flavor aesthetics (e.g. Vibrant for anime, Pastel
/// for relaxing zen art, Retro for 8-bit arcade).
enum ColorPreset {
  original('Original', 0.0, 0.0, 0.0),
  vibrant('Vibrant', 0.05, 0.15, 0.35),
  pastel('Pastel', 0.10, -0.10, -0.25),
  retro('Retro 8-Bit', -0.05, 0.30, 0.20),
  warm('Warm Glow', 0.05, 0.10, 0.20);

  final String label;
  final double brightness;
  final double contrast;
  final double saturation;

  const ColorPreset(this.label, this.brightness, this.contrast, this.saturation);
}

class _TileBoundaryPainter extends CustomPainter {
  final int partsX;
  final int partsY;

  _TileBoundaryPainter({required this.partsX, required this.partsY});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = 1.5;
    for (var i = 1; i < partsX; i++) {
      final x = size.width * i / partsX;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var i = 1; i < partsY; i++) {
      final y = size.height * i / partsY;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _TileBoundaryPainter oldDelegate) =>
      oldDelegate.partsX != partsX || oldDelegate.partsY != partsY;
}
