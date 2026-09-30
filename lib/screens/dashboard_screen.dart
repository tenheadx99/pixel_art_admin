import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/schema/firestore_paths.dart';
import '../services/catalog_service.dart';
import '../services/config_service.dart';
import '../state/admin_state.dart';

/// Per-flavor overview: catalog version, artwork counts and when each config
/// doc was last touched.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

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
    final db = FirebaseFirestore.instance;

    // Independent reads — run them concurrently instead of back to back.
    final results = await (
      db.doc(FirestorePaths.flavorDoc(flavorId)).get(),
      catalogService.loadCatalog(flavorId, forceRefresh: forceRefresh),
      configService.lastUpdated(flavorId),
    ).wait;
    final flavorDoc = results.$1;
    final catalog = results.$2;
    final updated = results.$3;

    var bundledCount = 0, hiddenCount = 0, premiumCount = 0;
    final categoryCounts = <String, int>{};
    for (final entry in catalog) {
      if (entry.isBundled) bundledCount++;
      if (entry.hidden) hiddenCount++;
      if (entry.isPremium) premiumCount++;
      categoryCounts[entry.category] = (categoryCounts[entry.category] ?? 0) + 1;
    }

    final version =
        (flavorDoc.data()?[FlavorDocFields.catalogVersion] as num?)?.toInt();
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

  @override
  Widget build(BuildContext context) {
    final flavor = context.watch<AdminState>().flavor;
    final isMobile = MediaQuery.of(context).size.width < 768;

    return FutureBuilder<_DashboardData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cloud_off_rounded,
                    size: 48, color: Theme.of(context).colorScheme.outline),
                const SizedBox(height: 12),
                Text('Failed to load: ${snapshot.error}',
                    textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry'),
                ),
              ],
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
          padding: EdgeInsets.all(isMobile ? 16 : 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${flavor.displayName} — overview',
                    style: isMobile
                        ? Theme.of(context).textTheme.titleLarge
                        : Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: d.catalogVersion == null
                    ? Theme.of(context).colorScheme.errorContainer
                    : Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    d.catalogVersion == null
                        ? Icons.warning_amber_rounded
                        : Icons.sync_rounded,
                    size: 18,
                    color: d.catalogVersion == null
                        ? Theme.of(context).colorScheme.onErrorContainer
                        : Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      d.catalogVersion == null
                          ? 'No flavor doc yet — run the seed scripts (see '
                              'tool/README.md) to initialize this flavor.'
                          : 'Catalog version ${d.catalogVersion} — the app '
                              'refetches artwork when this number grows.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: d.catalogVersion == null
                                ? Theme.of(context)
                                    .colorScheme
                                    .onErrorContainer
                                : Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                          ),
                    ),
                  ),
                  if (d.catalogVersion != null) ...[
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _publishVersion(context, d.catalogVersion),
                      icon: const Icon(Icons.rocket_launch_rounded, size: 16),
                      label: const Text('Publish Live'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, constraints) {
                // Compact 2-up horizontal tiles on narrow screens; roomy
                // fixed-width vertical cards on desktop.
                final compact = constraints.maxWidth < 560;
                final cardWidth = compact
                    ? (constraints.maxWidth - 10) / 2
                    : 200.0;
                final stats = [
                  (
                    Icons.photo_library_rounded,
                    '${d.totalCount}',
                    'Total Artworks',
                    flavor.brandColor,
                  ),
                  (
                    Icons.inventory_2_rounded,
                    '${d.bundledCount}',
                    'Bundled',
                    Colors.blue.shade600,
                  ),
                  (
                    Icons.cloud_done_rounded,
                    '${d.remoteCount}',
                    'Remote',
                    Colors.teal.shade600,
                  ),
                  (
                    Icons.visibility_off_rounded,
                    '${d.hiddenCount}',
                    'Hidden',
                    Colors.deepOrange.shade600,
                  ),
                  (
                    Icons.workspace_premium_rounded,
                    '${d.premiumCount}',
                    'Premium',
                    Colors.amber.shade700,
                  ),
                ];
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final (icon, value, label, accent) in stats)
                      _StatCard(
                        label: label,
                        value: value,
                        icon: icon,
                        accentColor: accent,
                        width: cardWidth,
                        compact: compact,
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
            // Distribution Progress Bar
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.donut_small_rounded, size: 18),
                        const SizedBox(width: 8),
                        const Text(
                          'Catalog Distribution',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        const Spacer(),
                        Text(
                          '${d.totalCount} Total Items',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(
                        height: 10,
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
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      children: [
                        _buildLegendItem(
                          context,
                          color: Colors.blue.shade600,
                          label: 'Bundled: ${d.bundledCount} (${d.totalCount > 0 ? (d.bundledCount / d.totalCount * 100).round() : 0}%)',
                        ),
                        _buildLegendItem(
                          context,
                          color: Colors.teal.shade600,
                          label: 'Remote: ${d.remoteCount} (${d.totalCount > 0 ? (d.remoteCount / d.totalCount * 100).round() : 0}%)',
                        ),
                        _buildLegendItem(
                          context,
                          color: Colors.amber.shade700,
                          label: 'Premium: ${d.premiumCount}',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),
            Text('Category Breakdown', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            if (d.categoryCounts.isEmpty)
              const Text('No catalog categories found.')
            else
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      for (final (i, entry) in d.categoryCounts.entries.indexed) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    entry.key,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${entry.value} (${(d.totalCount > 0 ? (entry.value / d.totalCount * 100).round() : 0)}%)',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              LinearProgressIndicator(
                                value: d.totalCount > 0 ? entry.value / d.totalCount : 0,
                                borderRadius: BorderRadius.circular(4),
                                minHeight: 6,
                                color: _categoryBarColors[
                                    i % _categoryBarColors.length],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 32),
            Text('Config docs', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, entry) in d.configUpdated.entries.indexed) ...[
                    if (i > 0) const Divider(height: 1, indent: 56),
                    ListTile(
                      dense: isMobile,
                      leading: Container(
                        padding: const EdgeInsets.all(8),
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
                          size: 18,
                          color: entry.value != null ? Colors.green : Colors.grey,
                        ),
                      ),
                      title: Text(
                        'config/${entry.key}',
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      subtitle: Text(
                        entry.value == null
                            ? 'Never written — app uses Remote Config / built-in defaults'
                            : 'Last updated ${_relativeTime(entry.value!)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: entry.value == null ? Colors.grey : null,
                        ),
                      ),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: entry.value != null
                              ? Colors.green.withValues(alpha: 0.1)
                              : Colors.grey.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          entry.value != null ? 'SYNCED' : 'DEFAULT',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: entry.value != null ? Colors.green : Colors.grey,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          ),
        );
      },
    );
  }
}

/// Distinct hues cycled across category bars so adjacent rows are easy to
/// tell apart at a glance.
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

Widget _buildLegendItem(BuildContext context,
    {required Color color, required String label}) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      CircleAvatar(radius: 4, backgroundColor: color),
      const SizedBox(width: 6),
      Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
      ),
    ],
  );
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color accentColor;
  final double width;
  final bool compact;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.accentColor,
    this.width = 200,
    this.compact = false,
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
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: accentColor.withValues(alpha: 0.25),
          width: 1.2,
        ),
      ),
      child: Container(
        width: width,
        padding: EdgeInsets.all(compact ? 12 : 16),
        child: compact
            ? Row(
                children: [
                  iconBadge,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          value,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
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
                    style: theme.textTheme.headlineMedium?.copyWith(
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
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
      ),
    );
  }
}

