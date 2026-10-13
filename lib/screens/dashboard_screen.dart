import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/catalog_service.dart';
import '../services/config_service.dart';
import '../state/admin_state.dart';
import '../widgets/flavor_icon.dart';

/// Per-flavor overview: catalog version, artwork counts and when each config
/// doc was last touched. Features quick subsystem navigation and live telemetry.
class DashboardScreen extends StatefulWidget {
  final ValueChanged<int>? onNavigate;
  const DashboardScreen({super.key, this.onNavigate});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<_DashboardData> _future;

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

    try {
      final results = await (
        catalogService.loadCatalogVersion(flavorId),
        catalogService.loadCatalog(flavorId, forceRefresh: forceRefresh),
        configService.lastUpdated(flavorId),
      ).wait;
      version = results.$1;
      catalog = results.$2;
      updated = results.$3;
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
    }

    var bundledCount = 0, hiddenCount = 0, premiumCount = 0;
    final categoryCounts = <String, int>{};
    for (final entry in catalog) {
      if (entry.isBundled) bundledCount++;
      if (entry.hidden) hiddenCount++;
      if (entry.isPremium) premiumCount++;
      categoryCounts[entry.category] = (categoryCounts[entry.category] ?? 0) + 1;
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

              // Quick Subsystem Navigation Hub
              if (widget.onNavigate != null) ...[
                Text(
                  'Quick Management Hub',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.outline,
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildQuickActionPill(
                        context,
                        icon: Icons.photo_library_rounded,
                        label: 'Artworks (${d.totalCount})',
                        color: Colors.blue,
                        onTap: () => widget.onNavigate!(1),
                      ),
                      const SizedBox(width: 8),
                      _buildQuickActionPill(
                        context,
                        icon: Icons.auto_awesome_rounded,
                        label: 'Creator Studio',
                        color: Colors.purple,
                        onTap: () => widget.onNavigate!(2),
                      ),
                      const SizedBox(width: 8),
                      _buildQuickActionPill(
                        context,
                        icon: Icons.diamond_rounded,
                        label: 'Diamond Shop',
                        color: Colors.cyan,
                        onTap: () => widget.onNavigate!(5),
                      ),
                      const SizedBox(width: 8),
                      _buildQuickActionPill(
                        context,
                        icon: Icons.workspace_premium_rounded,
                        label: 'VIP & Subscriptions',
                        color: Colors.amber,
                        onTap: () => widget.onNavigate!(6),
                      ),
                      const SizedBox(width: 8),
                      _buildQuickActionPill(
                        context,
                        icon: Icons.ads_click_rounded,
                        label: 'Ads Control',
                        color: Colors.green,
                        onTap: () => widget.onNavigate!(4),
                      ),
                      const SizedBox(width: 8),
                      _buildQuickActionPill(
                        context,
                        icon: Icons.today_rounded,
                        label: 'Daily Schedule',
                        color: Colors.indigo,
                        onTap: () => widget.onNavigate!(3),
                      ),
                      const SizedBox(width: 8),
                      _buildQuickActionPill(
                        context,
                        icon: Icons.notifications_active_rounded,
                        label: 'Push Alerts',
                        color: Colors.deepOrange,
                        onTap: () => widget.onNavigate!(8),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
              ],

              // Telemetry Stat Cards
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 600;
                  final cardWidth = compact
                      ? (constraints.maxWidth - 12) / 2
                      : (constraints.maxWidth - (12 * 4)) / 5;

                  final stats = [
                    (
                      Icons.photo_library_rounded,
                      '${d.totalCount}',
                      'Total Artworks',
                      flavor.brandColor,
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
                      Icons.visibility_off_rounded,
                      '${d.hiddenCount}',
                      'Hidden / Drafts',
                      Colors.deepOrange.shade600,
                      () => widget.onNavigate?.call(1),
                    ),
                    (
                      Icons.workspace_premium_rounded,
                      '${d.premiumCount}',
                      'Premium Art',
                      Colors.amber.shade700,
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
                          width: cardWidth.clamp(140.0, 260.0),
                          compact: compact,
                          onTap: onTap,
                        ),
                    ],
                  );
                },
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

  Widget _buildQuickActionPill(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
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

  const _DashboardData({
    required this.catalogVersion,
    required this.totalCount,
    required this.bundledCount,
    required this.remoteCount,
    required this.hiddenCount,
    required this.premiumCount,
    required this.categoryCounts,
    required this.configUpdated,
  });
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
