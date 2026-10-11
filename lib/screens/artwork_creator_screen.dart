import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/models/pixel_art.dart';
import '../core/rendering/art_preview_painter.dart';
import '../core/schema/firestore_paths.dart';
import '../core/schema/remote_artwork.dart';
import '../services/catalog_service.dart';
import '../services/converter_service.dart';
import '../state/admin_state.dart';
import '../widgets/art_preview.dart';
import '../widgets/artwork_preview_dialog.dart';
import '../widgets/image_crop_dialog.dart';

/// Upload one or many PNGs/JPGs, tune grid size and color count with a live
/// preview (same quantization as the app's photo importer), optionally merge
/// similar palette colors, and publish — live or as a draft — to the
/// selected flavor's remote catalog. Settings apply to the whole batch.
class ArtworkCreatorScreen extends StatefulWidget {
  const ArtworkCreatorScreen({super.key});

  @override
  State<ArtworkCreatorScreen> createState() => _ArtworkCreatorScreenState();
}

class _QueuedImage {
  final String fileName;
  final Uint8List bytes;
  String name;
  Rect? cropRect;

  _QueuedImage({required this.fileName, required this.bytes, this.cropRect})
      : name = fileName
            .replaceAll(RegExp(r'\.[^.]+$'), '')
            .replaceAll(RegExp(r'[_-]+'), ' ');
}

class _ArtworkCreatorScreenState extends State<ArtworkCreatorScreen> {
  final _converter = ConverterService();
  final _category = TextEditingController(text: 'General');
  final _nameEditor = TextEditingController();

  final List<_QueuedImage> _queue = [];
  int _selected = 0;
  PixelArt? _preview;
  String? _convertError;
  bool _converting = false;
  bool _publishing = false;
  Timer? _debounce;

  /// Palette number picked as the merge source (tap another color to merge).
  int? _mergeFrom;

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

  /// First app release that understands `partsX`/`partsY`; older builds skip
  /// the doc entirely (mergeCatalog checks `minAppVersion`). Keep in sync
  /// with the release that ships split support.
  static const _splitMinAppVersion = RemoteArtwork.splitMinAppVersion;
  bool _splitLarge = false;
  double _maxColors = 16;
  double _brightness = 0.0;
  double _contrast = 0.0;
  int _difficulty = 1;
  bool _isPremium = false;
  bool _publishAsDraft = false;
  bool _removeWhiteBg = false;

  final _diamondCost = TextEditingController(text: '100');
  int _previewTab = 0; // 0 = Pixel Art, 1 = Reference, 2 = Side-by-Side

  void _startNewArtwork() {
    setState(() {
      _queue.clear();
      _preview = null;
      _selected = 0;
      _nameEditor.clear();
      _mergeFrom = null;
      _convertError = null;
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

  void _select(int index) {
    _selected = index;
    _nameEditor.text = _queue[index].name;
    _mergeFrom = null;
  }

  /// Debounced so slider drags don't re-run main-thread quantization per tick.
  void _scheduleConvert({bool immediate = false}) {
    _debounce?.cancel();
    if (_current == null) return;
    setState(() {
      _converting = true;
      _mergeFrom = null;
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
    return _converter.convert(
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
      category: _category.text.trim().isEmpty ? 'General' : _category.text.trim(),
      difficulty: _difficulty,
      isPremium: _isPremium,
      diamondCost: _isPremium ? (int.tryParse(_diamondCost.text) ?? 100) : null,
      removeWhiteBackground: _removeWhiteBg,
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

  void _mergeColor(int number) {
    final preview = _preview;
    if (preview == null) return;
    if (_mergeFrom == null) {
      setState(() => _mergeFrom = number);
      return;
    }
    if (_mergeFrom == number) {
      setState(() => _mergeFrom = null);
      return;
    }
    setState(() {
      _preview = ConverterService.mergeColors(preview, _mergeFrom!, number);
      _mergeFrom = null;
    });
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_publishAsDraft
                ? 'Saved ${toPublish.length} draft(s) — publish from the '
                    'Artworks tab'
                : 'Published ${toPublish.length} artwork(s)'),
          ),
        );
        setState(() {
          _queue.clear();
          _preview = null;
          _selected = 0;
          _nameEditor.clear();
          _mergeFrom = null;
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
            onChanged: (v) => _current?.name = v,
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
          title: Text('Large artwork — split into '
              '$_splitPartsX×$_splitPartsY '
              '(${_splitDims.$1}×${_splitDims.$2})'),
          subtitle: Text('The app colors it one '
              '${_splitDims.$1 ~/ _splitPartsX}×${_splitDims.$2 ~/ _splitPartsY} '
              'part at a time; requires app $_splitMinAppVersion+'),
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
          label: _splitLarge
              ? 'Grid size ($_splitPartsX×$_splitPartsY split)'
              : 'Grid size (long edge)',
          value: '${_targetDims.$1}×${_targetDims.$2}',
          slider: Slider(
            value: _gridSizes.indexOf(_gridSize).toDouble(),
            min: 0,
            max: (_gridSizes.length - 1).toDouble(),
            divisions: _gridSizes.length - 1,
            label: '$_gridSize',
            onChanged: _splitLarge
                ? null
                : (v) {
                    setState(() => _gridSize = _gridSizes[v.round()]);
                    _scheduleConvert();
                  },
          ),
        ),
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
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Remove white background'),
          subtitle:
              const Text('Near-white pixels become empty cells (for JPGs)'),
          value: _removeWhiteBg,
          onChanged: (v) {
            setState(() => _removeWhiteBg = v);
            _scheduleConvert();
          },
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
        TextField(
          controller: _category,
          decoration: const InputDecoration(
            labelText: 'Category (whole batch)',
            prefixIcon: Icon(Icons.folder_rounded),
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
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
              onSelectionChanged: (s) =>
                  setState(() => _difficulty = s.first),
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
                  onSelectionChanged: (s) =>
                      setState(() => _difficulty = s.first),
                ),
              ),
            ],
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Premium artwork'),
          value: _isPremium,
          onChanged: (v) => setState(() => _isPremium = v),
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
              onChanged: (_) => _scheduleConvert(),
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
                        ? 'Publish ${_queue.length} to ${flavor.displayName}'
                        : 'Publish to ${flavor.displayName}'),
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
            if (isMobile) ...[
              Row(
                children: [
                  Icon(Icons.visibility_rounded,
                      size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Live preview',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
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
                    segments: const [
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
                    ],
                    selected: {_previewTab == 2 ? 0 : _previewTab},
                    onSelectionChanged: (s) =>
                        setState(() => _previewTab = s.first),
                  ),
                ),
              ],
            ] else ...[
              Row(
                children: [
                  Icon(Icons.visibility_rounded,
                      size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Live preview',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (_current != null) ...[
                    SegmentedButton<int>(
                      style: const ButtonStyle(
                          visualDensity: VisualDensity.compact),
                      segments: const [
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
                      ],
                      selected: {_previewTab},
                      onSelectionChanged: (s) =>
                          setState(() => _previewTab = s.first),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (_converting)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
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
            ] else ...[
              Center(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = math.min(
                      constraints.maxWidth,
                      isMobile ? 280.0 : 380.0,
                    );
                    return Tooltip(
                      message: 'Tap to view enlarged preview',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => ArtworkPreviewDialog.show(
                          context,
                          art: preview,
                          gemStyle: flavor.gemStyle,
                          subtitle: 'Live Conversion Preview',
                          referenceBytes: _current?.bytes,
                        ),
                        child: Stack(
                          children: [
                            AnimatedOpacity(
                              opacity: _converting ? 0.55 : 1,
                              duration: const Duration(milliseconds: 150),
                              child: ArtPreview(
                                art: preview,
                                gemStyle: flavor.gemStyle,
                                size: size,
                                overlay: preview.isSplit
                                    ? IgnorePointer(
                                        child: CustomPaint(
                                          painter: _TileBoundaryPainter(
                                            partsX: preview.partsX,
                                            partsY: preview.partsY,
                                          ),
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                            Positioned(
                              right: 8,
                              bottom: 8,
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: const BoxDecoration(
                                  color: Colors.black54,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.zoom_in_rounded,
                                    color: Colors.white, size: 20),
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
              const SizedBox(height: 16),
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _mergeFrom == null
                      ? scheme.surfaceContainerHighest.withValues(alpha: 0.5)
                      : scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      _mergeFrom == null
                          ? Icons.touch_app_rounded
                          : Icons.merge_rounded,
                      size: 16,
                      color: _mergeFrom == null
                          ? scheme.onSurfaceVariant
                          : scheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _mergeFrom == null
                            ? 'Palette — tap a color, then another, to '
                                'merge them'
                            : 'Merging color $_mergeFrom — tap the target '
                                'color (or tap it again to cancel)',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(
                              color: _mergeFrom == null
                                  ? scheme.onSurfaceVariant
                                  : scheme.onPrimaryContainer,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final number in preview.colorMap.keys.toList()..sort())
                    GestureDetector(
                      onTap: () => _mergeColor(number),
                      child: Container(
                        // 40px keeps swatches comfortably tappable on touch
                        // screens (Material minimum is 48 with the 6px gaps).
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: preview.colorMap[number],
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            width: _mergeFrom == number ? 3 : 1,
                            color: _mergeFrom == number
                                ? scheme.primary
                                : scheme.outline.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          '$number',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: (preview.colorMap[number]!
                                        .computeLuminance() >
                                    0.5)
                                ? Colors.black
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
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
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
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
                                '${flavor.displayName}'
                            : 'Publish to ${flavor.displayName}',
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
      return Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                header,
                const SizedBox(height: 16),
                _imagesSection(context),
                const SizedBox(height: 12),
                _previewPanel(context, isMobile: true),
                const SizedBox(height: 12),
                _conversionSection(context),
                const SizedBox(height: 12),
                _publishSection(context, showButtons: false),
              ],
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                children: [
                  _imagesSection(context),
                  const SizedBox(height: 16),
                  _conversionSection(context),
                  const SizedBox(height: 16),
                  _publishSection(context, showButtons: true),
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
