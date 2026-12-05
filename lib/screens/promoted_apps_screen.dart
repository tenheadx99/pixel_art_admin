import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../core/flavors.dart';
import '../core/schema/firestore_paths.dart';
import '../core/schema/promoted_app.dart';

class PromotedAppsScreen extends StatefulWidget {
  const PromotedAppsScreen({super.key});

  @override
  State<PromotedAppsScreen> createState() => _PromotedAppsScreenState();
}

class _PromotedAppsScreenState extends State<PromotedAppsScreen> {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  String _searchQuery = '';
  bool _isSavingBatch = false;

  CollectionReference<Map<String, dynamic>> get _collection =>
      _db.collection(FirestorePaths.promotedAppsCol);

  static List<PromotedApp> get _defaultApps {
    final list = <PromotedApp>[];
    int order = 0;
    for (final flavor in kFlavors) {
      String? badge;
      if (flavor.id == 'bead' ||
          flavor.id == 'brick' ||
          flavor.id == 'knit' ||
          flavor.id == 'mosaic' ||
          flavor.id == 'glow' ||
          flavor.id == 'sticker' ||
          flavor.id == 'quilt' ||
          flavor.id == 'voxel') {
        badge = 'NEW';
      }
      if (flavor.id == 'stitch') badge = 'NEW';
      if (flavor.id == 'anime' || flavor.id == 'diamond') badge = 'HOT';
      if (flavor.id == 'devotional') badge = 'POPULAR';

      String tagline = switch (flavor.id) {
        'devotional' => 'Sacred art & soothing devotional coloring',
        'anime' => 'Color your favorite anime heroes & manga art',
        'pixelcalm' => 'Mindful color by number for stress relief',
        'diamond' => 'Sparkling diamond painting by number',
        'bible' => 'Inspirational Bible verse color by number',
        'stitch' => 'Relaxing cross stitch embroidery patterns',
        'bead' => 'Fun fuse beads & pegboard color by number',
        'brick' => 'Snap 3D building bricks by number',
        'knit' => 'Cozy woolen yarn stitches by number',
        'mosaic' => 'Glazed ceramic & glass tiles by number',
        'glow' => 'Luminous neon lite-brite pegs by number',
        'sticker' => 'Glossy vinyl die-cut stickers by number',
        'quilt' => 'Patchwork fabric swatches & quilts by number',
        'voxel' => '3D isometric voxel blocks by number',
        _ => 'Classic pixel art color by number',
      };

      list.add(
        PromotedApp(
          id: flavor.id,
          title: flavor.displayName,
          tagline: tagline,
          packageName: flavor.androidAppId,
          playStoreUrl: 'https://play.google.com/store/apps/details?id=${flavor.androidAppId}',
          iconUrl: flavor.iconAssetPath,
          rating: 4.8,
          downloadCount: '50K+',
          badge: badge,
          sortOrder: order++,
          enabled: true,
          targetFlavors: const ['all'],
        ),
      );
    }
    return list;
  }

  Future<void> _toggleEnabled(PromotedApp app) async {
    try {
      await _collection.doc(app.id).set({'enabled': !app.enabled}, SetOptions(merge: true));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${app.title} is now ${!app.enabled ? "active" : "disabled"}'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update: $e')),
        );
      }
    }
  }

  Future<void> _deleteApp(PromotedApp app) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete App'),
        content: Text('Are you sure you want to remove "${app.title}" from cross-promotion?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await _collection.doc(app.id).delete();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Removed ${app.title}')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error deleting app: $e')),
          );
        }
      }
    }
  }

  Future<void> _seedFromFlavors() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save Flavors to Firestore'),
        content: const Text(
          'This will publish all 7 built-in app flavors (Pixely, Divine Pixels, Anime Pixels, '
          'PixelCalm, Gem Art, Bible Pixels, Cross Stitch) to Firestore. Continue?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save to Firestore')),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isSavingBatch = true);

    try {
      final batch = _db.batch();
      for (final app in _defaultApps) {
        final docRef = _collection.doc(app.id);
        batch.set(docRef, app.toMap(), SetOptions(merge: true));
      }
      await batch.commit();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Successfully published all 7 flavors into Firestore!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to publish flavors: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSavingBatch = false);
      }
    }
  }

  Future<void> _showAppDialog([PromotedApp? existing]) async {
    final isMobile = MediaQuery.of(context).size.width < 700;
    final idCtrl = TextEditingController(text: existing?.id ?? '');
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final taglineCtrl = TextEditingController(text: existing?.tagline ?? '');
    final pkgCtrl = TextEditingController(text: existing?.packageName ?? '');
    final urlCtrl = TextEditingController(text: existing?.playStoreUrl ?? '');
    final iconCtrl = TextEditingController(text: existing?.iconUrl ?? '');
    final bannerCtrl = TextEditingController(text: existing?.bannerUrl ?? '');
    final ratingCtrl = TextEditingController(text: (existing?.rating ?? 4.8).toString());
    final dlsCtrl = TextEditingController(text: existing?.downloadCount ?? '50K+');
    final orderCtrl = TextEditingController(text: (existing?.sortOrder ?? 0).toString());
    String selectedBadge = existing?.badge ?? 'None';
    bool enabled = existing?.enabled ?? true;

    final isNew = existing == null;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(isNew ? 'Add Promoted App' : 'Edit Promoted App'),
          content: SizedBox(
            width: isMobile ? MediaQuery.of(context).size.width * 0.92 : 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isNew)
                    TextField(
                      controller: idCtrl,
                      decoration: const InputDecoration(
                        labelText: 'App ID (Unique Slug)',
                        hintText: 'e.g. anime_pixels, contrakid',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  if (isNew) const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'App Title',
                      hintText: 'e.g. Anime Pixels',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: taglineCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tagline / Short Description',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pkgCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Package Name',
                      hintText: 'com.tenhead.appname',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Play Store URL (Optional)',
                      hintText: 'https://play.google.com/store/apps/details?id=...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: iconCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Icon URL or Asset Path',
                      hintText: 'assets/icons/flavors/anime.png or https://...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: bannerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Banner URL (Optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (isMobile) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: ratingCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Rating (4.8)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: dlsCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Downloads',
                              hintText: '50K+',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: orderCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Sort Order (0, 1, 2 = Top 3 Hero Cards)',
                        helperText: 'Apps with order 0, 1, 2 display as Full Bigger Cards in the mobile app',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ] else ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: ratingCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Rating (4.8)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: dlsCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Downloads',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: orderCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Order (0,1,2 = Hero)',
                              helperText: 'Top 3 = Bigger Cards',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Badge: ', style: TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(width: 6),
                          DropdownButton<String>(
                            value: selectedBadge,
                            items: const [
                              DropdownMenuItem(value: 'None', child: Text('None')),
                              DropdownMenuItem(value: 'NEW', child: Text('NEW')),
                              DropdownMenuItem(value: 'HOT', child: Text('HOT')),
                              DropdownMenuItem(value: 'FEATURED', child: Text('FEATURED')),
                              DropdownMenuItem(value: 'POPULAR', child: Text('POPULAR')),
                            ],
                            onChanged: (v) => setDlgState(() => selectedBadge = v ?? 'None'),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Active: ', style: TextStyle(fontWeight: FontWeight.w600)),
                          Switch(
                            value: enabled,
                            onChanged: (v) => setDlgState(() => enabled = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty || pkgCtrl.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Title and Package Name are required')),
                  );
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (result == true) {
      final appId = isNew ? idCtrl.text.trim() : existing.id;
      if (appId.isEmpty) return;

      final app = PromotedApp(
        id: appId,
        title: titleCtrl.text.trim(),
        tagline: taglineCtrl.text.trim(),
        packageName: pkgCtrl.text.trim(),
        playStoreUrl: urlCtrl.text.trim().isEmpty ? null : urlCtrl.text.trim(),
        iconUrl: iconCtrl.text.trim(),
        bannerUrl: bannerCtrl.text.trim().isEmpty ? null : bannerCtrl.text.trim(),
        rating: double.tryParse(ratingCtrl.text.trim()) ?? 4.8,
        downloadCount: dlsCtrl.text.trim().isEmpty ? '50K+' : dlsCtrl.text.trim(),
        badge: selectedBadge == 'None' ? null : selectedBadge,
        sortOrder: int.tryParse(orderCtrl.text.trim()) ?? 0,
        enabled: enabled,
        targetFlavors: const ['all'],
      );

      try {
        await _collection.doc(appId).set(app.toMap(), SetOptions(merge: true));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(isNew ? 'Added ${app.title}' : 'Updated ${app.title}')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to save app: $e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 700;

    return Scaffold(
      body: Padding(
        padding: EdgeInsets.all(isMobile ? 12 : 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top responsive action bar
            if (isMobile) ...[
              Text(
                'Cross-Promoted Apps',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Showcased in "More Games & Apps" across all mobile builds.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: _isSavingBatch
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: const Text('Save Flavors to DB'),
                    onPressed: _isSavingBatch ? null : _seedFromFlavors,
                  ),
                  FilledButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add App'),
                    onPressed: () => _showAppDialog(),
                  ),
                ],
              ),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Cross-Promoted Apps',
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Apps showcased in the "More Games & Apps" screen across all mobile builds.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    icon: _isSavingBatch
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_rounded),
                    label: const Text('Save Flavors to DB'),
                    onPressed: _isSavingBatch ? null : _seedFromFlavors,
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add App'),
                    onPressed: () => _showAppDialog(),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            // Search field
            TextField(
              decoration: InputDecoration(
                hintText: 'Search promoted apps by name, tagline or package...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () => setState(() => _searchQuery = ''),
                      )
                    : null,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              onChanged: (val) => setState(() => _searchQuery = val.trim().toLowerCase()),
            ),
            const SizedBox(height: 12),
            // Real-time app list with graceful fallback and robust error handling
            Expanded(
              child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _collection.snapshots(),
                builder: (context, snapshot) {
                  final bool hasError = snapshot.hasError;
                  final docs = snapshot.data?.docs ?? [];
                  final bool isFromFirestore = docs.isNotEmpty;

                  final List<PromotedApp> apps = [];
                  if (isFromFirestore) {
                    for (final d in docs) {
                      try {
                        apps.add(PromotedApp.fromMap(d.id, d.data()));
                      } catch (e) {
                        debugPrint('Error parsing promoted app ${d.id}: $e');
                      }
                    }
                  }

                  // If Firestore collection has no items yet or failed, provide fallback flavors
                  final displayList = apps.isNotEmpty ? apps : _defaultApps;

                  // Apply search filter
                  final filteredApps = displayList.where((app) {
                    if (_searchQuery.isEmpty) return true;
                    return app.title.toLowerCase().contains(_searchQuery) ||
                        app.tagline.toLowerCase().contains(_searchQuery) ||
                        app.packageName.toLowerCase().contains(_searchQuery);
                  }).toList();

                  filteredApps.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (hasError)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Firestore notice: ${snapshot.error}. Showing fallback flavor apps below.',
                                  style: const TextStyle(fontSize: 12, color: Colors.redAccent),
                                ),
                              ),
                            ],
                          ),
                        )
                      else if (!isFromFirestore)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.info_outline_rounded, color: Colors.amber, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Showing built-in flavor apps. Tap "Save Flavors to DB" above to publish them to Firestore.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Colors.amber.shade900,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (snapshot.connectionState == ConnectionState.waiting && !isFromFirestore)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8.0),
                          child: LinearProgressIndicator(minHeight: 2),
                        ),
                      Expanded(
                        child: filteredApps.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.search_off_rounded, size: 48, color: theme.colorScheme.outline),
                                    const SizedBox(height: 8),
                                    Text('No apps match "$_searchQuery"',
                                        style: TextStyle(color: theme.colorScheme.outline)),
                                  ],
                                ),
                              )
                            : ListView.separated(
                                itemCount: filteredApps.length,
                                separatorBuilder: (context, index) => const SizedBox(height: 10),
                                itemBuilder: (context, index) {
                                  final app = filteredApps[index];
                                  return _buildResponsiveAppCard(context, app, isMobile);
                                },
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResponsiveAppCard(BuildContext context, PromotedApp app, bool isMobile) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(isMobile ? 10 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: isMobile ? 44 : 54,
                    height: isMobile ? 44 : 54,
                    color: theme.colorScheme.surfaceContainerHighest,
                    child: _buildIcon(app.iconUrl),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Text(
                            app.title,
                            style: TextStyle(
                              fontSize: isMobile ? 14.5 : 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (app.badge != null && app.badge!.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                app.badge!,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'Order: ${app.sortOrder}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ),
                          if (app.sortOrder <= 2 && app.enabled)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFFFB300), Color(0xFFFF6D00)],
                                ),
                                borderRadius: BorderRadius.circular(6),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.amber.withValues(alpha: 0.3),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.workspace_premium_rounded, size: 12, color: Colors.white),
                                  const SizedBox(width: 3),
                                  Text(
                                    'HERO CARD #${app.sortOrder + 1}',
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        app.tagline,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.outline,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        app.packageName,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'monospace',
                          color: theme.colorScheme.outline.withValues(alpha: 0.7),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Divider(height: 1),
            const SizedBox(height: 4),
            // Bottom stats & actions row - compact & zero overflow guaranteed
            Row(
              children: [
                Expanded(
                  child: Text(
                    '★ ${app.rating} • ${app.downloadCount}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.outline,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _toggleEnabled(app),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: app.enabled
                          ? Colors.green.withValues(alpha: 0.14)
                          : Colors.grey.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      app.enabled ? 'Active' : 'Disabled',
                      style: TextStyle(
                        color: app.enabled ? Colors.green.shade700 : Colors.grey,
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 32,
                  width: 44,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Switch(
                      value: app.enabled,
                      onChanged: (_) => _toggleEnabled(app),
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  tooltip: 'Edit',
                  onPressed: () => _showAppDialog(app),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                  tooltip: 'Delete',
                  onPressed: () => _deleteApp(app),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIcon(String pathOrUrl) {
    var trimmed = pathOrUrl.trim();
    if (trimmed.isEmpty) {
      return const Icon(Icons.apps_rounded);
    }
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return Image.network(
        trimmed,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => const Icon(Icons.apps_rounded),
      );
    }
    if (!trimmed.startsWith('assets/')) {
      trimmed = 'assets/icons/$trimmed';
    }
    return Image.asset(
      trimmed,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) {
        // Fallback: swap between flavors/ and assets/icons/ or try app_icon.png
        final fallback = trimmed.contains('flavors/')
            ? trimmed.replaceAll('flavors/', '')
            : trimmed.replaceAll('assets/icons/', 'assets/icons/flavors/');
        return Image.asset(
          fallback,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Image.asset(
            'assets/icons/app_icon.png',
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const Icon(Icons.apps_rounded),
          ),
        );
      },
    );
  }
}
