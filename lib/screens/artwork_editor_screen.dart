import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/models/pixel_art.dart';
import '../core/rendering/art_preview_painter.dart';
import '../core/rendering/highlighted_art_preview_painter.dart';
import '../core/schema/artwork_override.dart';
import '../core/schema/firestore_paths.dart';
import '../core/schema/remote_artwork.dart';
import '../services/catalog_service.dart';
import '../services/converter_service.dart';
import '../core/flavors.dart';
import '../widgets/color_picker_dialog.dart';
import '../widgets/copy_artwork_dialog.dart';

/// Full-screen palette editor for an existing catalog artwork: replace a
/// color (color picker), merge two colors, remove a color (cells become
/// empty), auto-merge similar colors, compact the numbering, and edit
/// name/difficulty — with undo/redo and live cell highlighting.
///
/// Remote artworks are updated in place. Bundled artworks can never have
/// their grid edited (overrides are metadata-only), so saving one publishes
/// an edited remote copy and hides the bundled original.
///
/// Pops with `true` when a save happened so the list screen can reload.
class ArtworkEditorScreen extends StatefulWidget {
  final CatalogEntry entry;
  final String flavorId;
  final bool gemStyle;

  const ArtworkEditorScreen({
    super.key,
    required this.entry,
    required this.flavorId,
    required this.gemStyle,
  });

  @override
  State<ArtworkEditorScreen> createState() => _ArtworkEditorScreenState();
}

class _ArtworkEditorScreenState extends State<ArtworkEditorScreen> {
  static const _undoCap = 50;

  late final PixelArt _original = widget.entry.art;
  late PixelArt _art = _original;
  late Map<int, int> _counts = ConverterService.usageCounts(_original);
  late List<int> _paletteNumbers = _original.colorMap.keys.toList()..sort();

  final List<PixelArt> _undo = [];
  final List<PixelArt> _redo = [];

  /// Selected palette number; drives highlighting and the per-color actions.
  int? _selected;

  /// When true, the next tapped swatch is the merge target for [_selected].
  bool _mergeMode = false;

  /// Hold-to-compare: paints the original art instead of the edited one.
  bool _showOriginal = false;

  /// When true, filters palette swatches to low usage (< 1% or <= 2 cells).
  bool _filterLowUsage = false;

  /// Swatch compact density mode.
  bool _compactSwatches = false;

  /// Whether the sticky canvas is collapsed on mobile.
  bool _canvasCollapsed = false;

  bool _saving = false;
  late final TextEditingController _name =
      TextEditingController(text: _original.name);
  late int _difficulty = _original.difficulty;

  final _transformation = TransformationController();

  @override
  void dispose() {
    _name.dispose();
    _transformation.dispose();
    super.dispose();
  }

  bool get _gridDirty => !identical(_art, _original);

  bool get _dirty =>
      _gridDirty ||
      _name.text.trim() != _original.name ||
      _difficulty != _original.difficulty;

  /// Applies an edit: pushes the current art onto the undo stack (capped),
  /// clears redo, and drops the selection if its color no longer exists.
  void _apply(PixelArt next) {
    if (identical(next, _art)) return;
    ArtPreviewPainter.invalidate(next.id);
    setState(() {
      _undo.add(_art);
      if (_undo.length > _undoCap) _undo.removeAt(0);
      _redo.clear();
      _art = next;
      _counts = ConverterService.usageCounts(next);
      _paletteNumbers = next.colorMap.keys.toList()..sort();
      _mergeMode = false;
      if (_selected != null && !next.colorMap.containsKey(_selected)) {
        _selected = null;
      }
    });
  }

  void _undoOne() {
    if (_undo.isEmpty) return;
    final prev = _undo.removeLast();
    ArtPreviewPainter.invalidate(prev.id);
    setState(() {
      _redo.add(_art);
      _art = prev;
      _counts = ConverterService.usageCounts(prev);
      _paletteNumbers = prev.colorMap.keys.toList()..sort();
      _mergeMode = false;
      if (_selected != null && !_art.colorMap.containsKey(_selected)) {
        _selected = null;
      }
    });
  }

  void _redoOne() {
    if (_redo.isEmpty) return;
    final next = _redo.removeLast();
    ArtPreviewPainter.invalidate(next.id);
    setState(() {
      _undo.add(_art);
      _art = next;
      _counts = ConverterService.usageCounts(next);
      _paletteNumbers = next.colorMap.keys.toList()..sort();
      _mergeMode = false;
      if (_selected != null && !_art.colorMap.containsKey(_selected)) {
        _selected = null;
      }
    });
  }

  // ─── Palette operations ────────────────────────────────────────────────

  void _onSwatchTap(int number) {
    if (_mergeMode && _selected != null) {
      if (number == _selected) {
        setState(() => _mergeMode = false); // cancel
        return;
      }
      final merged = ConverterService.mergeColors(_art, _selected!, number);
      _apply(merged);
      setState(() => _selected = number);
      return;
    }
    setState(() {
      _selected = _selected == number ? null : number;
      _mergeMode = false;
    });
  }

  Future<void> _replaceSelected() async {
    final number = _selected;
    if (number == null) return;
    final current = _art.colorMap[number];
    if (current == null) return;
    final picked = await ColorPickerDialog.show(context, initial: current);
    if (picked == null) return;
    _apply(ConverterService.replaceColor(_art, number, picked));
  }

  Future<void> _removeSelected() async {
    final number = _selected;
    if (number == null || _art.colorMap.length <= 1) return;
    final count = ConverterService.usageCounts(_art)[number] ?? 0;
    // Wiping a big region is easy to fat-finger — confirm beyond a trivial
    // cell count. (Undo exists, but the jump is jarring.)
    if (count > 20) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Remove color $number?'),
          content: Text(
              '$count cells become empty. You can undo this afterwards.'),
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
    _apply(ConverterService.removeColor(_art, number));
  }

  Future<void> _autoMergeDialog() async {
    var threshold = 24.0;
    var after = ConverterService.mergeSimilar(_art, threshold).colorMap.length;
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
                  'keeping the more-used one of each pair.'),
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
                  after = ConverterService.mergeSimilar(_art, v)
                      .colorMap
                      .length;
                }),
              ),
              Text(
                '${_art.colorMap.length} colors → $after colors',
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
    if (apply != true) return;
    final merged = ConverterService.mergeSimilar(_art, threshold);
    if (merged.colorMap.length == _art.colorMap.length) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No colors close enough to merge')),
        );
      }
      return;
    }
    _apply(merged);
  }

  void _compactPalette() {
    final compacted = ConverterService.compactPalette(_art);
    if (identical(compacted, _art)) return;
    _apply(compacted);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(
              'Palette renumbered 1–${compacted.colorMap.length}')),
    );
  }

  void _exportJson() {
    final art = _artWithMetadata();
    final jsonString =
        const JsonEncoder.withIndent('  ').convert(art.toJson());
    showDialog(
      context: context,
      builder: (context) {
        final screen = MediaQuery.of(context).size;
        return AlertDialog(
          title: Text('JSON Artwork Spec — ${art.name}'),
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

  /// In-app feature guide — one row per tool so a new admin can use the
  /// editor without external docs.
  void _showHelp() {
    final isBundled = widget.entry.isBundled;
    showDialog(
      context: context,
      builder: (context) {
        final screen = MediaQuery.of(context).size;
        return AlertDialog(
          title: const Text('How editing works'),
          content: SizedBox(
            width: math.min(440, screen.width - 80),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _helpRow(
                    context,
                    Icons.touch_app_rounded,
                    'Select a color',
                    'Tap a palette swatch — its cells light up on the canvas '
                        'while everything else dims. Tap again to deselect. '
                        'Each swatch shows its number and how many cells use '
                        'it; a red border means the color is unused.',
                  ),
                  _helpRow(
                    context,
                    Icons.colorize_rounded,
                    'Replace…',
                    'Opens the color picker (sliders or hex code) and repaints '
                        'every cell of the selected color with the new one.',
                  ),
                  _helpRow(
                    context,
                    Icons.merge_rounded,
                    'Merge into…',
                    'Tap it, then tap the color you want to KEEP. All cells '
                        'of the selected color join the kept color.',
                  ),
                  _helpRow(
                    context,
                    Icons.delete_outline_rounded,
                    'Remove',
                    'Erases the selected color — its cells become empty. '
                        'The last remaining color can\'t be removed.',
                  ),
                  _helpRow(
                    context,
                    Icons.join_full_rounded,
                    'Auto-merge similar',
                    'Finds near-identical palette colors (e.g. two almost '
                        'equal whites from photo conversion) and merges each '
                        'pair, keeping the more-used one. The slider sets how '
                        'similar counts as "similar".',
                  ),
                  _helpRow(
                    context,
                    Icons.format_list_numbered_rounded,
                    'Compact numbering',
                    'Renumbers colors 1–N and drops unused palette entries. '
                        'Purely cosmetic — the app handles gaps either way.',
                  ),
                  _helpRow(
                    context,
                    Icons.compare_rounded,
                    'Hold to compare',
                    'Press and hold the chip under the canvas to see the '
                        'artwork as it was before your edits.',
                  ),
                  _helpRow(
                    context,
                    Icons.undo_rounded,
                    'Undo / redo',
                    'Every palette change can be undone (up to 50 steps) '
                        'from the top bar.',
                  ),
                  _helpRow(
                    context,
                    Icons.save_rounded,
                    'Saving',
                    isBundled
                        ? 'This is a bundled artwork, so its original pixels '
                            'ship inside the app and can\'t change. Saving '
                            'publishes your edited version as a remote '
                            'artwork and hides the bundled original — players '
                            'see only the edited copy.'
                        : 'Saving updates this remote artwork in place and '
                            'bumps the catalog version, so apps refetch it. '
                            'Visibility, ordering and split layout are '
                            'untouched.',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Got it'),
            ),
          ],
        );
      },
    );
  }

  Widget _helpRow(
      BuildContext context, IconData icon, String title, String body) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Save ──────────────────────────────────────────────────────────────

  PixelArt _artWithMetadata() => _art.copyWith(
        name: _name.text.trim().isEmpty ? _original.name : _name.text.trim(),
        difficulty: _difficulty,
      );

  Future<void> _save() async {
    if (!_dirty || _saving || _art.fillableCells == 0) return;
    setState(() => _saving = true);
    final catalog = context.read<CatalogService>();
    final entry = widget.entry;
    try {
      if (entry.isBundled) {
        // Bundled grids live in app assets — publish an edited remote copy
        // and hide the original. Publish FIRST so a failure never hides the
        // original without its replacement.
        final edited = _artWithMetadata().copyWith(
          category: entry.category,
          isPremium: entry.isPremium,
        );
        final newId = '${FirestorePaths.remoteArtIdPrefix}${entry.art.id}_'
            '${DateTime.now().millisecondsSinceEpoch}';
        final copy = PixelArt.fromJson({...edited.toJson(), 'id': newId});
        await catalog.publishArtwork(
          widget.flavorId,
          RemoteArtwork(
            art: copy,
            visible: !entry.hidden,
            sortOrder: entry.sortOrder,
            minAppVersion: RemoteArtwork.requiredMinAppVersion(copy, flavorId: widget.flavorId),
            // Lets the app hand the user's saved progress off to this copy.
            replaces: entry.art.id,
          ),
        );
        final o = entry.override;
        await catalog.saveOverride(
          widget.flavorId,
          ArtworkOverride(
            artId: entry.art.id,
            hidden: true,
            isPremium: o?.isPremium,
            diamondCost: o?.diamondCost,
            category: o?.category,
            sortOrder: o?.sortOrder,
            tag: o?.tag,
            tagExpiresAt: o?.tagExpiresAt,
          ),
        );
      } else {
        // Partial update: touches only the edited fields, so visible /
        // sortOrder / minAppVersion / partsX / partsY / createdAt survive.
        // Last write wins on concurrent edits — fine for a one-admin tool.
        final art = _artWithMetadata();
        final json = art.toJson();
        await catalog.updateRemote(widget.flavorId, art.id, {
          'grid': json['grid'],
          'colorMap': json['colorMap'],
          'name': art.name,
          'difficulty': art.difficulty,
        });
      }
      ArtPreviewPainter.invalidate(entry.art.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(entry.isBundled
                ? 'Saved as remote copy — bundled original hidden'
                : 'Artwork updated'),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copyToOtherApp() async {
    final result = await CopyArtworkDialog.show(
      context,
      currentFlavorId: widget.flavorId,
      entries: [widget.entry],
    );
    if (result != null && result.isNotEmpty && mounted) {
      final appNames =
          result.keys.map((id) => flavorById(id).displayName).join(', ');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Copied "${widget.entry.art.name}" to $appNames'),
          backgroundColor: Colors.green.shade700,
        ),
      );
    }
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your palette edits have not been saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context);
  }

  // ─── UI ────────────────────────────────────────────────────────────────

  Widget _sectionCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    Widget? trailing,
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
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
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

  Widget _mobileStickyCanvas(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = _showOriginal ? _original : _art;

    if (_canvasCollapsed) {
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        child: Row(
          children: [
            Icon(Icons.image_outlined, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${shown.gridWidth}×${shown.gridHeight} • ${_art.colorMap.length} colors',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
            if (_gridDirty)
              GestureDetector(
                onTapDown: (_) => setState(() => _showOriginal = true),
                onTapUp: (_) => setState(() => _showOriginal = false),
                onTapCancel: () => setState(() => _showOriginal = false),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.compare_rounded,
                          size: 12, color: scheme.onPrimaryContainer),
                      const SizedBox(width: 4),
                      Text('Hold Ref',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: scheme.onPrimaryContainer)),
                    ],
                  ),
                ),
              ),
            IconButton(
              tooltip: 'Expand Canvas',
              icon: const Icon(Icons.expand_more_rounded, size: 20),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              onPressed: () => setState(() => _canvasCollapsed = false),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 6, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _showOriginal
                        ? 'Original'
                        : 'Canvas (${shown.gridWidth}×${shown.gridHeight})',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_gridDirty)
                  GestureDetector(
                    onTapDown: (_) => setState(() => _showOriginal = true),
                    onTapUp: (_) => setState(() => _showOriginal = false),
                    onTapCancel: () => setState(() => _showOriginal = false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.compare_rounded,
                              size: 12, color: scheme.onPrimaryContainer),
                          const SizedBox(width: 4),
                          Text(
                            'Hold Ref',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: 'Reset Zoom & Pan',
                  icon: const Icon(Icons.center_focus_strong_rounded, size: 18),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: () => _transformation.value = Matrix4.identity(),
                ),
                IconButton(
                  tooltip: 'Collapse Canvas',
                  icon: const Icon(Icons.expand_less_rounded, size: 20),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: () => setState(() => _canvasCollapsed = true),
                ),
              ],
            ),
          ),
          Container(
            height: 210,
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.5)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const CustomPaint(painter: CheckerboardPainter()),
                  InteractiveViewer(
                    transformationController: _transformation,
                    minScale: 0.8,
                    maxScale: 8.0,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onDoubleTap: () {
                        if (_transformation.value.isIdentity()) {
                          _transformation.value =
                              Matrix4.identity()..scale(2.5, 2.5);
                        } else {
                          _transformation.value = Matrix4.identity();
                        }
                      },
                      child: Center(
                        child: RepaintBoundary(
                          child: AspectRatio(
                            aspectRatio: shown.gridWidth / shown.gridHeight,
                            child: CustomPaint(
                              painter: HighlightedArtPreviewPainter(
                                art: shown,
                                gemStyle: widget.gemStyle,
                                highlightedColor:
                                    _showOriginal ? null : _selected,
                              ),
                            ),
                          ),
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
    );
  }

  Widget _canvasCard(BuildContext context, {required bool isMobile}) {
    final scheme = Theme.of(context).colorScheme;
    final shown = _showOriginal ? _original : _art;
    return _sectionCard(
      context,
      icon: Icons.visibility_rounded,
      title: _showOriginal ? 'Original (before edits)' : 'Canvas',
      trailing: IconButton(
        tooltip: 'Reset zoom & pan',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.center_focus_strong_rounded, size: 20),
        onPressed: () => _transformation.value = Matrix4.identity(),
      ),
      children: [
        Center(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size =
                  math.min(constraints.maxWidth, isMobile ? 320.0 : 440.0);
              return Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const CustomPaint(painter: CheckerboardPainter()),
                      InteractiveViewer(
                        transformationController: _transformation,
                        minScale: 0.8,
                        maxScale: 8.0,
                        child: Center(
                          child: RepaintBoundary(
                            child: AspectRatio(
                              aspectRatio: shown.gridWidth / shown.gridHeight,
                              child: CustomPaint(
                                painter: HighlightedArtPreviewPainter(
                                  art: shown,
                                  gemStyle: widget.gemStyle,
                                  highlightedColor:
                                      _showOriginal ? null : _selected,
                                ),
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
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _statChip(context, Icons.grid_on_rounded,
                '${_art.gridWidth}×${_art.gridHeight}'),
            _statChip(context, Icons.palette_rounded,
                '${_art.colorMap.length} colors'),
            _statChip(context, Icons.apps_rounded,
                '${_art.fillableCells} cells'),
            if (_art.isSplit)
              _statChip(context, Icons.grid_view_rounded,
                  '${_art.partsX}×${_art.partsY} split'),
            if (_gridDirty)
              GestureDetector(
                onTapDown: (_) => setState(() => _showOriginal = true),
                onTapUp: (_) => setState(() => _showOriginal = false),
                onTapCancel: () => setState(() => _showOriginal = false),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.compare_rounded,
                          size: 14, color: scheme.onPrimaryContainer),
                      const SizedBox(width: 5),
                      Text(
                        'Hold to compare',
                        style: Theme.of(context)
                            .textTheme
                            .labelSmall
                            ?.copyWith(color: scheme.onPrimaryContainer),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _paletteCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final counts = _counts;
    final numbers = _paletteNumbers;
    final isMobile = MediaQuery.of(context).size.width < 768;

    final lowThreshold = math.max(2, (_art.fillableCells * 0.01).round());
    final lowCountNumbers =
        numbers.where((n) => (counts[n] ?? 0) <= lowThreshold).toList();
    final displayedNumbers = _filterLowUsage
        ? (lowCountNumbers.isNotEmpty ? lowCountNumbers : numbers)
        : numbers;

    final String hint;
    if (_mergeMode && _selected != null) {
      hint = 'Merging color $_selected — tap the color to keep '
          '(tap $_selected again to cancel)';
    } else if (_selected == null) {
      hint = 'Tap a color to select it — its cells highlight on the canvas';
    } else {
      hint = 'Color $_selected selected — '
          '${counts[_selected] ?? 0} cells';
    }

    return _sectionCard(
      context,
      icon: Icons.palette_rounded,
      title: 'Palette (${numbers.length} colors)',
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: _mergeMode
                ? scheme.primaryContainer
                : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            hint,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: _mergeMode
                      ? scheme.onPrimaryContainer
                      : scheme.onSurfaceVariant,
                ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilterChip(
              visualDensity: VisualDensity.compact,
              label: Text('All (${numbers.length})'),
              selected: !_filterLowUsage,
              onSelected: (_) => setState(() => _filterLowUsage = false),
            ),
            FilterChip(
              visualDensity: VisualDensity.compact,
              avatar: const Icon(Icons.filter_alt_outlined, size: 14),
              label: Text(
                  'Low usage (<1%) ${lowCountNumbers.isNotEmpty ? "(${lowCountNumbers.length})" : ""}'),
              selected: _filterLowUsage,
              onSelected: (selected) =>
                  setState(() => _filterLowUsage = selected),
            ),
          ],
        ),
        const SizedBox(height: 8),
        numbers.length > 20
            ? ConstrainedBox(
                constraints: BoxConstraints(maxHeight: isMobile ? 260 : 360),
                child: Scrollbar(
                  thumbVisibility: numbers.length > 24,
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final number in displayedNumbers)
                          _swatch(context, number, counts[number] ?? 0),
                      ],
                    ),
                  ),
                ),
              )
            : Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final number in displayedNumbers)
                    _swatch(context, number, counts[number] ?? 0),
                ],
              ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _selected == null ? null : _replaceSelected,
              icon: const Icon(Icons.colorize_rounded),
              label: const Text('Replace…'),
            ),
            OutlinedButton.icon(
              onPressed: _selected == null
                  ? null
                  : () => setState(() => _mergeMode = !_mergeMode),
              icon: Icon(_mergeMode
                  ? Icons.close_rounded
                  : Icons.merge_rounded),
              label: Text(_mergeMode ? 'Cancel merge' : 'Merge into…'),
            ),
            OutlinedButton.icon(
              onPressed: (_selected == null || _art.colorMap.length <= 1)
                  ? null
                  : _removeSelected,
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.error,
              ),
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Remove'),
            ),
          ],
        ),
        if (_art.colorMap.length <= 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'The last color can\'t be removed.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Widget _swatch(BuildContext context, int number, int count) {
    final scheme = Theme.of(context).colorScheme;
    final color = _art.colorMap[number]!;
    final selected = _selected == number;
    final unused = count == 0;
    final onColor =
        color.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    return Tooltip(
      message: unused
          ? 'Color $number — unused (no cells)'
          : 'Color $number — $count cells',
      child: GestureDetector(
        onTap: () => _onSwatchTap(number),
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              width: selected ? 3 : 1,
              color: selected
                  ? scheme.primary
                  : unused
                      ? scheme.error
                      : scheme.outline.withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$number',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: onColor,
                ),
              ),
              Text(
                unused ? '—' : '$count',
                style: TextStyle(
                  fontSize: 9,
                  color: onColor.withValues(alpha: 0.75),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolsCard(BuildContext context) {
    return _sectionCard(
      context,
      icon: Icons.auto_fix_high_rounded,
      title: 'Cleanup tools',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed:
                  _art.colorMap.length <= 1 ? null : _autoMergeDialog,
              icon: const Icon(Icons.join_full_rounded),
              label: const Text('Auto-merge similar…'),
            ),
            OutlinedButton.icon(
              onPressed: _compactPalette,
              icon: const Icon(Icons.format_list_numbered_rounded),
              label: const Text('Compact numbering'),
            ),
            OutlinedButton.icon(
              onPressed: _exportJson,
              icon: const Icon(Icons.code_rounded),
              label: const Text('Export JSON'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Compact renumbers colors 1–N and drops unused palette entries. '
          'The app handles sparse numbers either way.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }

  Widget _metadataCard(BuildContext context) {
    return _sectionCard(
      context,
      icon: Icons.badge_rounded,
      title: 'Details',
      children: [
        TextField(
          controller: _name,
          decoration: const InputDecoration(
            labelText: 'Name',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),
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
    );
  }

  Widget? _bundledBanner(BuildContext context) {
    if (!widget.entry.isBundled) return null;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.info_rounded,
              size: 18, color: scheme.onTertiaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'This is a bundled artwork — saving publishes an edited remote '
              'copy and hides the bundled original.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onTertiaryContainer),
            ),
          ),
        ],
      ),
    );
  }

  Widget _saveButton(BuildContext context, {bool expanded = false}) {
    final blocked = _art.fillableCells == 0;
    final button = FilledButton.icon(
      onPressed: (!_dirty || _saving || blocked) ? null : _save,
      icon: _saving
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.save_rounded),
      label: Text(
        _saving
            ? 'Saving…'
            : widget.entry.isBundled
                ? 'Save as remote copy'
                : 'Save changes',
        overflow: TextOverflow.ellipsis,
      ),
    );
    return expanded ? SizedBox(width: double.infinity, child: button) : button;
  }

  Widget _mobileBottomDock(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final blocked = _art.fillableCells == 0;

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
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: blocked
                            ? scheme.errorContainer
                            : _dirty
                                ? scheme.tertiaryContainer
                                : scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            blocked
                                ? Icons.error_outline_rounded
                                : _dirty
                                    ? Icons.edit_note_rounded
                                    : Icons.check_circle_outline_rounded,
                            size: 13,
                            color: blocked
                                ? scheme.onErrorContainer
                                : _dirty
                                    ? scheme.onTertiaryContainer
                                    : scheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            blocked
                                ? 'Grid is empty'
                                : _dirty
                                    ? 'Unsaved edits'
                                    : 'No changes',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: blocked
                                  ? scheme.onErrorContainer
                                  : _dirty
                                      ? scheme.onTertiaryContainer
                                      : scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${_art.colorMap.length} colors',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: scheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
              _saveButton(context, expanded: true),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 768;
    final banner = _bundledBanner(context);
    final blocked = _art.fillableCells == 0;

    final sideSections = [
      _paletteCard(context),
      const SizedBox(height: 12),
      _toolsCard(context),
      const SizedBox(height: 12),
      _metadataCard(context),
      if (blocked)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            'Every cell is empty — saving is blocked. Undo to restore a '
            'usable grid.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ];

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Edit — ${_original.name}',
              overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: 'How editing works',
              icon: const Icon(Icons.help_outline_rounded),
              onPressed: _showHelp,
            ),
            IconButton(
              tooltip: 'Copy to another app',
              icon: const Icon(Icons.copy_all_rounded),
              onPressed: _copyToOtherApp,
            ),
            IconButton(
              tooltip: 'Undo',
              icon: const Icon(Icons.undo_rounded),
              onPressed: _undo.isEmpty ? null : _undoOne,
            ),
            IconButton(
              tooltip: 'Redo',
              icon: const Icon(Icons.redo_rounded),
              onPressed: _redo.isEmpty ? null : _redoOne,
            ),
            if (!isMobile)
              Padding(
                padding: const EdgeInsets.only(left: 4, right: 12),
                child: Center(child: _saveButton(context)),
              ),
          ],
        ),
        body: isMobile
            ? Column(
                children: [
                  if (banner != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: banner,
                    ),
                  _mobileStickyCanvas(context),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      children: sideSections,
                    ),
                  ),
                  _mobileBottomDock(context),
                ],
              )
            : ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (banner != null) ...[
                    banner,
                    const SizedBox(height: 16),
                  ],
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: _canvasCard(context, isMobile: false),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        flex: 4,
                        child: Column(children: sideSections),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
