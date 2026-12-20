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
import '../core/flavors.dart';
import '../state/admin_state.dart';
import 'artwork_editor_screen.dart';
import '../widgets/art_preview.dart';
import '../widgets/artwork_preview_dialog.dart';
import '../widgets/category_dropdown_field.dart';
import '../widgets/copy_artwork_dialog.dart';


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
                diamondCost: entry.override?.diamondCost,
                category: entry.override?.category,
                sortOrder: entry.override?.sortOrder,
                tag: entry.override?.tag,
                tagExpiresAt: entry.override?.tagExpiresAt,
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
                diamondCost: entry.override?.diamondCost,
                category: entry.override?.category,
                sortOrder: entry.override?.sortOrder,
                tag: entry.override?.tag,
                tagExpiresAt: entry.override?.tagExpiresAt,
              ),
          ],
          remoteFields: {
            for (final entry in selectedEntries.where((e) => !e.isBundled))
              entry.art.id: {'isPremium': premium},
          },
        ));
    setState(() => _selectedArtIds.clear());
  }

  Future<void> _bulkSetCategory() async {
    final selectedEntries =
        _entries?.where((e) => _selectedArtIds.contains(e.art.id)).toList() ?? [];
    if (selectedEntries.isEmpty) return;

    final controller =
        TextEditingController(text: selectedEntries.first.category);
    final targetCategory = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Change Category (${selectedEntries.length} items)'),
        content: SizedBox(
          width: 380,
          child: CategoryDropdownField(
            controller: controller,
            autofocus: true,
            labelText: 'Target Category',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Apply to All'),
          ),
        ],
      ),
    );

    if (targetCategory == null || targetCategory.isEmpty) return;
    final catalog = context.read<CatalogService>();

    await _run(() => catalog.applyBulk(
          _flavorId,
          overrides: [
            for (final entry in selectedEntries.where((e) => e.isBundled))
              ArtworkOverride(
                artId: entry.art.id,
                hidden: entry.override?.hidden,
                isPremium: entry.override?.isPremium,
                diamondCost: entry.override?.diamondCost,
                category: targetCategory == entry.art.category
                    ? null
                    : targetCategory,
                sortOrder: entry.override?.sortOrder,
                tag: entry.override?.tag,
                tagExpiresAt: entry.override?.tagExpiresAt,
              ),
          ],
          remoteFields: {
            for (final entry in selectedEntries.where((e) => !e.isBundled))
              entry.art.id: {'category': targetCategory},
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

  Future<void> _copyArtwork(CatalogEntry entry) async {
    final result = await CopyArtworkDialog.show(
      context,
      currentFlavorId: _flavorId,
      entries: [entry],
    );
    if (result != null && result.isNotEmpty && mounted) {
      final appNames =
          result.keys.map((id) => flavorById(id).displayName).join(', ');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Copied "${entry.art.name}" to $appNames'),
          backgroundColor: Colors.green.shade700,
        ),
      );
    }
  }

  Future<void> _bulkCopyToOtherApps() async {
    final selectedEntries =
        _entries?.where((e) => _selectedArtIds.contains(e.art.id)).toList() ??
            [];
    if (selectedEntries.isEmpty) return;

    final result = await CopyArtworkDialog.show(
      context,
      currentFlavorId: _flavorId,
      entries: selectedEntries,
    );
    if (result != null && result.isNotEmpty && mounted) {
      final appNames =
          result.keys.map((id) => flavorById(id).displayName).join(', ');
      setState(() => _selectedArtIds.clear());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Successfully copied ${selectedEntries.length} artwork(s) to $appNames'),
          backgroundColor: Colors.green.shade700,
        ),
      );
    }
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
            diamondCost: o?.diamondCost,
            category: o?.category,
            sortOrder: o?.sortOrder,
            tag: o?.tag,
            tagExpiresAt: o?.tagExpiresAt,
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
            diamondCost: o?.diamondCost,
            category: o?.category,
            sortOrder: o?.sortOrder,
            tag: o?.tag,
            tagExpiresAt: o?.tagExpiresAt,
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
        content: SizedBox(
          width: 380,
          child: CategoryDropdownField(
            controller: controller,
            autofocus: true,
            labelText: 'Category',
            helperText: entry.isBundled
                ? 'Bundled value: ${entry.art.category}'
                : null,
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
            tag: o?.tag,
            tagExpiresAt: o?.tagExpiresAt,
          ),
        );
      }
      return catalog.updateRemote(_flavorId, entry.art.id, {
        'category': result,
      });
    });
  }

  Future<void> _editTag(CatalogEntry entry) async {
    final catalog = context.read<CatalogService>();
    final currentTag = entry.tag ?? '';
    final options = ['None (Clear)', 'NEW', 'POPULAR', 'HOT', 'TRENDING'];
    String selectedTag = currentTag.isEmpty ? '' : currentTag.toUpperCase();
    int? durationDays = selectedTag == 'NEW' ? 7 : null;

    final result = await showDialog<({String? tag, int? tagExpiresAt})>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Tag / Badge — ${entry.art.name}'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...options.map((opt) {
                  final isNone = opt.startsWith('None');
                  final val = isNone ? '' : opt;
                  final isSelected = val == selectedTag;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      isSelected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: isSelected
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                    title: Text(
                      opt,
                      style: TextStyle(
                        fontWeight:
                            isSelected ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                    onTap: () {
                      setDialogState(() {
                        selectedTag = val;
                        durationDays = val == 'NEW' ? 7 : null;
                      });
                    },
                  );
                }),
                if (selectedTag.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    key: ValueKey('dialog_tag_duration_$selectedTag'),
                    initialValue: durationDays,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Tag Expiration',
                      prefixIcon: Icon(Icons.timer_outlined),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem<int?>(
                        value: 7,
                        child: Text('7 days (Recommended for NEW)'),
                      ),
                      DropdownMenuItem<int?>(
                        value: 14,
                        child: Text('14 days'),
                      ),
                      DropdownMenuItem<int?>(
                        value: 30,
                        child: Text('30 days'),
                      ),
                      DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Never expire (Always shown)'),
                      ),
                    ],
                    onChanged: (v) => setDialogState(() => durationDays = v),
                  ),
                ],
                if (entry.tagExpiresAt != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Current expiry: ${DateTime.fromMillisecondsSinceEpoch(entry.tagExpiresAt!).toLocal().toString().split('.').first}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final newTag = selectedTag.isEmpty ? null : selectedTag;
                final newExpiresAt = (newTag == null || durationDays == null)
                    ? null
                    : DateTime.now()
                        .add(Duration(days: durationDays!))
                        .millisecondsSinceEpoch;
                Navigator.pop(
                  context,
                  (tag: newTag, tagExpiresAt: newExpiresAt),
                );
              },
              child: const Text('Save'),
            ),
          ],
        ),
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
            diamondCost: o?.diamondCost,
            category: o?.category,
            sortOrder: o?.sortOrder,
            tag: result.tag,
            tagExpiresAt: result.tagExpiresAt,
          ),
        );
      }
      return catalog.updateRemote(_flavorId, entry.art.id, {
        'tag': result.tag,
        'tagExpiresAt': result.tagExpiresAt,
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
            tag: o?.tag,
            tagExpiresAt: o?.tagExpiresAt,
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
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 768;

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: theme.colorScheme.error.withValues(alpha: 0.3),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer.withValues(alpha: 0.4),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.cloud_off_rounded,
                        size: 40, color: theme.colorScheme.error),
                  ),
                  const SizedBox(height: 16),
                  Text('Failed to load catalog',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text('$_error',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () {
                      setState(() => _error = null);
                      _load();
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry Connection'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final entries = _entries;
    if (entries == null) {
      return const Center(child: CircularProgressIndicator());
    }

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
        // Header & Quick Controls
        _buildHeader(context, flavor, entries, visible, isMobile),

        if (_busy) ...[
          const SizedBox(height: 4),
          const LinearProgressIndicator(minHeight: 2),
        ],

        // Batch Action Strip (when Batch Mode is on)
        if (_batchMode && !_reorderMode)
          _buildBatchBar(context, visible, isMobile),

        // Main Catalog Content
        if (entries.isEmpty)
          Expanded(child: _buildEmptyCatalogView(context))
        else if (_reorderMode)
          Expanded(child: _buildReorderView(context, entries, flavor.gemStyle, isMobile))
        else if (visible.isEmpty)
          Expanded(child: _buildNoMatchesView(context, entries.length))
        else if (_isGridView)
          Expanded(
            child: GridView.builder(
              cacheExtent: 800,
              padding: EdgeInsets.all(isMobile ? 12 : 20),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: isMobile ? 190 : 250,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: isMobile ? 0.67 : 0.73,
              ),
              itemCount: visible.length,
              itemBuilder: (context, i) =>
                  _buildGridCard(context, visible[i], flavor.gemStyle, isMobile),
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              cacheExtent: 800,
              padding: EdgeInsets.all(isMobile ? 12 : 20),
              itemCount: visible.length,
              itemBuilder: (context, i) =>
                  _buildRow(context, visible[i], flavor.gemStyle, isMobile),
            ),
          ),
      ],
    );
  }

  Widget _buildHeader(
    BuildContext context,
    dynamic flavor,
    List<CatalogEntry> entries,
    List<CatalogEntry> visible,
    bool isMobile,
  ) {
    final theme = Theme.of(context);
    final categories = {'All', ...entries.map((e) => e.category)}.toList();
    final statuses = [
      'All',
      'Bundled',
      'Remote',
      'Drafts',
      'Hidden',
      'Premium',
      'Free',
    ];
    final hasActiveFilters = _searchQuery.isNotEmpty ||
        _categoryFilter != 'All' ||
        _statusFilter != 'All';

    return Container(
      padding: EdgeInsets.fromLTRB(
        isMobile ? 12 : 24,
        isMobile ? 12 : 20,
        isMobile ? 12 : 24,
        8,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Title + Primary Actions Row (Responsive Wrap)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              // Title block with Icon, Name, and Item Count Badge
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: (flavor.gemStyle ? Colors.amber : theme.colorScheme.primary)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      flavor.gemStyle
                          ? Icons.diamond_rounded
                          : Icons.grid_view_rounded,
                      color: flavor.gemStyle
                          ? Colors.amber.shade700
                          : theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            flavor.displayName,
                            style: isMobile
                                ? theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold)
                                : theme.textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer
                                  .withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: theme.colorScheme.primary
                                    .withValues(alpha: 0.25),
                              ),
                            ),
                            child: Text(
                              '${entries.length} items',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'Catalog & Overrides',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (_reorderMode) ...[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.icon(
                      onPressed: _orderDirty ? _saveOrder : null,
                      icon: const Icon(Icons.save_rounded, size: 16),
                      label: const Text('Save Order'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _reorderMode = false;
                          _orderDirty = false;
                        });
                        _load();
                      },
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ] else ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Main View Switcher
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
                    // Batch Toggle Button
                    IconButton.filledTonal(
                      tooltip: _batchMode ? 'Exit Batch Mode' : 'Batch Select',
                      style: IconButton.styleFrom(
                        backgroundColor: _batchMode
                            ? theme.colorScheme.primaryContainer
                            : null,
                      ),
                      icon: Icon(
                        _batchMode
                            ? Icons.check_box_rounded
                            : Icons.checklist_rounded,
                        color: _batchMode ? theme.colorScheme.primary : null,
                        size: 18,
                      ),
                      onPressed: () => setState(() => _batchMode = !_batchMode),
                    ),
                    if (!isMobile) ...[
                      FilterChip(
                        avatar: Icon(
                          Icons.workspace_premium_rounded,
                          size: 16,
                          color:
                              _globalPremiumEnabled ? Colors.amber : Colors.grey,
                        ),
                        label: Text(
                          _globalPremiumEnabled
                              ? 'Global Premium: ON'
                              : 'Global Premium: OFF',
                          style: TextStyle(
                            fontSize: 12,
                            color: _globalPremiumEnabled
                                ? Colors.amber.shade800
                                : null,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        selected: _globalPremiumEnabled,
                        onSelected: (val) => _toggleGlobalPremium(val),
                      ),
                      OutlinedButton.icon(
                        onPressed: entries.isEmpty
                            ? null
                            : () => setState(() => _reorderMode = true),
                        icon: const Icon(Icons.swap_vert_rounded, size: 16),
                        label: const Text('Reorder'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _uploadJson,
                        icon: const Icon(Icons.upload_file_rounded, size: 16),
                        label: const Text('Upload JSON'),
                      ),
                      FilledButton.icon(
                        onPressed: _publishCatalogVersion,
                        icon: const Icon(Icons.rocket_launch_rounded, size: 16),
                        label: const Text('Publish Live'),
                      ),
                      IconButton(
                        tooltip: 'Reload catalog',
                        onPressed: () => _load(forceRefresh: true),
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ] else ...[
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: _publishCatalogVersion,
                        icon: const Icon(Icons.rocket_launch_rounded, size: 14),
                        label:
                            const Text('Publish', style: TextStyle(fontSize: 12)),
                      ),
                      PopupMenuButton<int>(
                        tooltip: 'More actions',
                        icon: const Icon(Icons.more_vert_rounded),
                        itemBuilder: (context) => [
                          CheckedPopupMenuItem<int>(
                            value: 1,
                            checked: _globalPremiumEnabled,
                            child: const Text('Global Premium'),
                          ),
                          const PopupMenuItem<int>(
                            value: 2,
                            child: Row(
                              children: [
                                Icon(Icons.swap_vert_rounded, size: 18),
                                SizedBox(width: 8),
                                Text('Reorder Catalog'),
                              ],
                            ),
                          ),
                          const PopupMenuItem<int>(
                            value: 3,
                            child: Row(
                              children: [
                                Icon(Icons.upload_file_rounded, size: 18),
                                SizedBox(width: 8),
                                Text('Upload JSON Artworks'),
                              ],
                            ),
                          ),
                          const PopupMenuItem<int>(
                            value: 4,
                            child: Row(
                              children: [
                                Icon(Icons.refresh_rounded, size: 18),
                                SizedBox(width: 8),
                                Text('Refresh Catalog'),
                              ],
                            ),
                          ),
                        ],
                        onSelected: (val) {
                          switch (val) {
                            case 1:
                              _toggleGlobalPremium(!_globalPremiumEnabled);
                              break;
                            case 2:
                              if (entries.isNotEmpty) {
                                setState(() => _reorderMode = true);
                              }
                              break;
                            case 3:
                              _uploadJson();
                              break;
                            case 4:
                              _load(forceRefresh: true);
                              break;
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),

          // Search & Filter Bar (hidden in Reorder Mode)
          if (!_reorderMode) ...[
            const SizedBox(height: 12),
            // Integrated Search Bar
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search artworks by name, ID, or category...',
                hintStyle: TextStyle(
                  fontSize: 13,
                  color: theme.colorScheme.outline,
                ),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchDebounce?.cancel();
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                isDense: true,
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.35),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
              ),
              onChanged: _onSearchChanged,
            ),
            const SizedBox(height: 8),

            // Horizontal Filter Strip (Categories & Statuses)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // Category Dropdown Filter Chip
                  PopupMenuButton<String>(
                    tooltip: 'Filter Category',
                    initialValue: _categoryFilter,
                    onSelected: (cat) => setState(() => _categoryFilter = cat),
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: _categoryFilter != 'All'
                            ? theme.colorScheme.primaryContainer
                            : theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _categoryFilter != 'All'
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outlineVariant
                                  .withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.category_rounded,
                            size: 14,
                            color: _categoryFilter != 'All'
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outline,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Category: $_categoryFilter',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: _categoryFilter != 'All'
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: _categoryFilter != 'All'
                                  ? theme.colorScheme.primary
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_drop_down_rounded, size: 16),
                        ],
                      ),
                    ),
                    itemBuilder: (context) => [
                      for (final c in categories)
                        PopupMenuItem(
                          value: c,
                          child: Text(c, style: const TextStyle(fontSize: 13)),
                        ),
                    ],
                  ),
                  const SizedBox(width: 8),

                  // Divider dot
                  Text('•',
                      style: TextStyle(
                          color: theme.colorScheme.outlineVariant, fontSize: 16)),
                  const SizedBox(width: 8),

                  // Status Chips
                  for (final st in statuses) ...[
                    Padding(
                      padding: const EdgeInsets.only(right: 6.0),
                      child: FilterChip(
                        avatar: _statusIcon(st),
                        label: Text(st, style: const TextStyle(fontSize: 12)),
                        selected: _statusFilter == st,
                        onSelected: (selected) {
                          if (selected) setState(() => _statusFilter = st);
                        },
                      ),
                    ),
                  ],

                  // Clear All Filters shortcut when filtered
                  if (hasActiveFilters) ...[
                    const SizedBox(width: 4),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: _clearFilters,
                      icon: const Icon(Icons.filter_alt_off_rounded, size: 14),
                      label: const Text('Clear Filters',
                          style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ],
              ),
            ),

            if (hasActiveFilters) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Showing ${visible.length} of ${entries.length} artworks',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget? _statusIcon(String status) {
    switch (status) {
      case 'Bundled':
        return const Icon(Icons.inventory_2_outlined, size: 14);
      case 'Remote':
        return const Icon(Icons.cloud_outlined, size: 14);
      case 'Drafts':
        return const Icon(Icons.edit_note_rounded, size: 14);
      case 'Hidden':
        return const Icon(Icons.visibility_off_outlined, size: 14);
      case 'Premium':
        return const Icon(Icons.workspace_premium_rounded,
            size: 14, color: Colors.amber);
      case 'Free':
        return const Icon(Icons.lock_open_rounded, size: 14);
      default:
        return null;
    }
  }

  Widget _buildBatchBar(
    BuildContext context,
    List<CatalogEntry> visible,
    bool isMobile,
  ) {
    final theme = Theme.of(context);
    final allSelected =
        _selectedArtIds.length == visible.length && visible.isNotEmpty;

    return Container(
      margin: EdgeInsets.symmetric(
        horizontal: isMobile ? 12 : 24,
        vertical: 8,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.3),
        ),
      ),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Checkbox(
                          value: allSelected,
                          onChanged: _busy
                              ? null
                              : (val) {
                                  setState(() {
                                    if (allSelected) {
                                      _selectedArtIds.clear();
                                    } else {
                                      _selectedArtIds
                                        ..clear()
                                        ..addAll(visible.map((e) => e.art.id));
                                    }
                                  });
                                },
                        ),
                        Text(
                          _selectedArtIds.isEmpty
                              ? 'Select items'
                              : '${_selectedArtIds.length} Selected',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => setState(() {
                        _selectedArtIds.clear();
                        _batchMode = false;
                      }),
                      child: const Text('Done', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        icon: const Icon(Icons.visibility_off_rounded, size: 14),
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
                        icon: const Icon(Icons.visibility_rounded, size: 14),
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
                        label:
                            const Text('Premium', style: TextStyle(fontSize: 11)),
                        onPressed: _selectedArtIds.isEmpty || _busy
                            ? null
                            : () => _bulkSetPremium(true),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        icon: const Icon(Icons.copy_all_rounded,
                            size: 14, color: Colors.teal),
                        label: const Text('Copy to App',
                            style: TextStyle(fontSize: 11)),
                        onPressed: _selectedArtIds.isEmpty || _busy
                            ? null
                            : _bulkCopyToOtherApps,
                      ),
                      const SizedBox(width: 6),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.colorScheme.error,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        icon: const Icon(Icons.delete_outline_rounded, size: 14),
                        label:
                            const Text('Delete', style: TextStyle(fontSize: 11)),
                        onPressed: _selectedArtIds.isEmpty || _busy
                            ? null
                            : _bulkDelete,
                      ),
                    ],
                  ),
                ),
              ],
            )
          : Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: allSelected,
                      onChanged: _busy
                          ? null
                          : (val) {
                              setState(() {
                                if (allSelected) {
                                  _selectedArtIds.clear();
                                } else {
                                  _selectedArtIds
                                    ..clear()
                                    ..addAll(visible.map((e) => e.art.id));
                                }
                              });
                            },
                    ),
                    Text(
                      _selectedArtIds.isEmpty
                          ? 'Select items using checkboxes'
                          : '${_selectedArtIds.length} of ${visible.length} Selected',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.visibility_off_rounded, size: 16),
                      label: const Text('Bulk Hide'),
                      onPressed: _selectedArtIds.isEmpty || _busy
                          ? null
                          : () => _bulkHide(true),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.visibility_rounded, size: 16),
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
                    OutlinedButton.icon(
                      icon: const Icon(Icons.category_rounded, size: 16),
                      label: const Text('Change Category'),
                      onPressed: _selectedArtIds.isEmpty || _busy
                          ? null
                          : _bulkSetCategory,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.copy_all_rounded,
                          size: 16, color: Colors.teal),
                      label: const Text('Copy to Other App'),
                      onPressed: _selectedArtIds.isEmpty || _busy
                          ? null
                          : _bulkCopyToOtherApps,
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.colorScheme.error,
                      ),
                      icon:
                          const Icon(Icons.delete_outline_rounded, size: 16),
                      label: const Text('Delete'),
                      onPressed: _selectedArtIds.isEmpty || _busy
                          ? null
                          : _bulkDelete,
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _selectedArtIds.clear();
                        _batchMode = false;
                      }),
                      child: const Text('Exit Batch'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _buildEmptyCatalogView(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(32.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer
                        .withValues(alpha: 0.4),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.collections_bookmark_outlined,
                      size: 48, color: theme.colorScheme.primary),
                ),
                const SizedBox(height: 16),
                Text(
                  'No Artworks in Catalog Yet',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Run tool/seed_firestore.py to seed the catalog from local assets,\n'
                  'or publish new artworks via the Creator Studio.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _uploadJson,
                      icon: const Icon(Icons.upload_file_rounded),
                      label: const Text('Upload JSON Artwork'),
                    ),
                    FilledButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Reload Catalog'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNoMatchesView(BuildContext context, int totalCount) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.search_off_rounded,
                  size: 44, color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 16),
            Text(
              'No Artworks Found',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'No items match the current search query or active filter settings ($totalCount total in catalog).',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: _clearFilters,
              icon: const Icon(Icons.filter_alt_off_rounded),
              label: const Text('Clear All Filters'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReorderView(
    BuildContext context,
    List<CatalogEntry> entries,
    bool gemStyle,
    bool isMobile,
  ) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: EdgeInsets.fromLTRB(
            isMobile ? 12 : 24,
            8,
            isMobile ? 12 : 24,
            4,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: theme.colorScheme.secondary.withValues(alpha: 0.2),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.swap_vert_rounded,
                  size: 18, color: theme.colorScheme.secondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Drag items into the exact display order for mobile client apps, then tap "Save Order".',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            cacheExtent: 800,
            padding: EdgeInsets.all(isMobile ? 12 : 20),
            itemCount: entries.length,
            onReorder: (oldIndex, newIndex) {
              setState(() {
                if (newIndex > oldIndex) newIndex--;
                final moved = entries.removeAt(oldIndex);
                entries.insert(newIndex, moved);
                _orderDirty = true;
              });
            },
            itemBuilder: (context, i) {
              final art = entries[i].art;
              return RepaintBoundary(
                key: ValueKey(art.id),
                child: Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color:
                          theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                  child: ListTile(
                    leading: Container(
                      width: 48,
                      height: 48,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant
                              .withValues(alpha: 0.3),
                        ),
                      ),
                      child: Center(
                        child: ArtPreview(
                          art: art,
                          gemStyle: gemStyle,
                          size: 42,
                        ),
                      ),
                    ),
                    title: Text(
                      art.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${art.id} • ${entries[i].category} • ${art.gridWidth}×${art.gridHeight}',
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.outline,
                      ),
                    ),
                    trailing: const Icon(Icons.drag_handle_rounded),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildGridCard(
    BuildContext context,
    CatalogEntry entry,
    bool gemStyle,
    bool isMobile,
  ) {
    final art = entry.art;
    final completions = _stats[art.id] ?? 0;
    final isDraft = !entry.isBundled && !entry.remote!.visible;
    final isSelected = _selectedArtIds.contains(art.id);
    final theme = Theme.of(context);

    return RepaintBoundary(
      key: ValueKey(art.id),
      child: Card(
        clipBehavior: Clip.antiAlias,
      elevation: isSelected ? 2 : 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isSelected
              ? theme.colorScheme.primary
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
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
            // Top Badge Header inside Card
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
                  _Badge(
                    label: entry.isBundled ? 'BUNDLED' : 'REMOTE',
                    color: entry.isBundled ? Colors.blue.shade700 : Colors.teal.shade700,
                  ),
                  const Spacer(),
                  if (entry.isPremium) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.diamond_rounded,
                              size: 11, color: Colors.amber),
                          const SizedBox(width: 2),
                          Text(
                            '${art.unlockDiamondCost}',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: Colors.amber.shade900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (entry.tag != null && entry.tag!.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: entry.activeTag == null
                          ? 'Tag expired'
                          : (entry.tagExpiresAt != null
                              ? 'Expires ${DateTime.fromMillisecondsSinceEpoch(entry.tagExpiresAt!).toLocal().toString().split(' ').first}'
                              : 'Never expires'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: (entry.activeTag == null ? Colors.grey : Colors.blue)
                              .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          entry.activeTag == null
                              ? '${entry.tag!.toUpperCase()} (exp)'
                              : entry.tag!.toUpperCase(),
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: entry.activeTag == null
                                ? Colors.grey.shade600
                                : Colors.blue.shade700,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (entry.hidden || isDraft) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: isDraft
                          ? 'Draft (not published)'
                          : 'Hidden from client apps',
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: isDraft
                              ? Colors.deepPurple.withValues(alpha: 0.12)
                              : Colors.red.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          isDraft ? 'DRAFT' : 'HIDDEN',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: isDraft
                                ? Colors.deepPurple.shade700
                                : Colors.red.shade700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Canvas Inset Preview Area
            Expanded(
              child: Center(
                child: Container(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 8.0, vertical: 2.0),
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant
                          .withValues(alpha: 0.25),
                    ),
                  ),
                  child: Center(
                    child: ArtPreview(
                      art: art,
                      gemStyle: gemStyle,
                      size: isMobile ? 84 : 96,
                    ),
                  ),
                ),
              ),
            ),

            // Artwork Name & Metadata
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    art.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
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
                      const SizedBox(width: 4),
                      Text('•',
                          style: TextStyle(
                              color: theme.colorScheme.outlineVariant,
                              fontSize: 10)),
                      const SizedBox(width: 4),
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '✓$completions',
                            style: TextStyle(
                              fontSize: 9,
                              color: Colors.green.shade800,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),

            // Card Bottom Action Bar
            Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.35),
                border: Border(
                  top: BorderSide(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.3),
                  ),
                ),
              ),
              child: isMobile
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          constraints:
                              const BoxConstraints(minWidth: 28, minHeight: 28),
                          tooltip: 'Edit details & palette',
                          icon: const Icon(Icons.edit_rounded, size: 16),
                          onPressed: () => _openEditor(entry, gemStyle),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          constraints:
                              const BoxConstraints(minWidth: 28, minHeight: 28),
                          tooltip: entry.hidden || isDraft
                              ? 'Show in App'
                              : 'Hide from App',
                          icon: Icon(
                            entry.hidden || isDraft
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                            size: 16,
                            color: entry.hidden || isDraft ? Colors.grey : null,
                          ),
                          onPressed: () => _toggleHidden(entry),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          constraints:
                              const BoxConstraints(minWidth: 28, minHeight: 28),
                          tooltip:
                              entry.isPremium ? 'Make Free' : 'Make Premium',
                          icon: Icon(
                            Icons.workspace_premium_rounded,
                            size: 16,
                            color: entry.isPremium ? Colors.amber : null,
                          ),
                          onPressed: () => _togglePremium(entry),
                        ),
                        PopupMenuButton<int>(
                          padding: EdgeInsets.zero,
                          iconSize: 16,
                          tooltip: 'More options',
                          icon: const Icon(Icons.more_horiz_rounded),
                          itemBuilder: (context) => [
                            PopupMenuItem(
                              onTap: () => _editDiamondCost(entry),
                              child: Row(
                                children: [
                                  const Icon(Icons.diamond_rounded,
                                      size: 16, color: Colors.amber),
                                  const SizedBox(width: 8),
                                  Text('Cost (${art.unlockDiamondCost} 💎)'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              onTap: () => _editCategory(entry),
                              child: const Row(
                                children: [
                                  Icon(Icons.category_rounded, size: 16),
                                  SizedBox(width: 8),
                                  Text('Edit Category'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              onTap: () => _editTag(entry),
                              child: Row(
                                children: [
                                  const Icon(Icons.label_rounded, size: 16, color: Colors.blueAccent),
                                  const SizedBox(width: 8),
                                  Text(entry.tag != null ? 'Tag: ${entry.tag}' : 'Set Tag (NEW/HOT)'),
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
                                      size: 16,
                                      color: art.availableUntil != null
                                          ? Colors.deepOrange
                                          : null,
                                    ),
                                    const SizedBox(width: 8),
                                    const Text('Availability Window'),
                                  ],
                                ),
                              ),
                            PopupMenuItem(
                              onTap: () => _copyArtwork(entry),
                              child: const Row(
                                children: [
                                  Icon(Icons.copy_all_rounded,
                                      size: 16, color: Colors.teal),
                                  SizedBox(width: 8),
                                  Text('Copy to Other App...'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              onTap: () => _deleteArtwork(entry),
                              child: const Row(
                                children: [
                                  Icon(Icons.delete_outline_rounded,
                                      size: 16, color: Colors.red),
                                  SizedBox(width: 8),
                                  Text('Delete Artwork',
                                      style: TextStyle(color: Colors.red)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          constraints:
                              const BoxConstraints(minWidth: 32, minHeight: 32),
                          tooltip: 'Edit details & palette',
                          icon: const Icon(Icons.edit_rounded, size: 16),
                          onPressed: () => _openEditor(entry, gemStyle),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          constraints:
                              const BoxConstraints(minWidth: 32, minHeight: 32),
                          tooltip: entry.hidden || isDraft
                              ? 'Show in App'
                              : 'Hide from App',
                          icon: Icon(
                            entry.hidden || isDraft
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                            size: 16,
                            color: entry.hidden || isDraft ? Colors.grey : null,
                          ),
                          onPressed: () => _toggleHidden(entry),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          constraints:
                              const BoxConstraints(minWidth: 32, minHeight: 32),
                          tooltip:
                              entry.isPremium ? 'Make Free' : 'Make Premium',
                          icon: Icon(
                            Icons.workspace_premium_rounded,
                            size: 16,
                            color: entry.isPremium ? Colors.amber : null,
                          ),
                          onPressed: () => _togglePremium(entry),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          constraints:
                              const BoxConstraints(minWidth: 32, minHeight: 32),
                          tooltip: 'Diamond Cost (${art.unlockDiamondCost} 💎)',
                          icon: const Icon(Icons.diamond_rounded,
                              size: 16, color: Colors.amber),
                          onPressed: () => _editDiamondCost(entry),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          constraints:
                              const BoxConstraints(minWidth: 32, minHeight: 32),
                          tooltip: 'Delete artwork',
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 16, color: Colors.red),
                          onPressed: () => _deleteArtwork(entry),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    CatalogEntry entry,
    bool gemStyle,
    bool isMobile,
  ) {
    final art = entry.art;
    final completions = _stats[art.id] ?? 0;
    final isDraft = !entry.isBundled && !entry.remote!.visible;
    final isSelected = _selectedArtIds.contains(art.id);
    final theme = Theme.of(context);

    final actionButtons = [
      IconButton(
        tooltip: entry.isBundled
            ? 'Edit palette (saves as remote copy)'
            : 'Edit palette & details',
        icon: const Icon(Icons.edit_rounded, size: 18),
        onPressed: () => _openEditor(entry, gemStyle),
      ),
      IconButton(
        tooltip: entry.hidden || isDraft
            ? 'Publish / show in app'
            : 'Hide from app',
        icon: Icon(
          entry.hidden || isDraft
              ? Icons.visibility_off_rounded
              : Icons.visibility_rounded,
          size: 18,
          color: entry.hidden || isDraft ? Colors.grey : null,
        ),
        onPressed: () => _toggleHidden(entry),
      ),
      IconButton(
        tooltip: entry.isPremium ? 'Make free' : 'Make premium',
        icon: Icon(
          Icons.workspace_premium_rounded,
          size: 18,
          color: entry.isPremium ? Colors.amber : null,
        ),
        onPressed: () => _togglePremium(entry),
      ),
      IconButton(
        tooltip: 'Edit diamond cost (${art.unlockDiamondCost} 💎)',
        icon: const Icon(Icons.diamond_rounded, size: 18, color: Colors.amber),
        onPressed: () => _editDiamondCost(entry),
      ),
      IconButton(
        tooltip: 'Edit category',
        icon: const Icon(Icons.category_rounded, size: 18),
        onPressed: () => _editCategory(entry),
      ),
      if (!entry.isBundled)
        IconButton(
          tooltip: 'Availability window (seasonal / limited)',
          icon: Icon(
            Icons.event_rounded,
            size: 18,
            color: art.availableUntil != null ? Colors.deepOrange : null,
          ),
          onPressed: () => _editAvailability(entry),
        ),
      IconButton(
        tooltip: 'Delete artwork',
        icon: const Icon(Icons.delete_outline_rounded,
            size: 18, color: Colors.red),
        onPressed: () => _deleteArtwork(entry),
      ),
    ];

    final previewThumbnail = Tooltip(
      message: 'Tap to enlarge artwork',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => ArtworkPreviewDialog.show(
          context,
          art: art,
          gemStyle: gemStyle,
          subtitle:
              '${entry.isBundled ? "Bundled Catalog" : "Remote Catalog"} • ${entry.category}',
        ),
        child: Container(
          width: isMobile ? 48 : 56,
          height: isMobile ? 48 : 56,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Center(
            child: ArtPreview(
              art: art,
              gemStyle: gemStyle,
              size: isMobile ? 40 : 48,
            ),
          ),
        ),
      ),
    );

    return RepaintBoundary(
      key: ValueKey(art.id),
      child: Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected
              ? theme.colorScheme.primary
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
          width: isSelected ? 2 : 1,
        ),
      ),
      color: isSelected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
          : null,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 10 : 14,
          vertical: isMobile ? 8 : 10,
        ),
        child: Row(
          children: [
            if (_batchMode) ...[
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
              const SizedBox(width: 4),
            ],
            previewThumbnail,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        art.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      _Badge(
                        label: entry.isBundled ? 'BUNDLED' : 'REMOTE',
                        color: entry.isBundled ? Colors.blue.shade700 : Colors.teal.shade700,
                      ),
                      if (isDraft)
                        const _Badge(label: 'DRAFT', color: Colors.deepPurple)
                      else if (entry.hidden)
                        const _Badge(label: 'HIDDEN', color: Colors.red),
                      if (entry.isPremium)
                        _Badge(
                          label: 'PREMIUM (${art.unlockDiamondCost} 💎)',
                          color: Colors.amber.shade800,
                        ),
                      if (art.availableUntil != null)
                        _Badge(
                          label:
                              'UNTIL ${art.availableUntil!.toString().split(' ').first}',
                          color: Colors.deepOrange,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        art.id,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                      Text('•',
                          style: TextStyle(
                              color: theme.colorScheme.outlineVariant,
                              fontSize: 10)),
                      Text(
                        entry.category,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      Text('•',
                          style: TextStyle(
                              color: theme.colorScheme.outlineVariant,
                              fontSize: 10)),
                      Text(
                        '${art.gridWidth}×${art.gridHeight}',
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                      Text('•',
                          style: TextStyle(
                              color: theme.colorScheme.outlineVariant,
                              fontSize: 10)),
                      Text(
                        '${art.colorCount} colors',
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                      Text('•',
                          style: TextStyle(
                              color: theme.colorScheme.outlineVariant,
                              fontSize: 10)),
                      Text(
                        'Diff ${art.difficulty}',
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                      if (completions > 0) ...[
                        Text('•',
                            style: TextStyle(
                                color: theme.colorScheme.outlineVariant,
                                fontSize: 10)),
                        Text(
                          '$completions completed',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.green.shade700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (isMobile)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Edit Palette',
                    icon: const Icon(Icons.edit_rounded, size: 20),
                    onPressed: () => _openEditor(entry, gemStyle),
                  ),
                  PopupMenuButton<int>(
                    icon: const Icon(Icons.more_vert_rounded),
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        onTap: () => _openEditor(entry, gemStyle),
                        child: Row(
                          children: [
                            const Icon(Icons.edit_rounded, size: 18),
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
                            Icon(
                              entry.hidden || isDraft
                                  ? Icons.visibility_off_rounded
                                  : Icons.visibility_rounded,
                              size: 18,
                            ),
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
                              size: 18,
                              color: entry.isPremium ? Colors.amber : null,
                            ),
                            const SizedBox(width: 8),
                            Text(entry.isPremium
                                ? 'Make Free'
                                : 'Make Premium'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        onTap: () => _editDiamondCost(entry),
                        child: Row(
                          children: [
                            const Icon(Icons.diamond_rounded,
                                size: 18, color: Colors.amber),
                            const SizedBox(width: 8),
                            Text('Cost (${art.unlockDiamondCost} 💎)'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        onTap: () => _editCategory(entry),
                        child: const Row(
                          children: [
                            Icon(Icons.category_rounded, size: 18),
                            SizedBox(width: 8),
                            Text('Edit Category'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        onTap: () => _editTag(entry),
                        child: Row(
                          children: [
                            const Icon(Icons.label_rounded, size: 18, color: Colors.blueAccent),
                            const SizedBox(width: 8),
                            Text(entry.tag != null ? 'Tag: ${entry.tag}' : 'Set Tag (NEW/HOT)'),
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
                                size: 18,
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
                        onTap: () => _copyArtwork(entry),
                        child: const Row(
                          children: [
                            Icon(Icons.copy_all_rounded,
                                size: 18, color: Colors.teal),
                            SizedBox(width: 8),
                            Text('Copy to Other App...'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        onTap: () => _deleteArtwork(entry),
                        child: const Row(
                          children: [
                            Icon(Icons.delete_outline_rounded,
                                size: 18, color: Colors.red),
                            SizedBox(width: 8),
                            Text('Delete', style: TextStyle(color: Colors.red)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              )
            else
              Row(
                mainAxisSize: MainAxisSize.min,
                children: actionButtons,
              ),
          ],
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
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: color.withValues(alpha: 0.25),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          color: color,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}
