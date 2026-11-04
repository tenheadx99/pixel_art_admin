import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models/pixel_art.dart';
import '../core/models/push_campaign.dart';
import '../services/catalog_service.dart';
import '../services/config_service.dart';
import '../services/push_notification_service.dart';
import '../state/admin_state.dart';
import '../widgets/art_preview.dart';
import '../widgets/artwork_preview_dialog.dart';
import '../widgets/flavor_icon.dart';

/// Per-flavor overview: catalog version, artwork counts, and live telemetry.
class DashboardScreen extends StatefulWidget {
  final ValueChanged<int>? onNavigate;
  const DashboardScreen({super.key, this.onNavigate});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<_DashboardData> _future;
  String _catalogViewMode = 'trending'; // 'trending', 'needs_love', 'vip'
  String _trendingFilter = 'all'; // 'all', 'free', 'premium'
  int _trendingLimit = 5;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<void> _refresh() {
    final future = _load(forceRefresh: true);
    setState(() => _future = future);
    return future;
  }

  /// "3 min ago" style stamp — quicker to scan than a raw DateTime.
  static String _relativeTime(DateTime time) {
    final delta = DateTime.now().difference(time);
    if (delta.inMinutes < 1) return 'just now';
    if (delta.inHours < 1) return '${delta.inMinutes} min ago';
    if (delta.inDays < 1) return '${delta.inHours} h ago';
    if (delta.inDays < 30) {
      return '${delta.inDays} day${delta.inDays == 1 ? '' : 's'} ago';
    }
    return time.toString().split('.').first;
  }

  Future<_DashboardData> _load({bool forceRefresh = false}) async {
    final flavorId = context.read<AdminState>().flavor.id;
    final catalogService = context.read<CatalogService>();
    final configService = context.read<ConfigService>();
    int? version;
    List<CatalogEntry> catalog = [];
    Map<String, DateTime?> updated = {};
    Map<String, int> stats = {};

    try {
      final results = await (
        catalogService.loadCatalogVersion(flavorId),
        catalogService.loadCatalog(flavorId, forceRefresh: forceRefresh),
        configService.lastUpdated(flavorId),
        catalogService.loadStats(flavorId),
      ).wait;
      version = results.$1;
      catalog = results.$2;
      updated = results.$3;
      stats = results.$4;
    } catch (_) {
      try {
        version = await catalogService.loadCatalogVersion(flavorId);
      } catch (_) {}
      try {
        catalog = await catalogService.loadCatalog(flavorId, forceRefresh: forceRefresh);
      } catch (_) {}
      try {
        updated = await configService.lastUpdated(flavorId);
      } catch (_) {}
      try {
        stats = await catalogService.loadStats(flavorId);
      } catch (_) {}
    }

    var bundledCount = 0, hiddenCount = 0, premiumCount = 0;
    final categoryCounts = <String, int>{};
    final categoryCompletions = <String, int>{};
    final difficultyCounts = <int, int>{};
    final difficultyCompletions = <int, int>{};
    var totalCompletions = 0;
    var freeCompletions = 0;
    var premiumCompletions = 0;
    var estimatedDiamondsSunk = 0;

    for (final entry in catalog) {
      if (entry.isBundled) bundledCount++;
      if (entry.hidden) hiddenCount++;
      if (entry.isPremium) premiumCount++;
      categoryCounts[entry.category] = (categoryCounts[entry.category] ?? 0) + 1;

      final diff = entry.art.difficulty.clamp(1, 5);
      difficultyCounts[diff] = (difficultyCounts[diff] ?? 0) + 1;

      final c = stats[entry.art.id] ?? 0;
      totalCompletions += c;
      if (c > 0) {
        categoryCompletions[entry.category] =
            (categoryCompletions[entry.category] ?? 0) + c;
        difficultyCompletions[diff] =
            (difficultyCompletions[diff] ?? 0) + c;

        if (entry.isPremium) {
          premiumCompletions += c;
        } else {
          freeCompletions += c;
        }

        if (entry.isPremium ||
            (entry.art.diamondCost != null && entry.art.diamondCost! > 0)) {
          estimatedDiamondsSunk += c * entry.art.unlockDiamondCost;
        }
      }
    }

    return _DashboardData(
      catalogVersion: version,
      totalCount: catalog.length,
      bundledCount: bundledCount,
      remoteCount: catalog.length - bundledCount,
      hiddenCount: hiddenCount,
      premiumCount: premiumCount,
      categoryCounts: categoryCounts,
      configUpdated: updated,
      stats: stats,
      catalog: catalog,
      totalCompletions: totalCompletions,
      categoryCompletions: categoryCompletions,
      difficultyCounts: difficultyCounts,
      difficultyCompletions: difficultyCompletions,
      freeCompletions: freeCompletions,
      premiumCompletions: premiumCompletions,
      estimatedDiamondsSunk: estimatedDiamondsSunk,
    );
  }

  Future<void> _publishVersion(BuildContext context, int? currentVersion) async {
    final flavor = context.read<AdminState>().flavor;
    final catalogService = context.read<CatalogService>();
    final nextVersion = (currentVersion ?? 0) + 1;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.rocket_launch_rounded, color: Colors.deepPurple),
            SizedBox(width: 8),
            Text('Publish Catalog Version Bump?'),
          ],
        ),
        content: Text(
          'This will increment ${flavor.displayName}\'s catalog version to $nextVersion.\n\n'
          'Mobile app clients will automatically detect the version change and pull the latest catalog updates.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.rocket_launch_rounded),
            label: Text('Publish v$nextVersion'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await catalogService.bumpCatalogVersion(flavor.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Published! Catalog version is now v$nextVersion.'),
            backgroundColor: Colors.green.shade800,
          ),
        );
      }
      _refresh();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to publish version bump: $e')),
        );
      }
    }
  }

  int? _navIndexForConfigKey(String key) {
    switch (key) {
      case 'ads':
        return 4;
      case 'economy':
        return 5;
      case 'paywall':
        return 6;
      case 'schedule':
        return 3;
      case 'announcements':
        return 7;
      case 'notifications':
        return 8;
      default:
        return 9;
    }
  }

  @override
  Widget build(BuildContext context) {
    final flavor = context.watch<AdminState>().flavor;
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 768;

    return FutureBuilder<_DashboardData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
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
                          color: theme.colorScheme.errorContainer
                              .withValues(alpha: 0.4),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.cloud_off_rounded,
                            size: 40, color: theme.colorScheme.error),
                      ),
                      const SizedBox(height: 16),
                      Text('Failed to load dashboard telemetry',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text('${snapshot.error}',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _refresh,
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
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final d = snapshot.data!;

        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.all(isMobile ? 14 : 24),
            children: [
              // Executive Header Card
              Container(
                padding: EdgeInsets.all(isMobile ? 16 : 20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      flavor.brandColor.withValues(alpha: 0.12),
                      (flavor.gemStyle ? Colors.amber : theme.colorScheme.primary)
                          .withValues(alpha: 0.08),
                      theme.colorScheme.surface,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: flavor.brandColor.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        FlavorIcon(flavor: flavor, size: 48, borderRadius: 12),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      '${flavor.displayName} — Overview',
                                      style: isMobile
                                          ? theme.textTheme.titleMedium
                                              ?.copyWith(
                                                  fontWeight: FontWeight.bold)
                                          : theme.textTheme.headlineSmall
                                              ?.copyWith(
                                                  fontWeight: FontWeight.bold),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: d.catalogVersion == null
                                          ? theme.colorScheme.errorContainer
                                          : theme.colorScheme.primaryContainer,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: d.catalogVersion == null
                                            ? theme.colorScheme.error
                                            : theme.colorScheme.primary
                                                .withValues(alpha: 0.3),
                                      ),
                                    ),
                                    child: Text(
                                      d.catalogVersion == null
                                          ? 'NOT SEEDED'
                                          : 'Catalog v${d.catalogVersion}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: d.catalogVersion == null
                                            ? theme.colorScheme.onErrorContainer
                                            : theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Live catalog telemetry, assets breakdown, and remote configuration synchronization.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!isMobile) ...[
                          if (d.catalogVersion != null) ...[
                            FilledButton.icon(
                              onPressed: () =>
                                  _publishVersion(context, d.catalogVersion),
                              icon: const Icon(Icons.rocket_launch_rounded,
                                  size: 16),
                              label: const Text('Publish Live'),
                            ),
                            const SizedBox(width: 8),
                          ],
                          IconButton.filledTonal(
                            tooltip: 'Refresh telemetry',
                            onPressed: _refresh,
                            icon: const Icon(Icons.refresh_rounded, size: 20),
                          ),
                        ],
                      ],
                    ),
                    if (isMobile) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (d.catalogVersion != null)
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () =>
                                    _publishVersion(context, d.catalogVersion),
                                icon: const Icon(Icons.rocket_launch_rounded,
                                    size: 14),
                                label: const Text('Publish Live'),
                              ),
                            ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            tooltip: 'Refresh',
                            onPressed: _refresh,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Telemetry Stat Cards
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 600;
                  final cols =
                      compact ? 2 : (constraints.maxWidth > 1100 ? 6 : 3);
                  final cardWidth =
                      (constraints.maxWidth - (12 * (cols - 1))) / cols;

                  final stats = [
                    (
                      Icons.photo_library_rounded,
                      '${d.totalCount}',
                      'Total Artworks',
                      flavor.brandColor,
                      () => widget.onNavigate?.call(1),
                    ),
                    (
                      Icons.local_fire_department_rounded,
                      '${d.totalCompletions}',
                      'Total Completions',
                      Colors.deepOrange.shade600,
                      () => widget.onNavigate?.call(1),
                    ),
                    (
                      Icons.inventory_2_rounded,
                      '${d.bundledCount}',
                      'Bundled Assets',
                      Colors.blue.shade600,
                      () => widget.onNavigate?.call(1),
                    ),
                    (
                      Icons.cloud_done_rounded,
                      '${d.remoteCount}',
                      'Remote Catalog',
                      Colors.teal.shade600,
                      () => widget.onNavigate?.call(1),
                    ),
                    (
                      Icons.workspace_premium_rounded,
                      '${d.premiumCount}',
                      'Premium Art',
                      Colors.amber.shade700,
                      () => widget.onNavigate?.call(1),
                    ),
                    (
                      Icons.visibility_off_rounded,
                      '${d.hiddenCount}',
                      'Hidden / Drafts',
                      Colors.blueGrey.shade600,
                      () => widget.onNavigate?.call(1),
                    ),
                  ];

                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final (icon, value, label, accent, onTap) in stats)
                        _StatCard(
                          label: label,
                          value: value,
                          icon: icon,
                          accentColor: accent,
                          width: cardWidth.clamp(140.0, 300.0),
                          compact: compact,
                          onTap: onTap,
                        ),
                    ],
                  );
                },
              ),

              const SizedBox(height: 20),

              // Top Trending & User Completions Card
              _buildTopTrendingCard(context, d, isMobile),

              const SizedBox(height: 20),

              // Difficulty Analytics & Monetization Insights Row
              isMobile
                  ? Column(
                      children: [
                        _buildDifficultyAnalyticsCard(context, d, isMobile),
                        const SizedBox(height: 20),
                        _buildMonetizationInsightsCard(context, d, isMobile),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: _buildDifficultyAnalyticsCard(
                              context, d, isMobile),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 5,
                          child: _buildMonetizationInsightsCard(
                              context, d, isMobile),
                        ),
                      ],
                    ),

              const SizedBox(height: 20),

              // Catalog Distribution Progress Card
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.4),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      isMobile
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.pie_chart_outline_rounded,
                                        size: 18, color: theme.colorScheme.primary),
                                    const SizedBox(width: 8),
                                    const Expanded(
                                      child: Text(
                                        'Catalog Composition',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${d.totalCount} Total Items',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: theme.colorScheme.outline,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                Icon(Icons.pie_chart_outline_rounded,
                                    size: 18, color: theme.colorScheme.primary),
                                const SizedBox(width: 8),
                                const Text(
                                  'Catalog Distribution & Composition',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${d.totalCount} Total Items',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: theme.colorScheme.outline,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          height: 12,
                          child: Row(
                            children: [
                              if (d.bundledCount > 0 && d.totalCount > 0)
                                Expanded(
                                  flex: d.bundledCount,
                                  child: Container(
                                    color: Colors.blue.shade600,
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              if (d.remoteCount > 0 && d.totalCount > 0)
                                Expanded(
                                  flex: d.remoteCount,
                                  child: Container(
                                    color: Colors.teal.shade600,
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          _buildLegendChip(
                            context,
                            color: Colors.blue.shade600,
                            label: 'Bundled',
                            count: d.bundledCount,
                            total: d.totalCount,
                          ),
                          _buildLegendChip(
                            context,
                            color: Colors.teal.shade600,
                            label: 'Remote',
                            count: d.remoteCount,
                            total: d.totalCount,
                          ),
                          _buildLegendChip(
                            context,
                            color: Colors.amber.shade700,
                            label: 'Premium',
                            count: d.premiumCount,
                            total: d.totalCount,
                          ),
                          _buildLegendChip(
                            context,
                            color: Colors.deepOrange.shade600,
                            label: 'Hidden / Draft',
                            count: d.hiddenCount,
                            total: d.totalCount,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // Category Breakdown & Remote Config Sync (Responsive Columns/Row)
              isMobile
                  ? Column(
                      children: [
                        _buildCategoryCard(context, d),
                        const SizedBox(height: 20),
                        _buildConfigStatusCard(context, d, isMobile),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: _buildCategoryCard(context, d),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 6,
                          child: _buildConfigStatusCard(context, d, isMobile),
                        ),
                      ],
                    ),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLegendChip(
    BuildContext context, {
    required Color color,
    required String label,
    required int count,
    required int total,
  }) {
    final pct = total > 0 ? (count / total * 100).round() : 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(radius: 4, backgroundColor: color),
          const SizedBox(width: 6),
          Text(
            '$label: $count ($pct%)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryCard(BuildContext context, _DashboardData d) {
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 768;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            isMobile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.category_rounded,
                              size: 18, color: theme.colorScheme.primary),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Category Breakdown',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${d.categoryCounts.length} Categories',
                        style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Icon(Icons.category_rounded,
                          size: 18, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      const Text(
                        'Category Breakdown',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const Spacer(),
                      if (widget.onNavigate != null)
                        TextButton.icon(
                          onPressed: () => widget.onNavigate?.call(11),
                          icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                          label: const Text('Manage', style: TextStyle(fontSize: 12)),
                        )
                      else
                        Text(
                          '${d.categoryCounts.length} Categories',
                          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                        ),
                    ],
                  ),
            const SizedBox(height: 14),
            if (d.categoryCounts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: Text('No catalog categories found.')),
              )
            else
              for (final (i, entry) in d.categoryCounts.entries.indexed) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: _categoryBarColors[
                                  i % _categoryBarColors.length],
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            entry.key,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${entry.value} (${(d.totalCount > 0 ? (entry.value / d.totalCount * 100).round() : 0)}%)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: theme.colorScheme.outline,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value:
                              d.totalCount > 0 ? entry.value / d.totalCount : 0,
                          minHeight: 6,
                          backgroundColor: theme
                              .colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.5),
                          color: _categoryBarColors[
                              i % _categoryBarColors.length],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }

  Widget _buildConfigStatusCard(
      BuildContext context, _DashboardData d, bool isMobile) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            isMobile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.tune_rounded,
                              size: 18, color: theme.colorScheme.primary),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Remote Config Sync',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${d.configUpdated.length} Documents',
                        style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Icon(Icons.tune_rounded,
                          size: 18, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      const Text(
                        'Remote Configuration Sync',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const Spacer(),
                      Text(
                        '${d.configUpdated.length} Documents',
                        style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
            const SizedBox(height: 12),
            for (final (i, entry) in d.configUpdated.entries.indexed) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  color: theme.colorScheme.outlineVariant
                      .withValues(alpha: 0.25),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: entry.value != null
                            ? Colors.green.withValues(alpha: 0.12)
                            : Colors.grey.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        entry.value != null
                            ? Icons.task_alt_rounded
                            : Icons.settings_rounded,
                        size: 16,
                        color:
                            entry.value != null ? Colors.green : Colors.grey,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'config/${entry.key}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              fontFamily: 'monospace',
                            ),
                          ),
                          Text(
                            entry.value == null
                                ? 'Never written — using built-in defaults'
                                : 'Synced ${_relativeTime(entry.value!)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: entry.value == null
                                  ? Colors.grey
                                  : theme.colorScheme.outline,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: entry.value != null
                            ? Colors.green.withValues(alpha: 0.1)
                            : Colors.grey.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        entry.value != null ? 'SYNCED' : 'DEFAULT',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: entry.value != null
                              ? Colors.green.shade800
                              : Colors.grey,
                        ),
                      ),
                    ),
                    if (widget.onNavigate != null) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        tooltip: 'Open section',
                        icon: const Icon(Icons.arrow_forward_ios_rounded),
                        onPressed: () {
                          final idx = _navIndexForConfigKey(entry.key);
                          if (idx != null) widget.onNavigate!(idx);
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
  Future<void> _scheduleAsDailyPick(
      BuildContext context, CatalogEntry entry) async {
    final flavor = context.read<AdminState>().flavor;
    final catalogService = context.read<CatalogService>();
    final now = DateTime.now();
    final tomorrow = now.add(const Duration(days: 1));

    final pickedDate = await showDatePicker(
      context: context,
      initialDate: tomorrow,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Schedule "${entry.art.name}" as Daily Pixel',
    );
    if (pickedDate == null || !context.mounted) return;

    final dateKey = CatalogService.dateKey(pickedDate);
    try {
      await catalogService.saveScheduleEntry(flavor.id, dateKey, entry.art.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.today_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      'Scheduled "${entry.art.name}" as Daily Pixel for $dateKey!'),
                ),
              ],
            ),
            backgroundColor: Colors.green.shade800,
            action: widget.onNavigate != null
                ? SnackBarAction(
                    label: 'View Schedule',
                    textColor: Colors.white,
                    onPressed: () => widget.onNavigate!(3),
                  )
                : null,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to schedule artwork: $e')),
        );
      }
    }
  }

  Future<void> _showPushNotificationDialog(
      BuildContext context, CatalogEntry entry) async {
    final flavor = context.read<AdminState>().flavor;
    final pushService = context.read<PushNotificationService>();
    final theme = Theme.of(context);

    final titleController = TextEditingController(
      text: '🔥 Popular: ${entry.art.name}',
    );
    final bodyController = TextEditingController(
      text:
          'Players love coloring ${entry.art.name} today. Tap to color this masterpiece!',
    );

    final creds = await pushService.getCredentialsInfo();
    final hasCredentials = creds['hasCredentials'] == true;

    if (!context.mounted) return;

    var sending = false;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.notifications_active_rounded,
                      color: Colors.amber.shade900, size: 20),
                ),
                const SizedBox(width: 10),
                const Text('Broadcast Push Notification'),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Promote "${entry.art.name}" to all active ${flavor.displayName} players via Firebase Cloud Messaging.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (!hasCredentials)
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.amber.shade700),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.warning_amber_rounded,
                              size: 18, color: Colors.amber.shade800),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Service Account JSON not uploaded in Push Alerts section. You can still test sending once configured.',
                              style: TextStyle(
                                  fontSize: 11, color: Colors.amber.shade900),
                            ),
                          ),
                        ],
                      ),
                    ),
                  TextField(
                    controller: titleController,
                    decoration: const InputDecoration(
                      labelText: 'Notification Title',
                      prefixIcon: Icon(Icons.title_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: bodyController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Notification Body',
                      prefixIcon: Icon(Icons.message_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.link_rounded,
                            size: 16, color: theme.colorScheme.outline),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Action Payload: open_artwork (ID: ${entry.art.id})',
                            style: TextStyle(
                                fontSize: 11, color: theme.colorScheme.outline),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: sending
                    ? null
                    : () async {
                        setDialogState(() => sending = true);
                        try {
                          final result = await pushService.sendNotification(
                            flavorId: flavor.id,
                            targetType: PushTargetType.flavorTopic,
                            target: flavor.id,
                            title: titleController.text.trim(),
                            body: bodyController.text.trim(),
                            action: 'open_artwork',
                            actionData: entry.art.id,
                          );
                          final isSuccess = result.status == 'sent';
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(isSuccess
                                    ? 'Push notification broadcasted successfully!'
                                    : 'Push result: ${result.error ?? result.status}'),
                                backgroundColor: isSuccess
                                    ? Colors.green.shade800
                                    : Colors.orange.shade800,
                              ),
                            );
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Failed: $e')),
                            );
                          }
                        } finally {
                          if (ctx.mounted) {
                            setDialogState(() => sending = false);
                          }
                        }
                      },
                icon: const Icon(Icons.send_rounded, size: 16),
                label: const Text('Send Broadcast'),
              ),
            ],
          );
        },
      ),
    );
  }

  static String _formatArtTitle(PixelArt art) {
    if (art.name.isNotEmpty &&
        !RegExp(r'^[a-f0-9]{16,}$').hasMatch(art.name.toLowerCase())) {
      return art.name;
    }
    final raw = art.name.isNotEmpty ? art.name : art.id;
    if (raw.length >= 6 && RegExp(r'^[a-f0-9]+$').hasMatch(raw.toLowerCase())) {
      return 'Art #${raw.substring(0, 6).toUpperCase()}';
    }
    return raw.isNotEmpty ? raw : 'Untitled Art';
  }

  Widget _buildTopTrendingCard(
      BuildContext context, _DashboardData d, bool isMobile) {
    final theme = Theme.of(context);
    final flavor = context.watch<AdminState>().flavor;

    // Filter catalog based on view mode and filter
    final filtered = d.catalog.where((entry) {
      if (entry.hidden) return false;
      if (_catalogViewMode == 'needs_love') {
        final c = d.stats[entry.art.id] ?? 0;
        if (c > 0) return false;
      } else if (_catalogViewMode == 'vip') {
        if (!entry.isPremium &&
            (entry.art.diamondCost == null || entry.art.diamondCost! <= 0)) {
          return false;
        }
      }

      if (_trendingFilter == 'free') return !entry.isPremium;
      if (_trendingFilter == 'premium') return entry.isPremium;
      return true;
    }).toList();

    // Sort
    if (_catalogViewMode == 'needs_love') {
      filtered.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    } else {
      filtered.sort((a, b) {
        final ca = d.stats[a.art.id] ?? 0;
        final cb = d.stats[b.art.id] ?? 0;
        if (ca != cb) return cb.compareTo(ca);
        return a.sortOrder.compareTo(b.sortOrder);
      });
    }

    final topItems = filtered.take(_trendingLimit).toList();
    final maxCompletions =
        topItems.isNotEmpty ? (d.stats[topItems.first.art.id] ?? 0) : 0;
    final hasCompletions = d.totalCompletions > 0;

    // Insights data
    final topArtLabel = d.topCompletedArtwork != null
        ? '${_formatArtTitle(d.topCompletedArtwork!.entry.art)} (${d.topCompletedArtwork!.completions})'
        : (topItems.isNotEmpty ? _formatArtTitle(topItems.first.art) : 'None');

    final completionPct = d.totalCount > 0
        ? (d.completedArtworksCount / d.totalCount * 100).toStringAsFixed(1)
        : '0';

    final insightMetrics = [
      (
        icon: Icons.emoji_events_rounded,
        accent: Colors.amber.shade700,
        label: 'Top Artwork',
        value: topArtLabel,
      ),
      (
        icon: Icons.local_fire_department_rounded,
        accent: Colors.deepOrange,
        label: 'Total Plays',
        value: '${d.totalCompletions} plays',
      ),
      (
        icon: Icons.pie_chart_rounded,
        accent: Colors.teal,
        label: 'Catalog Depth',
        value: '${d.completedArtworksCount}/${d.totalCount} ($completionPct%)',
      ),
      (
        icon: Icons.category_rounded,
        accent: Colors.indigo,
        label: 'Top Category',
        value: d.topCompletedCategory != null
            ? '${d.topCompletedCategory!.category} (${d.topCompletedCategory!.completions})'
            : 'N/A',
      ),
    ];

    final (modeColor, modeIcon, modeTitle, modeBadge) = switch (_catalogViewMode) {
      'needs_love' => (
          Colors.pink,
          Icons.favorite_border_rounded,
          'Catalog Health: Unplayed Art',
          '${d.unplayedArtworksCount} UNPLAYED',
        ),
      'vip' => (
          Colors.amber.shade800,
          Icons.diamond_rounded,
          'VIP & Diamond Monetized Art',
          '${d.premiumCompletions} VIP PLAYS',
        ),
      _ => (
          Colors.deepOrange,
          Icons.local_fire_department_rounded,
          'Top Trending & Completed Artworks',
          '${d.totalCompletions} TOTAL PLAYS',
        ),
    };

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(isMobile ? 14 : 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Header Row
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: modeColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(modeIcon, size: 20, color: modeColor),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              modeTitle,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                fontSize: isMobile ? 14 : 16,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: modeColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: modeColor.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Text(
                              modeBadge,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: modeColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _catalogViewMode == 'needs_love'
                            ? 'Artworks with zero completions — schedule as Daily Picks or send push alerts to revive.'
                            : 'Live telemetry ranking of artworks completed by players in ${flavor.displayName}.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isMobile && widget.onNavigate != null)
                  TextButton.icon(
                    onPressed: () => widget.onNavigate?.call(1),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                    label: const Text('Manage in Catalog'),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            // 2. Key Insights: 2x2 Grid on Mobile, 4-column Row on Desktop
            if (isMobile) ...[
              Row(
                children: [
                  Expanded(
                    child: _buildMetricTile(
                      icon: insightMetrics[0].icon,
                      accent: insightMetrics[0].accent,
                      label: insightMetrics[0].label,
                      value: insightMetrics[0].value,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildMetricTile(
                      icon: insightMetrics[1].icon,
                      accent: insightMetrics[1].accent,
                      label: insightMetrics[1].label,
                      value: insightMetrics[1].value,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _buildMetricTile(
                      icon: insightMetrics[2].icon,
                      accent: insightMetrics[2].accent,
                      label: insightMetrics[2].label,
                      value: insightMetrics[2].value,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildMetricTile(
                      icon: insightMetrics[3].icon,
                      accent: insightMetrics[3].accent,
                      label: insightMetrics[3].label,
                      value: insightMetrics[3].value,
                    ),
                  ),
                ],
              ),
            ] else ...[
              Row(
                children: [
                  for (int i = 0; i < 4; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(
                      child: _buildMetricTile(
                        icon: insightMetrics[i].icon,
                        accent: insightMetrics[i].accent,
                        label: insightMetrics[i].label,
                        value: insightMetrics[i].value,
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 14),

            // 3. Primary Mode Tabs (Horizontal Scrollable Pills - No awkward text wrapping!)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  _buildModeTabChip(
                    mode: 'trending',
                    label: '🔥 Trending',
                    accentColor: Colors.deepOrange,
                  ),
                  const SizedBox(width: 8),
                  _buildModeTabChip(
                    mode: 'needs_love',
                    label: '🥀 Needs Love (${d.unplayedArtworksCount})',
                    accentColor: Colors.pink,
                  ),
                  const SizedBox(width: 8),
                  _buildModeTabChip(
                    mode: 'vip',
                    label: '💎 VIP & Economy',
                    accentColor: Colors.amber.shade800,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // 4. Secondary Filter & Limit Bar (Scrollable to prevent narrow-screen overflow)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Filter:',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.outline,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildFilterPill('all', 'All'),
                    const SizedBox(width: 4),
                    _buildFilterPill('free', 'Free'),
                    const SizedBox(width: 4),
                    _buildFilterPill('premium', 'VIP'),
                    const SizedBox(width: 10),
                    Container(
                      width: 1,
                      height: 16,
                      color: theme.colorScheme.outlineVariant
                          .withValues(alpha: 0.4),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Show:',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.outline,
                      ),
                    ),
                    const SizedBox(width: 6),
                    for (final limit in [5, 10, 20]) ...[
                      _buildLimitPill(limit),
                      const SizedBox(width: 4),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 14),

            // Telemetry Status Notice (if zero completions recorded yet)
            if (!hasCompletions && _catalogViewMode != 'needs_love')
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.blue.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded,
                        size: 20, color: Colors.blue.shade700),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'No completion telemetry has been reported yet from mobile players (collection: pixel_art/${flavor.id}/stats). Showing catalog entries by default sort order.',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.blue.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // 5. Artwork Cards Leaderboard
            if (topItems.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Column(
                    children: [
                      Icon(Icons.photo_library_outlined,
                          size: 36, color: theme.colorScheme.outline),
                      const SizedBox(height: 8),
                      Text(
                        _catalogViewMode == 'needs_love'
                            ? 'Great news! All artworks in this filter have been completed at least once.'
                            : 'No artworks found for this filter.',
                        style: TextStyle(color: theme.colorScheme.outline),
                      ),
                    ],
                  ),
                ),
              )
            else
              for (int index = 0; index < topItems.length; index++) ...[
                Builder(
                  builder: (context) {
                    final entry = topItems[index];
                    final completions = d.stats[entry.art.id] ?? 0;
                    final rank = index + 1;
                    final relativePercent = maxCompletions > 0
                        ? completions / maxCompletions
                        : 0.0;
                    final totalPercent = d.totalCompletions > 0
                        ? (completions / d.totalCompletions * 100)
                        : 0.0;

                    return _buildTrendingRow(
                      context,
                      entry: entry,
                      rank: rank,
                      completions: completions,
                      relativePercent: relativePercent,
                      totalPercent: totalPercent,
                      gemStyle: flavor.gemStyle,
                      isMobile: isMobile,
                    );
                  },
                ),
              ],
          ],
        ),
      ),
    );
  }

  Widget _buildMetricTile({
    required IconData icon,
    required Color accent,
    required String label,
    required String value,
  }) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 14, color: accent),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: theme.colorScheme.outline,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeTabChip({
    required String mode,
    required String label,
    required Color accentColor,
  }) {
    final isSelected = _catalogViewMode == mode;
    final theme = Theme.of(context);

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => setState(() => _catalogViewMode = mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? accentColor.withValues(alpha: 0.16)
              : theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? accentColor
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? accentColor : theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _buildFilterPill(String filter, String label) {
    final isSelected = _trendingFilter == filter;
    final theme = Theme.of(context);

    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => setState(() => _trendingFilter = filter),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected
              ? theme.colorScheme.primary.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: isSelected
              ? Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: 0.45))
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected
                ? theme.colorScheme.primary
                : theme.colorScheme.outline,
          ),
        ),
      ),
    );
  }

  Widget _buildLimitPill(int limit) {
    final isSelected = _trendingLimit == limit;
    final theme = Theme.of(context);

    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => setState(() => _trendingLimit = limit),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected
              ? theme.colorScheme.primary.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: isSelected
              ? Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: 0.45))
              : null,
        ),
        child: Text(
          '$limit',
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected
                ? theme.colorScheme.primary
                : theme.colorScheme.outline,
          ),
        ),
      ),
    );
  }

  Widget _buildTrendingRow(
    BuildContext context, {
    required CatalogEntry entry,
    required int rank,
    required int completions,
    required double relativePercent,
    required double totalPercent,
    required bool gemStyle,
    required bool isMobile,
  }) {
    final theme = Theme.of(context);
    final art = entry.art;
    final estMinutes = (art.totalCells / 40).clamp(2, 60).round();
    final isTop3 = rank <= 3 && _catalogViewMode != 'needs_love';

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isTop3
              ? Colors.amber.withValues(alpha: 0.35)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
          width: isTop3 ? 1.2 : 1.0,
        ),
      ),
      color: isTop3
          ? Colors.amber.withValues(alpha: 0.03)
          : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.2),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Primary Row: [Rank] [Thumbnail] [Title & Meta] [Completions Pill]
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Rank Badge
                _buildRankBadge(rank),
                const SizedBox(width: 10),

                // Artwork Thumbnail
                Tooltip(
                  message: 'Tap to enlarge artwork',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => ArtworkPreviewDialog.show(
                      context,
                      art: art,
                      gemStyle: gemStyle,
                      subtitle:
                          '${entry.isBundled ? "Bundled" : "Remote"} • ${entry.category} • 🔥 $completions completions',
                    ),
                    child: Container(
                      width: 44,
                      height: 44,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant
                              .withValues(alpha: 0.4),
                        ),
                      ),
                      child: Center(
                        child: ArtPreview(
                          art: art,
                          gemStyle: gemStyle,
                          size: 38,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),

                // Title, Tier, & Concise Metadata
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              _formatArtTitle(art),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          _buildTierChip(entry),
                          if (art.diamondCost != null &&
                              art.diamondCost! > 0) ...[
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '💎 ${art.unlockDiamondCost}',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.amber.shade900,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${entry.category} • ${art.gridWidth}×${art.gridHeight} • ⭐ Diff ${art.difficulty} • ~${estMinutes}m',
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.outline,
                          fontWeight: FontWeight.w500,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                // Completions Count Pill
                _buildCompletionsPill(completions),
              ],
            ),

            const SizedBox(height: 10),

            // 2. Volume bar comparing to #1 with percentage share
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: relativePercent,
                      minHeight: 4,
                      backgroundColor: theme
                          .colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.4),
                      color: rank == 1
                          ? Colors.amber.shade700
                          : Colors.deepOrange.shade500,
                    ),
                  ),
                ),
                if (totalPercent > 0) ...[
                  const SizedBox(width: 8),
                  Text(
                    '${totalPercent.toStringAsFixed(1)}% share',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ],
              ],
            ),

            const SizedBox(height: 10),

            // 3. Touch-Friendly Action Buttons Row (Equal width, clear labels, distinct colors)
            Row(
              children: [
                Expanded(
                  child: _buildActionBtn(
                    icon: Icons.zoom_in_rounded,
                    label: 'Preview',
                    color: theme.colorScheme.primary,
                    onTap: () => ArtworkPreviewDialog.show(
                      context,
                      art: art,
                      gemStyle: gemStyle,
                      subtitle:
                          '${entry.isBundled ? "Bundled" : "Remote"} • ${entry.category} • 🔥 $completions completions',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildActionBtn(
                    icon: Icons.today_rounded,
                    label: 'Daily Pixel',
                    color: Colors.blue.shade700,
                    onTap: () => _scheduleAsDailyPick(context, entry),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildActionBtn(
                    icon: Icons.notifications_active_rounded,
                    label: 'Push Alert',
                    color: Colors.amber.shade800,
                    onTap: () => _showPushNotificationDialog(context, entry),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRankBadge(int rank) {
    if (_catalogViewMode == 'needs_love') {
      return Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: Colors.pink.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.pink.withValues(alpha: 0.3)),
        ),
        child: const Icon(Icons.favorite_border_rounded,
            size: 15, color: Colors.pink),
      );
    }

    final (color, bg, icon) = switch (rank) {
      1 => (
          Colors.amber.shade900,
          LinearGradient(
              colors: [Colors.amber.shade400, Colors.amber.shade200]),
          Icons.emoji_events_rounded,
        ),
      2 => (
          Colors.blueGrey.shade800,
          LinearGradient(
              colors: [Colors.grey.shade400, Colors.grey.shade200]),
          Icons.military_tech_rounded,
        ),
      3 => (
          Colors.brown.shade800,
          LinearGradient(
              colors: [Colors.orange.shade300, Colors.orange.shade100]),
          Icons.workspace_premium_rounded,
        ),
      _ => (
          null,
          null,
          null,
        ),
    };

    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        gradient: bg,
        color: bg == null
            ? Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withValues(alpha: 0.45)
            : null,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color != null
              ? color.withValues(alpha: 0.4)
              : Theme.of(context)
                  .colorScheme
                  .outlineVariant
                  .withValues(alpha: 0.3),
        ),
      ),
      child: Center(
        child: icon != null
            ? Icon(icon, size: 15, color: color)
            : Text(
                '#$rank',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
      ),
    );
  }

  Widget _buildTierChip(CatalogEntry entry) {
    if (entry.isPremium) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
        decoration: BoxDecoration(
          color: Colors.amber.shade100,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: Colors.amber.shade600, width: 0.8),
        ),
        child: Text(
          'VIP',
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.bold,
            color: Colors.amber.shade900,
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: Colors.teal.shade50,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.teal.shade400, width: 0.8),
      ),
      child: Text(
        'FREE',
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.bold,
          color: Colors.teal.shade800,
        ),
      ),
    );
  }

  Widget _buildCompletionsPill(int completions) {
    final isZero = completions == 0;
    final color = isZero ? Colors.pink : Colors.deepOrange;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isZero
                ? Icons.favorite_border_rounded
                : Icons.local_fire_department_rounded,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            isZero ? '0' : '$completions',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }


  Widget _buildDifficultyAnalyticsCard(
      BuildContext context, _DashboardData d, bool isMobile) {
    final theme = Theme.of(context);
    final totalCompletions = d.totalCompletions;

    final diffMetadata = [
      (1, 'Beginner', Colors.green.shade600, '⭐'),
      (2, 'Easy', Colors.teal.shade600, '⭐⭐'),
      (3, 'Medium', Colors.amber.shade700, '⭐⭐⭐'),
      (4, 'Hard', Colors.deepOrange.shade600, '⭐⭐⭐⭐'),
      (5, 'Master', Colors.purple.shade600, '⭐⭐⭐⭐⭐'),
    ];

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.indigo.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.auto_graph_rounded,
                    size: 20,
                    color: Colors.indigo,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Difficulty & Engagement Curve',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Completions volume & catalog spread across difficulty tiers',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            for (final (diff, label, color, stars) in diffMetadata) ...[
              Builder(
                builder: (context) {
                  final count = d.difficultyCounts[diff] ?? 0;
                  final completions = d.difficultyCompletions[diff] ?? 0;
                  final catalogPct = d.totalCount > 0
                      ? (count / d.totalCount * 100).round()
                      : 0;
                  final completionPct = totalCompletions > 0
                      ? (completions / totalCompletions * 100).round()
                      : 0;
                  final avgPerArt = count > 0
                      ? (completions / count).toStringAsFixed(1)
                      : '0';

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: color.withValues(alpha: 0.3)),
                              ),
                              child: Text(
                                '$stars Diff $diff',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: color,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              label,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                            const Spacer(),
                            Text(
                              '🔥 $completions plays ($completionPct%)',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: completions > 0
                                    ? color
                                    : theme.colorScheme.outline,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '• $count arts ($catalogPct%)',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: theme.colorScheme.outline),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: totalCompletions > 0
                                      ? completions / totalCompletions
                                      : 0,
                                  minHeight: 6,
                                  backgroundColor: theme
                                      .colorScheme.surfaceContainerHighest
                                      .withValues(alpha: 0.4),
                                  color: color,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              '~$avgPerArt plays/art',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.indigo.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.indigo.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.insights_rounded,
                      size: 16, color: Colors.indigo),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      d.sweetSpotDifficulty != null
                          ? 'Sweet Spot: Diff ${d.sweetSpotDifficulty!.difficulty} drives the highest engagement (${d.sweetSpotDifficulty!.completions} completions). Focus catalog additions around this difficulty tier.'
                          : 'No completion telemetry recorded yet across difficulty tiers.',
                      style: const TextStyle(fontSize: 11, color: Colors.indigo),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonetizationInsightsCard(
      BuildContext context, _DashboardData d, bool isMobile) {
    final theme = Theme.of(context);
    final totalPlays = d.totalCompletions;
    final freePct = totalPlays > 0
        ? (d.freeCompletions / totalPlays * 100).round()
        : 0;
    final vipPct = totalPlays > 0
        ? (d.premiumCompletions / totalPlays * 100).round()
        : 0;
    final premiumArtPct = d.totalCount > 0
        ? (d.premiumCount / d.totalCount * 100).round()
        : 0;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.diamond_rounded,
                    size: 20,
                    color: Colors.amber.shade800,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Monetization & Economy Health',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Free vs VIP user completions & diamond virtual economy sinks',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Free vs VIP Split Progress Bar
            Text(
              'Free vs VIP Completion Share',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: [
                    if (d.freeCompletions > 0 || totalPlays == 0)
                      Expanded(
                        flex: d.freeCompletions > 0 ? d.freeCompletions : 1,
                        child: Container(color: Colors.teal.shade600),
                      ),
                    if (d.premiumCompletions > 0)
                      Expanded(
                        flex: d.premiumCompletions,
                        child: Container(color: Colors.amber.shade700),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                        radius: 4, backgroundColor: Colors.teal.shade600),
                    const SizedBox(width: 6),
                    Text(
                      'Free: ${d.freeCompletions} ($freePct%)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.teal.shade700,
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                        radius: 4, backgroundColor: Colors.amber.shade700),
                    const SizedBox(width: 6),
                    Text(
                      'VIP: ${d.premiumCompletions} ($vipPct%)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.amber.shade900,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Economy Stat Tiles
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: Colors.amber.withValues(alpha: 0.25)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.diamond_outlined,
                                size: 16, color: Colors.amber.shade800),
                            const SizedBox(width: 4),
                            Text(
                              'Diamond Sunk',
                              style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.amber.shade900,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${d.estimatedDiamondsSunk} 💎',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.amber.shade900),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Virtual economy unlocks',
                          style: TextStyle(
                              fontSize: 10, color: theme.colorScheme.outline),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.teal.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: Colors.teal.withValues(alpha: 0.25)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.workspace_premium_rounded,
                                size: 16, color: Colors.teal.shade800),
                            const SizedBox(width: 4),
                            Text(
                              'VIP Catalog',
                              style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.teal.shade800,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${d.premiumCount} / ${d.totalCount}',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.teal.shade800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$premiumArtPct% catalog monetized',
                          style: TextStyle(
                              fontSize: 10, color: theme.colorScheme.outline),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Quick Actions Links
            Row(
              children: [
                if (widget.onNavigate != null) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact),
                      onPressed: () => widget.onNavigate!(5),
                      icon: const Icon(Icons.diamond_rounded, size: 14),
                      label: const Text('Diamond Shop'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact),
                      onPressed: () => widget.onNavigate!(6),
                      icon: const Icon(Icons.workspace_premium_rounded,
                          size: 14),
                      label: const Text('VIP Pass'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Distinct hues cycled across category bars.
const _categoryBarColors = [
  Color(0xFF8A2BE2),
  Color(0xFF1E88E5),
  Color(0xFF00897B),
  Color(0xFFF4511E),
  Color(0xFF6D4C41),
  Color(0xFF3949AB),
  Color(0xFFC0CA33),
  Color(0xFFD81B60),
];

class _DashboardData {
  final int? catalogVersion;
  final int totalCount;
  final int bundledCount;
  final int remoteCount;
  final int hiddenCount;
  final int premiumCount;
  final Map<String, int> categoryCounts;
  final Map<String, DateTime?> configUpdated;
  final Map<String, int> stats;
  final List<CatalogEntry> catalog;
  final int totalCompletions;
  final Map<String, int> categoryCompletions;
  final Map<int, int> difficultyCounts;
  final Map<int, int> difficultyCompletions;
  final int freeCompletions;
  final int premiumCompletions;
  final int estimatedDiamondsSunk;

  const _DashboardData({
    required this.catalogVersion,
    required this.totalCount,
    required this.bundledCount,
    required this.remoteCount,
    required this.hiddenCount,
    required this.premiumCount,
    required this.categoryCounts,
    required this.configUpdated,
    required this.stats,
    required this.catalog,
    required this.totalCompletions,
    required this.categoryCompletions,
    required this.difficultyCounts,
    required this.difficultyCompletions,
    required this.freeCompletions,
    required this.premiumCompletions,
    required this.estimatedDiamondsSunk,
  });

  int get completedArtworksCount {
    var count = 0;
    for (final entry in catalog) {
      if ((stats[entry.art.id] ?? 0) > 0) count++;
    }
    return count;
  }

  int get unplayedArtworksCount {
    var count = 0;
    for (final entry in catalog) {
      if (!entry.hidden && (stats[entry.art.id] ?? 0) == 0) count++;
    }
    return count;
  }

  ({String category, int completions})? get topCompletedCategory {
    if (categoryCompletions.isEmpty) return null;
    var bestCat = '';
    var bestCount = -1;
    for (final entry in categoryCompletions.entries) {
      if (entry.value > bestCount) {
        bestCount = entry.value;
        bestCat = entry.key;
      }
    }
    return bestCount > 0 ? (category: bestCat, completions: bestCount) : null;
  }

  ({CatalogEntry entry, int completions})? get topCompletedArtwork {
    CatalogEntry? bestEntry;
    var bestCount = -1;
    for (final entry in catalog) {
      final c = stats[entry.art.id] ?? 0;
      if (c > bestCount) {
        bestCount = c;
        bestEntry = entry;
      }
    }
    return (bestEntry != null && bestCount > 0)
        ? (entry: bestEntry, completions: bestCount)
        : null;
  }

  ({int difficulty, int completions})? get sweetSpotDifficulty {
    if (difficultyCompletions.isEmpty) return null;
    var bestDiff = 1;
    var bestCount = -1;
    for (final entry in difficultyCompletions.entries) {
      if (entry.value > bestCount) {
        bestCount = entry.value;
        bestDiff = entry.key;
      }
    }
    return bestCount > 0 ? (difficulty: bestDiff, completions: bestCount) : null;
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color accentColor;
  final double width;
  final bool compact;
  final VoidCallback? onTap;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.accentColor,
    this.width = 200,
    this.compact = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final iconBadge = Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 20, color: accentColor),
    );

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: accentColor.withValues(alpha: 0.3),
          width: 1.2,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: width,
          padding: EdgeInsets.all(compact ? 12 : 16),
          child: compact
              ? Row(
                  children: [
                    iconBadge,
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            value,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            label,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.outline,
                              fontSize: 11,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        iconBadge,
                        CircleAvatar(radius: 3, backgroundColor: accentColor),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      value,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                        fontWeight: FontWeight.w500,
                        fontSize: 12,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
