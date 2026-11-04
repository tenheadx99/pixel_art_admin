import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/schema/category_item.dart';
import '../services/catalog_service.dart';
import '../services/category_service.dart';
import '../state/admin_state.dart';

/// Screen for managing artwork categories: ordering, renaming, merging,
/// and setting emoji icons with safe live app synchronization.
class CategoryManagerScreen extends StatefulWidget {
  const CategoryManagerScreen({super.key});

  @override
  State<CategoryManagerScreen> createState() => _CategoryManagerScreenState();
}

class _CategoryManagerScreenState extends State<CategoryManagerScreen> {
  List<CatalogEntry>? _catalog;
  Map<String, int> _counts = {};
  bool _isLoadingCatalog = false;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  String get _flavorId => context.read<AdminState>().flavor.id;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    setState(() => _isLoadingCatalog = true);
    try {
      final service = context.read<CatalogService>();
      final entries = await service.loadCatalog(_flavorId);
      final counts = <String, int>{};
      for (final e in entries) {
        final cat = e.category.trim();
        counts[cat] = (counts[cat] ?? 0) + 1;
      }
      if (mounted) {
        setState(() {
          _catalog = entries;
          _counts = counts;
          _isLoadingCatalog = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingCatalog = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final catService = context.read<CategoryService>();
    final isMobile = MediaQuery.of(context).size.width < 700;

    return StreamBuilder<List<CategoryItem>>(
      stream: catService.watchCategories(_flavorId),
      builder: (context, snapshot) {
        final categories = snapshot.data ?? [];
        final isLoading = snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData;

        // Filter by search query
        final q = _searchQuery.trim().toLowerCase();
        final filtered = q.isEmpty
            ? categories
            : categories.where((c) {
                return c.name.toLowerCase().contains(q) ||
                    c.id.toLowerCase().contains(q);
              }).toList();

        // Calculate total artworks covered
        int totalCatalogArts = _catalog?.length ?? 0;
        int registeredArtsCount = 0;
        for (final c in categories) {
          registeredArtsCount += _counts[c.name] ?? 0;
        }

        return Scaffold(
          body: Padding(
            padding: EdgeInsets.all(isMobile ? 12 : 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context, isMobile, categories),
                const SizedBox(height: 16),
                _buildStatsBanner(
                  context,
                  isMobile,
                  categories.length,
                  totalCatalogArts,
                  registeredArtsCount,
                ),
                const SizedBox(height: 16),
                _buildToolbar(context, isMobile, categories),
                const SizedBox(height: 12),
                Expanded(
                  child: isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : categories.isEmpty
                          ? _buildEmptyState(context, catService)
                          : filtered.isEmpty
                              ? Center(
                                  child: Text(
                                    'No categories match "$_searchQuery".',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.outline,
                                    ),
                                  ),
                                )
                              : _buildCategoryList(
                                  context,
                                  isMobile,
                                  filtered,
                                  catService,
                                  categories,
                                ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(
    BuildContext context,
    bool isMobile,
    List<CategoryItem> categories,
  ) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          Icons.category_rounded,
          color: theme.colorScheme.primary,
          size: 28,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Artwork Categories',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                'Manage canonical categories, icons, ordering, and live app sync',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
          ),
        ),
        if (!isMobile) ...[
          IconButton.outlined(
            tooltip: 'Refresh catalog counts',
            onPressed: _loadCatalog,
            icon: _isLoadingCatalog
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded, size: 20),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () => _showEditDialog(null, categories),
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Add Category'),
          ),
        ],
      ],
    );
  }

  Widget _buildStatsBanner(
    BuildContext context,
    bool isMobile,
    int totalCategories,
    int totalArtworks,
    int coveredArtworks,
  ) {
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 12 : 18,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withAlpha(80),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withAlpha(60),
        ),
      ),
      child: Wrap(
        spacing: 24,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _statPill(
            context,
            Icons.category_outlined,
            '$totalCategories',
            'Categories',
          ),
          _statPill(
            context,
            Icons.photo_library_outlined,
            '$totalArtworks',
            'Catalog Artworks',
          ),
          if (totalArtworks > coveredArtworks && totalArtworks > 0)
            _statPill(
              context,
              Icons.warning_amber_rounded,
              '${totalArtworks - coveredArtworks}',
              'Unregistered Category Arts',
              color: Colors.amber.shade700,
            ),
        ],
      ),
    );
  }

  Widget _statPill(
    BuildContext context,
    IconData icon,
    String value,
    String label, {
    Color? color,
  }) {
    final theme = Theme.of(context);
    final c = color ?? theme.colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: c),
        const SizedBox(width: 6),
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: c,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildToolbar(
    BuildContext context,
    bool isMobile,
    List<CategoryItem> categories,
  ) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 40,
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                hintText: 'Search categories...',
                hintStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.outline,
                ),
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 16),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest.withAlpha(40),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: theme.colorScheme.outlineVariant.withAlpha(80),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (isMobile) ...[
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'Add Category',
            onPressed: () => _showEditDialog(null, categories),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ],
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    CategoryService catService,
  ) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerHighest.withAlpha(60),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.category_rounded,
                  size: 48,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  'No Categories Registered Yet',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your artwork catalog currently uses ad-hoc category strings. '
                  'Auto-seed canonical categories now to manage order, icons, and clean sync.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => _seedFromCatalog(catService),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: const Text('Auto-Seed From Catalog'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

  Widget _buildCategoryList(
    BuildContext context,
    bool isMobile,
    List<CategoryItem> items,
    CategoryService catService,
    List<CategoryItem> allCategories,
  ) {
    // If not searching, allow drag-and-drop reordering
    final canReorder = _searchQuery.isEmpty;

    if (!canReorder) {
      return ListView.separated(
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, i) => _buildCategoryTile(
          context,
          isMobile,
          items[i],
          catService,
          allCategories,
          canDrag: false,
        ),
      );
    }

    return ReorderableListView.builder(
      itemCount: items.length,
      buildDefaultDragHandles: false,
      onReorder: (oldIndex, newIndex) async {
        HapticFeedback.selectionClick();
        if (newIndex > oldIndex) newIndex -= 1;
        final list = List<CategoryItem>.from(items);
        final item = list.removeAt(oldIndex);
        list.insert(newIndex, item);
        await catService.reorderCategories(_flavorId, list);
      },
      itemBuilder: (context, i) {
        final item = items[i];
        return Padding(
          key: ValueKey(item.id),
          padding: const EdgeInsets.only(bottom: 8),
          child: _buildCategoryTile(
            context,
            isMobile,
            item,
            catService,
            allCategories,
            canDrag: true,
            index: i,
          ),
        );
      },
    );
  }

  Widget _buildCategoryTile(
    BuildContext context,
    bool isMobile,
    CategoryItem item,
    CategoryService catService,
    List<CategoryItem> allCategories, {
    required bool canDrag,
    int? index,
  }) {
    final theme = Theme.of(context);
    final count = _counts[item.name] ?? 0;

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest.withAlpha(40),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withAlpha(60),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            if (canDrag && index != null) ...[
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    color: theme.colorScheme.outline,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            // Emoji circle
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withAlpha(120),
                shape: BoxShape.circle,
              ),
              child: Text(
                item.iconEmoji,
                style: const TextStyle(fontSize: 18),
              ),
            ),
            const SizedBox(width: 12),
            // Title & slug
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.name,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: count > 0
                              ? theme.colorScheme.primary.withAlpha(20)
                              : theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: count > 0
                                ? theme.colorScheme.primary.withAlpha(60)
                                : theme.colorScheme.outlineVariant,
                          ),
                        ),
                        child: Text(
                          '$count art${count == 1 ? '' : 's'}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: count > 0
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outline,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'slug: #${item.id}  •  order: ${item.sortOrder}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ],
              ),
            ),
            // Status Switch
            Switch(
              value: item.isActive,
              onChanged: (val) async {
                HapticFeedback.selectionClick();
                await catService.saveCategory(
                  _flavorId,
                  item.copyWith(isActive: val),
                );
              },
            ),
            // Action Menu
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              tooltip: 'Category actions',
              onSelected: (val) {
                if (val == 'edit') {
                  _showEditDialog(item, allCategories);
                } else if (val == 'merge') {
                  _showMergeDialog(item, allCategories);
                } else if (val == 'delete') {
                  _showDeleteDialog(item, allCategories);
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: Row(
                    children: [
                      Icon(Icons.edit_rounded, size: 18),
                      SizedBox(width: 8),
                      Text('Edit Name & Emoji'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'merge',
                  child: Row(
                    children: [
                      Icon(Icons.merge_type_rounded, size: 18),
                      SizedBox(width: 8),
                      Text('Merge Into...'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline_rounded,
                          size: 18, color: Colors.red),
                      const SizedBox(width: 8),
                      const Text('Delete Category',
                          style: TextStyle(color: Colors.red)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _seedFromCatalog(
    CategoryService catService,
  ) async {
    try {
      final entries = _catalog ??
          await context.read<CatalogService>().loadCatalog(_flavorId);
      final seededCount = await catService.seedInitialCategoriesFromCatalog(
        _flavorId,
        entries,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Seeded $seededCount categories from catalog!'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to seed categories: $e')),
      );
    }
  }

  Future<void> _showEditDialog(
    CategoryItem? existing,
    List<CategoryItem> allCategories,
  ) async {
    final catService = context.read<CategoryService>();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    String selectedEmoji = existing?.iconEmoji ??
        (existing != null ? CategoryItem.suggestEmoji(existing.name) : '🎨');
    bool updateArtworks = existing != null;

    final quickEmojis = [
      '🎨', '🐾', '🍕', '🏵️', '🌿', '🦜', '🔮', '🚗', '👤', '⭐', '🐠', '🚀', '🎉'
    ];

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final theme = Theme.of(ctx);
            return AlertDialog(
              title: Text(existing == null ? 'Add Category' : 'Edit Category'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Category Name',
                        hintText: 'e.g. Animals, Food & Drinks',
                      ),
                      onChanged: (val) {
                        if (existing == null) {
                          setDlgState(() {
                            selectedEmoji = CategoryItem.suggestEmoji(val);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Emoji Icon:',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: quickEmojis.map((e) {
                        final isSel = selectedEmoji == e;
                        return InkWell(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setDlgState(() => selectedEmoji = e);
                          },
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? theme.colorScheme.primaryContainer
                                  : theme.colorScheme.surfaceContainerHighest,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSel
                                    ? theme.colorScheme.primary
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                            child: Text(e, style: const TextStyle(fontSize: 20)),
                          ),
                        );
                      }).toList(),
                    ),
                    if (existing != null) ...[
                      const SizedBox(height: 16),
                      CheckboxListTile(
                        value: updateArtworks,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Update name in existing artworks'),
                        subtitle: Text(
                          'Renames "${existing.name}" in all catalog docs and syncs live.',
                          style: theme.textTheme.bodySmall,
                        ),
                        onChanged: (v) =>
                            setDlgState(() => updateArtworks = v ?? true),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved != true) return;
    final newName = nameCtrl.text.trim();
    if (newName.isEmpty) return;

    final id = existing?.id ?? CategoryItem.slugify(newName);
    final newItem = CategoryItem(
      id: id,
      name: newName,
      iconEmoji: selectedEmoji,
      sortOrder: existing?.sortOrder ?? (allCategories.length * 10),
      isActive: existing?.isActive ?? true,
      createdAt: existing?.createdAt,
      updatedAt: DateTime.now(),
    );

    await catService.saveCategory(_flavorId, newItem);

    // If renaming across artworks
    if (existing != null &&
        updateArtworks &&
        existing.name.trim() != newName.trim()) {
      final updatedArts = await catService.renameCategoryInArtworks(
        _flavorId,
        oldName: existing.name,
        newName: newName,
      );
      if (!mounted) return;
      _loadCatalog();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Category updated and $updatedArts artwork(s) renamed!',
          ),
        ),
      );
    } else {
      if (!mounted) return;
      _loadCatalog();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Category saved successfully!')),
      );
    }
  }

  Future<void> _showMergeDialog(
    CategoryItem source,
    List<CategoryItem> allCategories,
  ) async {
    final targets = allCategories.where((c) => c.id != source.id).toList();
    if (targets.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Need at least one other category to merge into.'),
        ),
      );
      return;
    }

    String selectedTargetId = targets.first.id;
    final catService = context.read<CategoryService>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final theme = Theme.of(ctx);
            return AlertDialog(
              title: Text('Merge "${source.name}"'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'All artworks in "${source.name}" will be reassigned to the selected category, and "${source.name}" will be deleted.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: selectedTargetId,
                    decoration: const InputDecoration(
                      labelText: 'Merge Into Category',
                    ),
                    items: targets.map((t) {
                      return DropdownMenuItem(
                        value: t.id,
                        child: Row(
                          children: [
                            Text(t.iconEmoji),
                            const SizedBox(width: 8),
                            Text(t.name),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (v) {
                      if (v != null) setDlgState(() => selectedTargetId = v);
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Merge & Delete Source'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true) return;
    final target = targets.firstWhere((t) => t.id == selectedTargetId);

    // 1. Reassign artworks
    final updated = await catService.renameCategoryInArtworks(
      _flavorId,
      oldName: source.name,
      newName: target.name,
    );
    // 2. Delete source doc
    await catService.deleteCategory(_flavorId, source.id);

    if (!mounted) return;
    _loadCatalog();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Merged ${source.name} into ${target.name} ($updated arts updated).',
        ),
      ),
    );
  }

  Future<void> _showDeleteDialog(
    CategoryItem item,
    List<CategoryItem> allCategories,
  ) async {
    final count = _counts[item.name] ?? 0;
    final catService = context.read<CategoryService>();
    final others = allCategories.where((c) => c.id != item.id).toList();

    String fallbackTargetName = others.isNotEmpty ? others.first.name : 'General';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              title: Text('Delete "${item.name}"?'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (count > 0) ...[
                    Text(
                      'There are $count artwork(s) currently assigned to "${item.name}".',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text('Choose where to reassign these artworks:'),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: fallbackTargetName,
                      decoration: const InputDecoration(
                        labelText: 'Reassign To',
                      ),
                      items: [
                        ...others.map(
                          (o) => DropdownMenuItem(
                            value: o.name,
                            child: Text('${o.iconEmoji} ${o.name}'),
                          ),
                        ),
                        if (!others.any((o) => o.name == 'General'))
                          const DropdownMenuItem(
                            value: 'General',
                            child: Text('🎨 General'),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setDlgState(() => fallbackTargetName = v);
                        }
                      },
                    ),
                  ] else ...[
                    const Text(
                      'Are you sure you want to delete this category? '
                      'No artworks will be affected.',
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Colors.red),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Delete'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true) return;

    if (count > 0) {
      await catService.renameCategoryInArtworks(
        _flavorId,
        oldName: item.name,
        newName: fallbackTargetName,
      );
    }
    // 2. Delete category doc
    await catService.deleteCategory(_flavorId, item.id);

    if (!mounted) return;
    _loadCatalog();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count > 0
              ? 'Deleted "${item.name}" and reassigned $count arts to "$fallbackTargetName".'
              : 'Deleted "${item.name}".',
        ),
      ),
    );
  }
}
