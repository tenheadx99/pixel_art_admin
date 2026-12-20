import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../core/schema/firestore_paths.dart';

class _ChromaAdminItem {
  const _ChromaAdminItem({
    required this.id,
    required this.title,
    required this.category,
    required this.regionCount,
    required this.paletteCount,
    required this.isRemote,
    required this.visible,
    required this.isPremium,
  });

  final String id;
  final String title;
  final String category;
  final int regionCount;
  final int paletteCount;
  final bool isRemote;
  final bool visible;
  final bool isPremium;

  String get difficultyLabel {
    if (regionCount >= 50) return 'Master';
    if (regionCount >= 30) return 'Artisan';
    return 'Starter';
  }
}

/// Replaces the pixel-grid ArtworkListScreen when `chroma_number` flavor is active.
/// Shows remote vector JSON artworks (`pixel_art/chroma_number/artworks`) and
/// built-in artwork overrides (`pixel_art/chroma_number/bundled_index` + `overrides`).
class ChromaArtworksScreen extends StatefulWidget {
  const ChromaArtworksScreen({super.key, this.onOpenUpload});

  final VoidCallback? onOpenUpload;

  @override
  State<ChromaArtworksScreen> createState() => _ChromaArtworksScreenState();
}

class _ChromaArtworksScreenState extends State<ChromaArtworksScreen> {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final TextEditingController _searchController = TextEditingController();
  bool _loading = true;
  String? _error;
  List<_ChromaAdminItem> _items = [];
  String _filter = 'All'; // All, Remote, Bundled

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _db.collection(FirestorePaths.artworksCol('chroma_number')).get(),
        _db.collection(FirestorePaths.bundledIndexCol('chroma_number')).get(),
        _db.collection(FirestorePaths.overridesCol('chroma_number')).get(),
      ]);

      final remoteSnap = results[0];
      final bundledSnap = results[1];
      final overridesSnap = results[2];

      final overrides = <String, Map<String, dynamic>>{
        for (final doc in overridesSnap.docs) doc.id: doc.data(),
      };

      final items = <_ChromaAdminItem>[];

      for (final doc in remoteSnap.docs) {
        final d = doc.data();
        final palette = d['palette'];
        final regions = d['regions'];
        items.add(
          _ChromaAdminItem(
            id: doc.id,
            title: (d['title'] as String?) ?? doc.id,
            category: (d['category'] as String?) ?? 'Mandala',
            regionCount: regions is List ? regions.length : 0,
            paletteCount: palette is List ? palette.length : 0,
            isRemote: true,
            visible: (d['visible'] as bool?) ?? true,
            isPremium: (d['isPremium'] as bool?) ?? false,
          ),
        );
      }

      for (final doc in bundledSnap.docs) {
        final d = doc.data();
        final ov = overrides[doc.id];
        items.add(
          _ChromaAdminItem(
            id: doc.id,
            title: (d['title'] as String?) ?? (d['name'] as String?) ?? doc.id,
            category: (ov?['category'] as String?) ??
                (d['category'] as String?) ??
                'Mandala',
            regionCount: (d['regionCount'] as num?)?.toInt() ?? 0,
            paletteCount: (d['paletteCount'] as num?)?.toInt() ?? 0,
            isRemote: false,
            visible: !((ov?['hidden'] as bool?) ?? false),
            isPremium: (ov?['isPremium'] as bool?) ??
                (d['isPremium'] as bool?) ??
                false,
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to load Chroma Number artworks: $e';
        _loading = false;
      });
    }
  }

  Future<void> _toggleVisible(_ChromaAdminItem item, bool value) async {
    try {
      final batch = _db.batch();
      if (item.isRemote) {
        batch.set(
          _db.collection(FirestorePaths.artworksCol('chroma_number')).doc(item.id),
          {'visible': value, 'updatedAt': FieldValue.serverTimestamp()},
          SetOptions(merge: true),
        );
      } else {
        batch.set(
          _db.collection(FirestorePaths.overridesCol('chroma_number')).doc(item.id),
          {'hidden': !value},
          SetOptions(merge: true),
        );
      }
      batch.set(
        _db.doc(FirestorePaths.flavorDoc('chroma_number')),
        {
          FlavorDocFields.catalogVersion: FieldValue.increment(1),
          FlavorDocFields.updatedAt: FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      await batch.commit();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Update failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _togglePremium(_ChromaAdminItem item, bool value) async {
    try {
      final batch = _db.batch();
      if (item.isRemote) {
        batch.set(
          _db.collection(FirestorePaths.artworksCol('chroma_number')).doc(item.id),
          {'isPremium': value, 'updatedAt': FieldValue.serverTimestamp()},
          SetOptions(merge: true),
        );
      } else {
        batch.set(
          _db.collection(FirestorePaths.overridesCol('chroma_number')).doc(item.id),
          {'isPremium': value},
          SetOptions(merge: true),
        );
      }
      batch.set(
        _db.doc(FirestorePaths.flavorDoc('chroma_number')),
        {
          FlavorDocFields.catalogVersion: FieldValue.increment(1),
          FlavorDocFields.updatedAt: FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      await batch.commit();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Update failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _deleteRemote(_ChromaAdminItem item) async {
    if (!item.isRemote) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Remote Artwork?'),
        content: Text('Remove "${item.title}" (${item.id}) from Firestore?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _db
          .collection(FirestorePaths.artworksCol('chroma_number'))
          .doc(item.id)
          .delete();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Delete failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _searchController.text.trim().toLowerCase();

    final filtered = _items.where((item) {
      if (_filter == 'Remote' && !item.isRemote) return false;
      if (_filter == 'Bundled' && item.isRemote) return false;
      if (query.isNotEmpty &&
          !item.title.toLowerCase().contains(query) &&
          !item.id.toLowerCase().contains(query)) {
        return false;
      }
      return true;
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Chroma Number Vector Artworks',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '${_items.where((e) => e.isRemote).length} remote JSON · '
                    '${_items.where((e) => !e.isRemote).length} built-in indexed',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Refresh'),
                  ),
                  if (widget.onOpenUpload != null) ...[
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: widget.onOpenUpload,
                      icon: const Icon(Icons.upload_file_rounded, size: 18),
                      label: const Text('Upload Vector JSON'),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: 'Search by title or id...',
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'All', label: Text('All')),
                  ButtonSegment(value: 'Remote', label: Text('Remote')),
                  ButtonSegment(value: 'Bundled', label: Text('Built-in')),
                ],
                selected: {_filter},
                onSelectionChanged: (s) => setState(() => _filter = s.first),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.art_track_rounded,
                              size: 48,
                              color: Colors.grey,
                            ),
                            const SizedBox(height: 10),
                            const Text('No Chroma vector artworks yet.'),
                            const SizedBox(height: 6),
                            Text(
                              'Use "Upload Vector JSON" to publish new artworks to Firestore.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          return Card(
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: item.isRemote
                                    ? Colors.indigo.withValues(alpha: 0.14)
                                    : Colors.teal.withValues(alpha: 0.14),
                                child: Icon(
                                  item.isRemote
                                      ? Icons.cloud_done_rounded
                                      : Icons.palette_rounded,
                                  color: item.isRemote
                                      ? Colors.indigo
                                      : Colors.teal,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                item.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                '${item.id} · ${item.category} · '
                                '${item.difficultyLabel} (${item.regionCount} regions, '
                                '${item.paletteCount} colors)',
                              ),
                              trailing: Wrap(
                                spacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Tooltip(
                                    message: 'Visible in App',
                                    child: Switch(
                                      value: item.visible,
                                      onChanged: (v) => _toggleVisible(item, v),
                                    ),
                                  ),
                                  FilterChip(
                                    label: Text(
                                      item.isPremium ? 'Lock · Ad' : 'Free',
                                    ),
                                    selected: item.isPremium,
                                    onSelected: (v) => _togglePremium(item, v),
                                  ),
                                  if (item.isRemote)
                                    IconButton(
                                      tooltip: 'Delete remote artwork',
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: Colors.red,
                                      ),
                                      onPressed: () => _deleteRemote(item),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
