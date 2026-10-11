import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' show FieldValue;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models/pixel_art.dart';
import '../core/schema/artwork_override.dart';
import '../core/schema/firestore_paths.dart';
import '../core/schema/remote_artwork.dart';
import '../services/catalog_service.dart';
import '../state/admin_state.dart';
import 'artwork_editor_screen.dart';
import '../widgets/art_preview.dart';
import '../widgets/artwork_preview_dialog.dart';


/// Merged bundled + remote artwork list for the selected flavor. Bundled art
/// is edited via sparse overrides (hide / premium / category / order); remote
/// art is edited or deleted directly. Supports drag-reorder, per-art
/// completion stats, seasonal availability windows and raw JSON uploads
/// produced by tool/build_artworks.py.
class ArtworkListScreen extends StatefulWidget {
  const ArtworkListScreen({super.key});

  @override
  State<ArtworkListScreen> createState() => _ArtworkListScreenState();
}

class _ArtworkListScreenState extends State<ArtworkListScreen> {
  List<CatalogEntry>? _entries;
  Map<String, int> _stats = const {};
  String? _error;
  String _categoryFilter = 'All';
  String _statusFilter = 'All';
  String _searchQuery = '';
  bool _reorderMode = false;
  bool _orderDirty = false;
  bool _batchMode = false;
  bool _isGridView = false;
  bool _busy = false;
  final Set<String> _selectedArtIds = {};
  final _searchController = TextEditingController();
  Timer? _searchDebounce;

  String get _flavorId => context.read<AdminState>().flavor.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _categoryFilter = 'All';
      _statusFilter = 'All';
    });
  }

  /// Debounced so the filtered list isn't recomputed and rebuilt per keystroke.
  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _searchQuery = value);
    });
  }

  bool _globalPremiumEnabled = true;

  Future<void> _load({bool forceRefresh = false}) async {
    try {
      final catalog = context.read<CatalogService>();
      final (entries, stats, globalPremium) = await (
        catalog.loadCatalog(_flavorId, forceRefresh: forceRefresh),
        catalog.loadStats(_flavorId),
        catalog.loadPremiumArtworksEnabled(_flavorId),
      ).wait;
      if (mounted) {
        setState(() {
          _entries = entries;
          _stats = stats;
          _globalPremiumEnabled = globalPremium;
          _selectedArtIds.clear();
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _toggleGlobalPremium(bool enabled) async {
    final catalog = context.read<CatalogService>();
    await _run(() => catalog.setPremiumArtworksEnabled(_flavorId, enabled));
    setState(() => _globalPremiumEnabled = enabled);
  }

  Future<void> _bulkHide(bool hide) async {
    final catalog = context.read<CatalogService>();
    final selectedEntries =
        _entries?.where((e) => _selectedArtIds.contains(e.art.id)).toList() ?? [];
    if (selectedEntries.isEmpty) return;

    await _run(() => catalog.applyBulk(
          _flavorId,
          overrides: [
            for (final entry in selectedEntries.where((e) => e.isBundled))
              ArtworkOverride(
                artId: entry.art.id,
                hidden: hide ? true : null,
                isPremium: entry.override?.isPremium,
                category: entry.override?.category,
                sortOrder: entry.override?.sortOrder,
              ),
          ],
          remoteFields: {
            for (final entry in selectedEntries.where((e) => !e.isBundled))
              entry.art.id: {'visible': !hide},
          },
        ));
    setState(() => _selectedArtIds.clear());
  }

  Future<void> _bulkSetPremium(bool premium) async {
    final catalog = context.read<CatalogService>();
    final selectedEntries =
        _entries?.where((e) => _selectedArtIds.contains(e.art.id)).toList() ?? [];
    if (selectedEntries.isEmpty) return;

    await _run(() => catalog.applyBulk(
          _flavorId,
          overrides: [
            for (final entry in selectedEntries.where((e) => e.isBundled))
              ArtworkOverride(
                artId: entry.art.id,
                hidden: entry.override?.hidden,
                isPremium: premium == entry.art.isPremium ? null : premium,
                category: entry.override?.category,
                sortOrder: entry.override?.sortOrder,
              ),
          ],
          remoteFields: {
            for (final entry in selectedEntries.where((e) => !e.isBundled))
              entry.art.id: {'isPremium': premium},
          },
        ));
    setState(() => _selectedArtIds.clear());
  }

  Future<void> _bulkDelete() async {
    final catalog = context.read<CatalogService>();
    final selectedEntries = _entries
            ?.where((e) => _selectedArtIds.contains(e.art.id))
            .toList() ??
        [];
    if (selectedEntries.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${selectedEntries.length} Artworks?'),
        content: Text(
          'Are you sure you want to delete ${selectedEntries.length} selected artwork(s)? '
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete All Selected'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _run(() => catalog.applyBulk(
          _flavorId,
          deleteBundledIds: [
            for (final entry in selectedEntries.where((e) => e.isBundled))
              entry.art.id,
          ],
          deleteRemoteIds: [
            for (final entry in selectedEntries.where((e) => !e.isBundled))
              entry.art.id,
          ],
        ));
    setState(() => _selectedArtIds.clear());
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens the palette editor; reloads when it pops with `true` (saved).
  Future<void> _openEditor(CatalogEntry entry, bool gemStyle) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ArtworkEditorScreen(
          entry: entry,
          flavorId: _flavorId,
          gemStyle: gemStyle,
        ),
      ),
    );
    if (changed == true) _load();
  }

  Future<void> _toggleHidden(CatalogEntry entry) {
    final catalog = context.read<CatalogService>();
    return _run(() {
      if (entry.isBundled) {
        final o = entry.override;
        return catalog.saveOverride(
          _flavorId,
          ArtworkOverride(
            artId: entry.art.id,
            hidden: entry.hidden ? null : true,
            isPremium: o?.isPremium,
            category: o?.category,
            sortOrder: o?.sortOrder,
          ),
        );
      }
      return catalog.updateRemote(
        _flavorId,
        entry.art.id,
        {'visible': entry.hidden},
      );
    });
  }

  Future<void> _togglePremium(CatalogEntry entry) {
    final catalog = context.read<CatalogService>();
    final newValue = !entry.isPremium;
    return _run(() {
      if (entry.isBundled) {
        final o = entry.override;
        return catalog.saveOverride(
          _flavorId,
          ArtworkOverride(
            artId: entry.art.id,
            hidden: o?.hidden,
            // Only keep the override when it differs from the bundled value.
            isPremium: newValue == entry.art.isPremium ? null : newValue,
            category: o?.category,
            sortOrder: o?.sortOrder,
          ),
        );
      }
      return catalog.updateRemote(
        _flavorId,
        entry.art.id,
        {'isPremium': newValue},
      );
    });
  }

  Future<void> _editCategory(CatalogEntry entry) async {
    final catalog = context.read<CatalogService>();
    final controller = TextEditingController(text: entry.category);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Category — ${entry.art.name}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Category',
            helperText: entry.isBundled
                ? 'Bundled value: ${entry.art.category}'
                : null,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty || result == entry.category) return;

    await _run(() {
      if (entry.isBundled) {
        final o = entry.override;
        return catalog.saveOverride(
          _flavorId,
          ArtworkOverride(
            artId: entry.art.id,
            hidden: o?.hidden,
            isPremium: o?.isPremium,
            diamondCost: o?.diamondCost,
            category: result == entry.art.category ? null : result,
            sortOrder: o?.sortOrder,
          ),
        );
      }
      return catalog.updateRemote(_flavorId, entry.art.id, {
        'category': result,
      });
    });
  }

  Future<void> _editDiamondCost(CatalogEntry entry) async {
    final catalog = context.read<CatalogService>();
    final controller = TextEditingController(
      text: '${entry.art.diamondCost ?? 100}',
    );
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Diamond Cost — ${entry.art.name}'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Unlock Cost (diamonds)',
            helperText: 'Default: 100 diamonds',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.diamond_rounded, color: Colors.amber),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final val = int.tryParse(controller.text.trim());
              Navigator.pop(context, val ?? 100);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null) return;

    await _run(() {
      if (entry.isBundled) {
        final o = entry.override;
        return catalog.saveOverride(
          _flavorId,
          ArtworkOverride(
            artId: entry.art.id,
            hidden: o?.hidden,
            isPremium: o?.isPremium,
            diamondCost: result,
            category: o?.category,
            sortOrder: o?.sortOrder,
          ),
        );
      }
      return catalog.updateRemote(_flavorId, entry.art.id, {
        'diamondCost': result,
      });
    });
  }

  /// Seasonal availability window (remote artworks only).
  Future<void> _editAvailability(CatalogEntry entry) async {
    final catalog = context.read<CatalogService>();
    var from = entry.art.availableFrom;
    var until = entry.art.availableUntil;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pick(bool isFrom) async {
            final now = DateTime.now();
            final picked = await showDatePicker(
              context: context,
              initialDate: (isFrom ? from : until) ?? now,
              firstDate: DateTime(now.year - 1),
              lastDate: DateTime(now.year + 3),
            );
            if (picked != null) {
              setDialogState(() {
                if (isFrom) {
                  from = picked;
                } else {
                  // Window closes at the END of the picked day.
                  until = DateTime(
                      picked.year, picked.month, picked.day, 23, 59, 59);
                }
              });
            }
          }

          String label(DateTime? d) =>
              d == null ? 'Not set' : d.toString().split(' ').first;

          return AlertDialog(
            title: Text('Availability — ${entry.art.name}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Limited-time art shows a "Limited" badge in the app and '
                  'disappears when the window closes.',
                ),
                const SizedBox(height: 12),
                ListTile(
                  title: const Text('Available from'),
                  subtitle: Text(label(from)),
                  trailing: from == null
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setDialogState(() => from = null),
                        ),
                  onTap: () => pick(true),
                ),
                ListTile(
                  title: const Text('Available until'),
                  subtitle: Text(label(until)),
                  trailing: until == null
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setDialogState(() => until = null),
                        ),
                  onTap: () => pick(false),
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
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
    if (saved != true) return;

    await _run(() => catalog.updateRemote(_flavorId, entry.art.id, {
          'availableFrom':
              from == null ? FieldValue.delete() : from!.toIso8601String(),
          'availableUntil':
              until == null ? FieldValue.delete() : until!.toIso8601String(),
        }));
  }

  Future<void> _deleteArtwork(CatalogEntry entry) async {
    final catalog = context.read<CatalogService>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${entry.art.name}"?'),
        content: Text(
          entry.isBundled
              ? '"${entry.art.name}" (${entry.art.id}) will be removed from the catalog index and hidden in client apps. '
                'Players who already completed it keep their local progress records.'
              : '"${entry.art.name}" (${entry.art.id}) will be removed from Firestore. '
                'Players who already completed it keep their local progress records.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(() => catalog.deleteArtwork(_flavorId, entry));
  }

  /// Upload one or more artwork JSON files built with tool/build_artworks.py.
  Future<void> _uploadJson() async {
    final catalog = context.read<CatalogService>();
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      allowMultiple: true,
      withData: true,
    );
    if (picked == null) return;

    // Parse everything first, then publish the valid files as one batch
    // (one round trip, one catalogVersion bump).
    final toPublish = <RemoteArtwork>[];
    for (final file in picked.files) {
      if (file.bytes == null) continue;
      try {
        final json =
            jsonDecode(utf8.decode(file.bytes!)) as Map<String, dynamic>;
        var art = PixelArt.fromJson(json);
        // Re-id bundled-style JSON so it can't collide with bundled ids.
        if (!RemoteArtwork.hasRemoteId(art.id)) {
          final reId = '${FirestorePaths.remoteArtIdPrefix}${art.id}';
          art = PixelArt.fromJson({...json, 'id': reId});
        }
        toPublish.add(RemoteArtwork(art: art));
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${file.name}: $e')),
          );
        }
      }
    }
    if (toPublish.isEmpty) return;
    try {
      await catalog.publishArtworks(_flavorId, toPublish);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Publish failed: $e')));
      }
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Published ${toPublish.length} artwork(s)')),
      );
    }
    await _load();
  }

  Future<void> _saveOrder() async {
    final catalog = context.read<CatalogService>();
    await _run(() => catalog.saveOrder(_flavorId, _entries!));
    if (mounted) {
      setState(() {
        _reorderMode = false;
        _orderDirty = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Order saved')),
      );
    }
  }

  Future<void> _publishCatalogVersion() async {
    final flavor = context.read<AdminState>().flavor;
    final catalog = context.read<CatalogService>();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.rocket_launch_rounded, color: Colors.deepPurple),
            SizedBox(width: 8),
            Text('Publish Catalog Changes?'),
          ],
        ),
        content: Text(
          'This will increment ${flavor.displayName}\'s catalog version live.\n\n'
          'Mobile app clients will be signaled to pull the latest artwork additions, updates, and overrides.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.rocket_launch_rounded),
            label: const Text('Publish Live'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    await _run(() => catalog.bumpCatalogVersion(_flavorId));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Catalog version published live!'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final flavor = context.watch<AdminState>().flavor;
    final isMobile = MediaQuery.of(context).size.width < 768;

    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded,
                size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text('Failed to load: $_error', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                setState(() => _error = null);
                _load();
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    final entries = _entries;
    if (entries == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final categories = {'All', ...entries.map((e) => e.category)}.toList();
    final statuses = ['All', 'Bundled', 'Remote', 'Drafts', 'Hidden', 'Premium', 'Free'];

    final visible = _reorderMode
        ? entries
        : entries.where((e) {
            if (_categoryFilter != 'All' && e.category != _categoryFilter) {
              return false;
            }
            if (_searchQuery.isNotEmpty) {
              final query = _searchQuery.toLowerCase();
              final matchesName = e.art.name.toLowerCase().contains(query);
              final matchesId = e.art.id.toLowerCase().contains(query);
              if (!matchesName && !matchesId) return false;
            }
            final isDraft = !e.isBundled && !e.remote!.visible;
            if (_statusFilter == 'Bundled' && !e.isBundled) return false;
            if (_statusFilter == 'Remote' && e.isBundled) return false;
            if (_statusFilter == 'Drafts' && !isDraft) return false;
            if (_statusFilter == 'Hidden' && !e.hidden) return false;
            if (_statusFilter == 'Premium' && !e.isPremium) return false;
            if (_statusFilter == 'Free' && e.isPremium) return false;
            return true;
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
              isMobile ? 16 : 24, isMobile ? 16 : 24, isMobile ? 16 : 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${flavor.displayName} — artworks (${entries.length})',
                    style: isMobile
                        ? Theme.of(context).textTheme.titleLarge
                        : Theme.of(context).textTheme.headlineSmall,
                  ),
                  if (_reorderMode) ...[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton.icon(
                          onPressed: _orderDirty ? _saveOrder : null,
                          icon: const Icon(Icons.save_rounded),
                          label: const Text('Save order'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () {
                            setState(() {
                              _reorderMode = false;
                              _orderDirty = false;
                            });
                            _load(); // Discard unsaved moves.
                          },
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ] else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilterChip(
                          avatar: Icon(
                            Icons.workspace_premium_rounded,
                            size: 16,
                            color: _globalPremiumEnabled ? Colors.amber : Colors.grey,
                          ),
                          label: Text(
                            _globalPremiumEnabled
                                ? 'Global Premium: ON'
                                : 'Global Premium: OFF',
                            style: TextStyle(
                              fontSize: 12,
                              color: _globalPremiumEnabled ? Colors.amber.shade800 : null,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          selected: _globalPremiumEnabled,
                          onSelected: (val) => _toggleGlobalPremium(val),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => setState(() => _batchMode = !_batchMode),
                          icon: Icon(
                            _batchMode
                                ? Icons.check_box_outlined
                                : Icons.library_add_check_rounded,
                            color: _batchMode ? Colors.amber : null,
                          ),
                          label: Text(_batchMode ? 'Done Batch' : 'Batch Select'),
                        ),
                        OutlinedButton.icon(
                          onPressed: entries.isEmpty
                              ? null
                              : () => setState(() => _reorderMode = true),
                          icon: const Icon(Icons.swap_vert_rounded),
                          label: Text(isMobile ? 'Reorder' : 'Reorder catalog'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _uploadJson,
                          icon: const Icon(Icons.upload_file_rounded),
                          label: const Text('Upload JSON'),
                        ),
                        FilledButton.icon(
                          onPressed: _publishCatalogVersion,
                          icon: const Icon(Icons.rocket_launch_rounded),
                          label: const Text('Publish Live'),
                        ),
                        IconButton(
                          tooltip: 'Reload',
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                        const SizedBox(width: 4),
                        SegmentedButton<bool>(
                          showSelectedIcon: false,
                          style: const ButtonStyle(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          segments: const [
                            ButtonSegment(
                              value: false,
                              icon: Icon(Icons.view_list_rounded, size: 18),
                              tooltip: 'List View',
                            ),
                            ButtonSegment(
                              value: true,
                              icon: Icon(Icons.grid_view_rounded, size: 18),
                              tooltip: 'Gallery Grid View',
                            ),
                          ],
                          selected: {_isGridView},
                          onSelectionChanged: (set) =>
                              setState(() => _isGridView = set.first),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
              if (!_reorderMode) ...[
                const SizedBox(height: 12),
                // Search bar and Category filter row - responsive
                isMobile
                    ? Column(
                        children: [
                          TextField(
                            controller: _searchController,
                            decoration: InputDecoration(
                              hintText: 'Search by name or ID...',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _searchQuery.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear search',
                                      icon: const Icon(Icons.close_rounded),
                                      onPressed: () {
                                        _searchDebounce?.cancel();
                                        _searchController.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                    ),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            onChanged: _onSearchChanged,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const Text('Category: ',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .outlineVariant),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      isExpanded: true,
                                      value: _categoryFilter,
                                      items: [
                                        for (final c in categories)
                                          DropdownMenuItem(
                                            value: c,
                                            child: Text(
                                              c,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontSize: 13),
                                            ),
                                          ),
                                      ],
                                      onChanged: (c) => setState(
                                          () => _categoryFilter = c ?? 'All'),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              decoration: InputDecoration(
                                hintText: 'Search by artwork name or ID...',
                                prefixIcon: const Icon(Icons.search_rounded),
                                suffixIcon: _searchQuery.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Clear search',
                                        icon: const Icon(Icons.close_rounded),
                                        onPressed: () {
                                          _searchDebounce?.cancel();
                                          _searchController.clear();
                                          setState(() => _searchQuery = '');
                                        },
                                      ),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                              onChanged: _onSearchChanged,
                            ),
                          ),
                          const SizedBox(width: 12),
                          DropdownButton<String>(
                            value: _categoryFilter,
                            items: [
                              for (final c in categories)
                                DropdownMenuItem(
                                    value: c, child: Text('Category: $c')),
                            ],
                            onChanged: (c) =>
                                setState(() => _categoryFilter = c ?? 'All'),
                          ),
                        ],
                      ),
                const SizedBox(height: 8),
                // Status Filter Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      const Text('Status: ',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600)),
                      for (final st in statuses) ...[
                        Padding(
                          padding: const EdgeInsets.only(right: 6.0),
                          child: FilterChip(
                            label: Text(st, style: const TextStyle(fontSize: 12)),
                            selected: _statusFilter == st,
                            onSelected: (selected) {
                              if (selected) setState(() => _statusFilter = st);
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_searchQuery.isNotEmpty ||
                    _categoryFilter != 'All' ||
                    _statusFilter != 'All') ...[
                  const SizedBox(height: 8),
                  Text(
                    'Showing ${visible.length} of ${entries.length} artworks',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ],
          ),
        ),
        if (_busy) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(minHeight: 2),
        ],
        if (_batchMode) ...[
          Container(
            color: Theme.of(context).colorScheme.primaryContainer,
            padding: EdgeInsets.symmetric(
                horizontal: isMobile ? 12 : 24, vertical: 8),
            child: isMobile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _selectedArtIds.isEmpty
                                ? 'Tap checkboxes to select'
                                : '${_selectedArtIds.length} Selected',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                      if (_selectedArtIds.length ==
                                          visible.length) {
                                        _selectedArtIds.clear();
                                      } else {
                                        _selectedArtIds
                                          ..clear()
                                          ..addAll(
                                              visible.map((e) => e.art.id));
                                      }
                                    }),
                            child: Text(
                              _selectedArtIds.length == visible.length &&
                                      visible.isNotEmpty
                                  ? 'Clear all'
                                  : 'Select all (${visible.length})',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              icon: const Icon(Icons.visibility_off_rounded,
                                  size: 14),
                              label: const Text('Hide', style: TextStyle(fontSize: 11)),
                              onPressed: _selectedArtIds.isEmpty || _busy
                                  ? null
                                  : () => _bulkHide(true),
                            ),
                            const SizedBox(width: 6),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              icon: const Icon(Icons.visibility_rounded,
                                  size: 14),
                              label: const Text('Show', style: TextStyle(fontSize: 11)),
                              onPressed: _selectedArtIds.isEmpty || _busy
                                  ? null
                                  : () => _bulkHide(false),
                            ),
                            const SizedBox(width: 6),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              icon: const Icon(Icons.workspace_premium_rounded,
                                  size: 14, color: Colors.amber),
                              label: const Text('Premium', style: TextStyle(fontSize: 11)),
                              onPressed: _selectedArtIds.isEmpty || _busy
                                  ? null
                                  : () => _bulkSetPremium(true),
                            ),
                            const SizedBox(width: 6),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor:
                                    Theme.of(context).colorScheme.error,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 14),
                              label: const Text('Delete',
                                  style: TextStyle(fontSize: 11)),
                              onPressed: _selectedArtIds.isEmpty || _busy
                                  ? null
                                  : _bulkDelete,
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Text(
                        _selectedArtIds.isEmpty
                            ? 'Tap checkboxes to select'
                            : '${_selectedArtIds.length} Selected',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  if (_selectedArtIds.length ==
                                      visible.length) {
                                    _selectedArtIds.clear();
                                  } else {
                                    _selectedArtIds
                                      ..clear()
                                      ..addAll(
                                          visible.map((e) => e.art.id));
                                  }
                                }),
                        child: Text(
                          _selectedArtIds.length == visible.length &&
                                  visible.isNotEmpty
                              ? 'Clear selection'
                              : 'Select all (${visible.length})',
                        ),
                      ),
                      const Spacer(),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.visibility_off_rounded,
                                size: 16),
                            label: const Text('Bulk Hide'),
                            onPressed: _selectedArtIds.isEmpty || _busy
                                ? null
                                : () => _bulkHide(true),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.visibility_rounded,
                                size: 16),
                            label: const Text('Bulk Show'),
                            onPressed: _selectedArtIds.isEmpty || _busy
                                ? null
                                : () => _bulkHide(false),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.workspace_premium_rounded,
                                size: 16, color: Colors.amber),
                            label: const Text('Make Premium'),
                            onPressed: _selectedArtIds.isEmpty || _busy
                                ? null
                                : () => _bulkSetPremium(true),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  Theme.of(context).colorScheme.error,
                            ),
                            icon: const Icon(Icons.delete_outline_rounded,
                                size: 16),
                            label: const Text('Delete'),
                            onPressed: _selectedArtIds.isEmpty || _busy
                                ? null
                                : _bulkDelete,
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
        if (_reorderMode)
          Padding(
            padding: EdgeInsets.fromLTRB(
                isMobile ? 16 : 24, 8, isMobile ? 16 : 24, 0),
            child: Text(
              'Drag rows into the order the app should show them, then Save.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (entries.isEmpty)
          const Expanded(
            child: Center(
              child: Text(
                'No artworks in Firestore yet.\nRun tool/seed_firestore.py '
                'to mirror the bundled catalog, or publish from the Creator tab.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        else if (_reorderMode)
          Expanded(
            child: ReorderableListView.builder(
              padding: EdgeInsets.all(isMobile ? 16 : 24),
              itemCount: entries.length,
              onReorder: (oldIndex, newIndex) {
                setState(() {
                  if (newIndex > oldIndex) newIndex--;
                  final moved = entries.removeAt(oldIndex);
                  entries.insert(newIndex, moved);
                  _orderDirty = true;
                });
              },
              itemBuilder: (context, i) => Card(
                key: ValueKey(entries[i].art.id),
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: ArtPreview(
                    art: entries[i].art,
                    gemStyle: flavor.gemStyle,
                    size: 44,
                  ),
                  title: Text(entries[i].art.name),
                  subtitle: Text(entries[i].art.id),
                  trailing: const Icon(Icons.drag_handle_rounded),
                ),
              ),
            ),
          )
        else if (visible.isEmpty)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.search_off_rounded,
                      size: 48, color: Theme.of(context).colorScheme.outline),
                  const SizedBox(height: 12),
                  const Text('No artworks match the current filters.'),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _clearFilters,
                    icon: const Icon(Icons.filter_alt_off_rounded),
                    label: const Text('Clear filters'),
                  ),
                ],
              ),
            ),
          )
        else if (_isGridView)
          Expanded(
            child: GridView.builder(
              cacheExtent: 250,
              padding: EdgeInsets.all(isMobile ? 12 : 20),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: isMobile ? 190 : 250,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: isMobile ? 0.72 : 0.74,
              ),
              itemCount: visible.length,
              itemBuilder: (context, i) =>
                  _buildGridCard(context, visible[i], flavor.gemStyle, isMobile),
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              cacheExtent: 250,
              padding: EdgeInsets.all(isMobile ? 16 : 24),
              itemCount: visible.length,
              itemBuilder: (context, i) =>
                  _buildRow(context, visible[i], flavor.gemStyle, isMobile),
            ),
          ),
      ],
    );
  }

  Widget _buildGridCard(
      BuildContext context, CatalogEntry entry, bool gemStyle, bool isMobile) {
    final art = entry.art;
    final completions = _stats[art.id] ?? 0;
    final isDraft = !entry.isBundled && !entry.remote!.visible;
    final isSelected = _selectedArtIds.contains(art.id);
    final theme = Theme.of(context);

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected
              ? theme.colorScheme.primary
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          width: isSelected ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: _batchMode
            ? () {
                setState(() {
                  if (isSelected) {
                    _selectedArtIds.remove(art.id);
                  } else {
                    _selectedArtIds.add(art.id);
                  }
                });
              }
            : () => ArtworkPreviewDialog.show(
                  context,
                  art: art,
                  gemStyle: gemStyle,
                  subtitle:
                      '${entry.isBundled ? "Bundled Catalog" : "Remote Catalog"} • ${entry.category}',
                ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: Row(
                children: [
                  if (_batchMode) ...[
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: Checkbox(
                        value: isSelected,
                        onChanged: (val) {
                          setState(() {
                            if (val == true) {
                              _selectedArtIds.add(art.id);
                            } else {
                              _selectedArtIds.remove(art.id);
                            }
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: entry.isBundled
                          ? Colors.blue.withValues(alpha: 0.12)
                          : Colors.teal.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      entry.isBundled ? 'BUNDLED' : 'REMOTE',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: entry.isBundled ? Colors.blue.shade700 : Colors.teal.shade700,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (entry.isPremium)
                    const Tooltip(
                      message: 'Premium artwork',
                      child: Icon(Icons.workspace_premium_rounded,
                          size: 16, color: Colors.amber),
                    ),
                  if (entry.hidden || isDraft)
                    const Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: Tooltip(
                        message: 'Hidden from client app',
                        child: Icon(Icons.visibility_off_rounded,
                            size: 16, color: Colors.grey),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
                  child: ArtPreview(
                    art: art,
                    gemStyle: gemStyle,
                    size: isMobile ? 80 : 100,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    art.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Text(
                        '${art.gridWidth}×${art.gridHeight}',
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.outline,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text('•', style: TextStyle(color: theme.colorScheme.outline, fontSize: 10)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          entry.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ),
                      if (completions > 0) ...[
                        const SizedBox(width: 4),
                        Text(
                          '$completions✓',
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.green.shade700,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                border: Border(
                  top: BorderSide(
                    color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    tooltip: 'Edit details',
                    icon: const Icon(Icons.edit_rounded, size: 16),
                    onPressed: () => _openEditor(entry, gemStyle),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    tooltip: entry.hidden || isDraft ? 'Show' : 'Hide',
                    icon: Icon(
                      entry.hidden || isDraft
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 16,
                    ),
                    onPressed: () => _toggleHidden(entry),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    tooltip: entry.isPremium ? 'Make Free' : 'Make Premium',
                    icon: Icon(
                      Icons.workspace_premium_rounded,
                      size: 16,
                      color: entry.isPremium ? Colors.amber : null,
                    ),
                    onPressed: () => _togglePremium(entry),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    tooltip: '${art.unlockDiamondCost} 💎',
                    icon: const Icon(Icons.diamond_rounded, size: 16, color: Colors.amber),
                    onPressed: () => _editDiamondCost(entry),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    tooltip: 'Delete artwork',
                    icon: const Icon(Icons.delete_outline_rounded, size: 16, color: Colors.red),
                    onPressed: () => _deleteArtwork(entry),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(
      BuildContext context, CatalogEntry entry, bool gemStyle, bool isMobile) {
    final art = entry.art;
    final completions = _stats[art.id] ?? 0;
    final isDraft = !entry.isBundled && !entry.remote!.visible;
    final isSelected = _selectedArtIds.contains(art.id);

    final actionButtons = [
      IconButton(
        tooltip: entry.isBundled
            ? 'Edit palette (saves as remote copy)'
            : 'Edit palette & details',
        icon: const Icon(Icons.edit_rounded),
        onPressed: () => _openEditor(entry, gemStyle),
      ),
      IconButton(
        tooltip: entry.hidden || isDraft
            ? 'Publish / show in app'
            : 'Hide from app',
        icon: Icon(entry.hidden || isDraft
            ? Icons.visibility_off_rounded
            : Icons.visibility_rounded),
        onPressed: () => _toggleHidden(entry),
      ),
      IconButton(
        tooltip: entry.isPremium ? 'Make free' : 'Make premium',
        icon: Icon(
          Icons.workspace_premium_rounded,
          color: entry.isPremium ? Colors.amber : null,
        ),
        onPressed: () => _togglePremium(entry),
      ),
      IconButton(
        tooltip: 'Edit diamond cost (${art.unlockDiamondCost} 💎)',
        icon: const Icon(Icons.diamond_rounded, color: Colors.amber),
        onPressed: () => _editDiamondCost(entry),
      ),
      IconButton(
        tooltip: 'Edit category',
        icon: const Icon(Icons.category_rounded),
        onPressed: () => _editCategory(entry),
      ),
      if (!entry.isBundled)
        IconButton(
          tooltip: 'Availability window (seasonal / limited)',
          icon: Icon(
            Icons.event_rounded,
            color: art.availableUntil != null ? Colors.deepOrange : null,
          ),
          onPressed: () => _editAvailability(entry),
        ),
      IconButton(
        tooltip: 'Delete artwork',
        icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
        onPressed: () => _deleteArtwork(entry),
      ),
    ];

    final previewTile = Tooltip(
      message: 'Tap to view enlarged artwork',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => ArtworkPreviewDialog.show(
          context,
          art: art,
          gemStyle: gemStyle,
          subtitle:
              '${entry.isBundled ? "Bundled Catalog" : "Remote Catalog"} • ${entry.category}',
        ),
        child: ArtPreview(
            art: art, gemStyle: gemStyle, size: isMobile ? 44 : 56),
      ),
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: isSelected
          ? Theme.of(context).colorScheme.primaryContainer.withAlpha(80)
          : null,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: isMobile ? 4.0 : 0.0),
        child: ListTile(
          leading: _batchMode
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: isSelected,
                      onChanged: (val) {
                        setState(() {
                          if (val == true) {
                            _selectedArtIds.add(art.id);
                          } else {
                            _selectedArtIds.remove(art.id);
                          }
                        });
                      },
                    ),
                    previewTile,
                  ],
                )
              : previewTile,
          title: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                art.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              _Badge(
                label: entry.isBundled ? 'bundled' : 'remote',
                color: entry.isBundled ? Colors.blueGrey : Colors.teal,
              ),
              if (isDraft)
                const _Badge(label: 'draft', color: Colors.deepPurple)
              else if (entry.hidden)
                const _Badge(label: 'hidden', color: Colors.red),
              if (entry.isPremium)
                const _Badge(label: 'premium', color: Colors.amber),
              if (art.availableUntil != null)
                _Badge(
                  label:
                      'until ${art.availableUntil!.toString().split(' ').first}',
                  color: Colors.deepOrange,
                ),
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4.0),
            child: Text(
              '${art.id} • ${entry.category} • '
              '${art.gridWidth}x${art.gridHeight} • ${art.colorCount} colors • '
              'diff ${art.difficulty} • '
              '$completions completion${completions == 1 ? '' : 's'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          trailing: isMobile
              ? PopupMenuButton<int>(
                  icon: const Icon(Icons.more_vert_rounded),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      onTap: () => _openEditor(entry, gemStyle),
                      child: Row(
                        children: [
                          const Icon(Icons.edit_rounded),
                          const SizedBox(width: 8),
                          Text(entry.isBundled
                              ? 'Edit Palette (as copy)'
                              : 'Edit Palette'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      onTap: () => _toggleHidden(entry),
                      child: Row(
                        children: [
                          Icon(entry.hidden || isDraft
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded),
                          const SizedBox(width: 8),
                          Text(entry.hidden || isDraft ? 'Publish' : 'Hide'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      onTap: () => _togglePremium(entry),
                      child: Row(
                        children: [
                          Icon(
                            Icons.workspace_premium_rounded,
                            color: entry.isPremium ? Colors.amber : null,
                          ),
                          const SizedBox(width: 8),
                          Text(entry.isPremium ? 'Make Free' : 'Make Premium'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      onTap: () => _editDiamondCost(entry),
                      child: Row(
                        children: [
                          const Icon(Icons.diamond_rounded, color: Colors.amber),
                          const SizedBox(width: 8),
                          Text('Edit Diamond Cost (${art.unlockDiamondCost} 💎)'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      onTap: () => _editCategory(entry),
                      child: const Row(
                        children: [
                          Icon(Icons.category_rounded),
                          SizedBox(width: 8),
                          Text('Edit Category'),
                        ],
                      ),
                    ),
                    if (!entry.isBundled)
                      PopupMenuItem(
                        onTap: () => _editAvailability(entry),
                        child: Row(
                          children: [
                            Icon(
                              Icons.event_rounded,
                              color: art.availableUntil != null
                                  ? Colors.deepOrange
                                  : null,
                            ),
                            const SizedBox(width: 8),
                            const Text('Availability'),
                          ],
                        ),
                      ),
                    PopupMenuItem(
                      onTap: () => _deleteArtwork(entry),
                      child: const Row(
                        children: [
                          Icon(Icons.delete_outline_rounded,
                              color: Colors.red),
                          SizedBox(width: 8),
                          Text('Delete', style: TextStyle(color: Colors.red)),
                        ],
                      ),
                    ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: actionButtons,
                ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;

  const _Badge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
            fontSize: 11, color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
