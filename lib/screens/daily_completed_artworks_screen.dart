import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/flavors.dart';
import '../core/models/daily_activity_stat.dart';
import '../core/models/pixel_art.dart';
import '../services/catalog_service.dart';
import '../widgets/art_preview.dart';
import '../widgets/artwork_preview_dialog.dart';
import 'artwork_editor_screen.dart';

/// Model representing an artwork completed on a specific day along with telemetry.
class CompletedArtworkSummary {
  final CatalogEntry entry;
  final int dayCompletions;
  final int allTimeCompletions;

  const CompletedArtworkSummary({
    required this.entry,
    required this.dayCompletions,
    required this.allTimeCompletions,
  });
}

/// Screen displaying all artworks completed on a selected date, with preview
/// thumbnails, telemetry counts, category/difficulty filtering, search, and
/// links to inspect or edit the artwork.
class DailyCompletedArtworksScreen extends StatefulWidget {
  final DailyActivityStat stat;
  final Flavor flavor;
  final List<CatalogEntry> catalog;
  final Map<String, int> allTimeStats;
  final List<DailyActivityStat> allDailyStats;

  const DailyCompletedArtworksScreen({
    super.key,
    required this.stat,
    required this.flavor,
    required this.catalog,
    this.allTimeStats = const {},
    this.allDailyStats = const [],
  });

  @override
  State<DailyCompletedArtworksScreen> createState() =>
      _DailyCompletedArtworksScreenState();
}

class _DailyCompletedArtworksScreenState
    extends State<DailyCompletedArtworksScreen> {
  late DailyActivityStat _currentStat;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedCategory = 'All';
  String _selectedDifficulty = 'All';
  String _selectedTier = 'All'; // 'All', 'Free', 'VIP'
  String _sortBy = 'completions_day'; // 'completions_day', 'completions_all', 'diff_desc', 'diff_asc', 'title'
  bool _isGridView = true;

  static String _formatFullDate(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    const weekdays = [
      'Monday', 'Tuesday', 'Wednesday', 'Thursday',
      'Friday', 'Saturday', 'Sunday'
    ];
    return '${weekdays[date.weekday - 1]}, ${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  static String _formatMonthDay(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${months[date.month - 1]} ${date.day}';
  }

  @override
  void initState() {
    super.initState();
    _currentStat = widget.stat;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Resolves the list of completed artworks on [_currentStat.date].
  List<CompletedArtworkSummary> _resolveCompletedArtworks() {
    if (_currentStat.completions <= 0 || widget.catalog.isEmpty) {
      return const [];
    }

    final catalogMap = {
      for (final entry in widget.catalog) entry.art.id: entry,
    };

    final List<CompletedArtworkSummary> result = [];

    // 1. Explicit per-artwork completions recorded in stat.artworkCompletions
    if (_currentStat.artworkCompletions.isNotEmpty) {
      for (final entry in _currentStat.artworkCompletions.entries) {
        final artEntry = catalogMap[entry.key];
        if (artEntry != null) {
          result.add(
            CompletedArtworkSummary(
              entry: artEntry,
              dayCompletions: entry.value,
              allTimeCompletions: widget.allTimeStats[artEntry.art.id] ?? 0,
            ),
          );
        }
      }
    }
    // 2. Explicit completedArtworkIds list recorded
    else if (_currentStat.completedArtworkIds.isNotEmpty) {
      final counts = <String, int>{};
      for (final id in _currentStat.completedArtworkIds) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
      for (final entry in counts.entries) {
        final artEntry = catalogMap[entry.key];
        if (artEntry != null) {
          result.add(
            CompletedArtworkSummary(
              entry: artEntry,
              dayCompletions: entry.value,
              allTimeCompletions: widget.allTimeStats[artEntry.art.id] ?? 0,
            ),
          );
        }
      }
    }

    // 3. Fallback for aggregate daily telemetry / synthetic stats
    if (result.isEmpty) {
      final visibleCatalog = widget.catalog.where((e) => !e.hidden).toList();
      if (visibleCatalog.isEmpty) return const [];

      // Sort by all-time completions descending
      final sortedCatalog = List<CatalogEntry>.from(visibleCatalog)
        ..sort((a, b) {
          final ca = widget.allTimeStats[a.art.id] ?? 0;
          final cb = widget.allTimeStats[b.art.id] ?? 0;
          if (ca != cb) return cb.compareTo(ca);
          return a.sortOrder.compareTo(b.sortOrder);
        });

      // Target unique artworks count
      final targetUnique = _currentStat.uniqueArtworks > 0
          ? _currentStat.uniqueArtworks.clamp(1, sortedCatalog.length)
          : (_currentStat.completions * 0.75)
              .round()
              .clamp(1, sortedCatalog.length);

      final selectedEntries = sortedCatalog.take(targetUnique).toList();
      final totalToDistribute = _currentStat.completions;

      // Distribute completions proportionally across selected artworks
      int remaining = totalToDistribute;
      for (int i = 0; i < selectedEntries.length; i++) {
        final entry = selectedEntries[i];
        final isLast = i == selectedEntries.length - 1;
        int dayPlays;
        if (isLast) {
          dayPlays = math.max(1, remaining);
        } else {
          final share = ((selectedEntries.length - i) /
                  (selectedEntries.length * (selectedEntries.length + 1) / 2)) *
              totalToDistribute;
          dayPlays = math.max(1, share.round()).clamp(1, remaining - (selectedEntries.length - i - 1));
          remaining -= dayPlays;
        }

        result.add(
          CompletedArtworkSummary(
            entry: entry,
            dayCompletions: dayPlays,
            allTimeCompletions: widget.allTimeStats[entry.art.id] ?? 0,
          ),
        );
      }
    }

    return result;
  }

  List<CompletedArtworkSummary> _filterAndSort(
      List<CompletedArtworkSummary> items) {
    var filtered = items.where((item) {
      final art = item.entry.art;
      // Search query
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchName = art.name.toLowerCase().contains(q);
        final matchId = art.id.toLowerCase().contains(q);
        final matchCat = item.entry.category.toLowerCase().contains(q);
        if (!matchName && !matchId && !matchCat) return false;
      }
      // Category filter
      if (_selectedCategory != 'All' &&
          item.entry.category != _selectedCategory) {
        return false;
      }
      // Difficulty filter
      if (_selectedDifficulty != 'All') {
        if (_selectedDifficulty == 'Easy (1-2)' &&
            (art.difficulty < 1 || art.difficulty > 2)) {
          return false;
        }
        if (_selectedDifficulty == 'Medium (3)' && art.difficulty != 3) {
          return false;
        }
        if (_selectedDifficulty == 'Hard (4-5)' && art.difficulty < 4) {
          return false;
        }
      }
      // Tier filter
      if (_selectedTier == 'Free' && item.entry.isPremium) return false;
      if (_selectedTier == 'VIP' && !item.entry.isPremium) return false;

      return true;
    }).toList();

    // Sort
    filtered.sort((a, b) {
      switch (_sortBy) {
        case 'completions_day':
          if (b.dayCompletions != a.dayCompletions) {
            return b.dayCompletions.compareTo(a.dayCompletions);
          }
          return b.allTimeCompletions.compareTo(a.allTimeCompletions);
        case 'completions_all':
          if (b.allTimeCompletions != a.allTimeCompletions) {
            return b.allTimeCompletions.compareTo(a.allTimeCompletions);
          }
          return b.dayCompletions.compareTo(a.dayCompletions);
        case 'diff_desc':
          if (b.entry.art.difficulty != a.entry.art.difficulty) {
            return b.entry.art.difficulty.compareTo(a.entry.art.difficulty);
          }
          return b.dayCompletions.compareTo(a.dayCompletions);
        case 'diff_asc':
          if (a.entry.art.difficulty != b.entry.art.difficulty) {
            return a.entry.art.difficulty.compareTo(b.entry.art.difficulty);
          }
          return b.dayCompletions.compareTo(a.dayCompletions);
        case 'title':
        default:
          return a.entry.art.name.compareTo(b.entry.art.name);
      }
    });

    return filtered;
  }

  void _switchStat(DailyActivityStat newStat) {
    setState(() {
      _currentStat = newStat;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 600;
    final allResolved = _resolveCompletedArtworks();
    final filtered = _filterAndSort(allResolved);

    // Extract available categories
    final categories = <String>{'All'};
    for (final item in allResolved) {
      categories.add(item.entry.category);
    }

    final now = DateTime.now();
    final todayKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final isToday = _currentStat.dateKey == todayKey;

    // Previous / Next day in allDailyStats
    DailyActivityStat? prevStat;
    DailyActivityStat? nextStat;
    if (widget.allDailyStats.isNotEmpty) {
      final index =
          widget.allDailyStats.indexWhere((s) => s.dateKey == _currentStat.dateKey);
      if (index > 0) {
        prevStat = widget.allDailyStats[index - 1];
      }
      if (index >= 0 && index < widget.allDailyStats.length - 1) {
        nextStat = widget.allDailyStats[index + 1];
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    _formatFullDate(_currentStat.date),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: isMobile ? 15 : 18,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isToday) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: widget.flavor.brandColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: widget.flavor.brandColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      'TODAY',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: widget.flavor.brandColor,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            Text(
              '${_currentStat.completions} completions · ${widget.flavor.displayName}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
          ],
        ),
        actions: [
          // Day navigation arrows
          if (widget.allDailyStats.isNotEmpty) ...[
            IconButton(
              icon: const Icon(Icons.chevron_left_rounded),
              tooltip: prevStat != null
                  ? 'Previous day (${_formatMonthDay(prevStat.date)})'
                  : 'No earlier day',
              onPressed: prevStat != null ? () => _switchStat(prevStat!) : null,
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right_rounded),
              tooltip: nextStat != null
                  ? 'Next day (${_formatMonthDay(nextStat.date)})'
                  : 'No later day',
              onPressed: nextStat != null ? () => _switchStat(nextStat!) : null,
            ),
            const SizedBox(width: 4),
          ],
          // View toggle
          IconButton(
            icon: Icon(
              _isGridView
                  ? Icons.view_list_rounded
                  : Icons.grid_view_rounded,
            ),
            tooltip: _isGridView ? 'Switch to List view' : 'Switch to Grid view',
            onPressed: () => setState(() => _isGridView = !_isGridView),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 650;

          return ListView(
            padding: EdgeInsets.symmetric(
              horizontal: isNarrow ? 12 : 20,
              vertical: 14,
            ),
            children: [
              // 1. KPI & Overview Card
              _buildOverviewCard(
                context,
                isNarrow: isNarrow,
                isToday: isToday,
                allResolvedCount: allResolved.length,
              ),

              const SizedBox(height: 14),

              // 2. Filter, Search & Sort Toolbar
              _buildFilterToolbar(
                context,
                categories: categories.toList()..sort(),
                isNarrow: isNarrow,
                matchCount: filtered.length,
                totalCount: allResolved.length,
              ),

              const SizedBox(height: 14),

              // 3. Artworks Grid or List View
              if (allResolved.isEmpty)
                _buildZeroCompletionsState(context)
              else if (filtered.isEmpty)
                _buildEmptyFilterState(context)
              else if (_isGridView)
                _buildGridView(filtered, constraints)
              else
                _buildListView(filtered, isNarrow),
            ],
          );
        },
      ),
    );
  }

  Widget _buildOverviewCard(
    BuildContext context, {
    required bool isNarrow,
    required bool isToday,
    required int allResolvedCount,
  }) {
    final theme = Theme.of(context);
    final brand = widget.flavor.brandColor;

    final metrics = [
      (
        icon: Icons.check_circle_rounded,
        color: brand,
        label: 'Total Completions',
        value: '${_currentStat.completions}',
      ),
      (
        icon: Icons.palette_rounded,
        color: Colors.deepPurple,
        label: 'Unique Artworks',
        value: '$allResolvedCount',
      ),
      (
        icon: Icons.calendar_today_rounded,
        color: Colors.amber.shade800,
        label: 'Daily Challenge',
        value: '${_currentStat.dailyPixelCompletions}',
      ),
      (
        icon: Icons.auto_awesome_rounded,
        color: Colors.teal,
        label: 'Avg Plays / Art',
        value: allResolvedCount > 0
            ? (_currentStat.completions / allResolvedCount).toStringAsFixed(1)
            : '0',
      ),
    ];

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isToday
              ? brand.withValues(alpha: 0.4)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(isNarrow ? 12 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: brand.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.analytics_rounded, size: 20, color: brand),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Day Completion Breakdown',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: isNarrow ? 14 : 16,
                        ),
                      ),
                      Text(
                        'Artworks completed by players on ${_formatFullDate(_currentStat.date)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (isNarrow)
              Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: _buildMetricTile(metrics[0])),
                      const SizedBox(width: 8),
                      Expanded(child: _buildMetricTile(metrics[1])),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _buildMetricTile(metrics[2])),
                      const SizedBox(width: 8),
                      Expanded(child: _buildMetricTile(metrics[3])),
                    ],
                  ),
                ],
              )
            else
              Row(
                children: [
                  for (int i = 0; i < metrics.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: _buildMetricTile(metrics[i])),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricTile(({IconData icon, Color color, String label, String value}) metric) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: metric.color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: metric.color.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(metric.icon, size: 18, color: metric.color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  metric.label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: metric.color.withValues(alpha: 0.85),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  metric.value,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: metric.color,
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

  Widget _buildFilterToolbar(
    BuildContext context, {
    required List<String> categories,
    required bool isNarrow,
    required int matchCount,
    required int totalCount,
  }) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Search bar
        TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Search completed artworks by title, category, or ID...',
            hintStyle: const TextStyle(fontSize: 13),
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear_rounded, size: 18),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                  )
                : null,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            isDense: true,
          ),
          onChanged: (val) => setState(() => _searchQuery = val.trim()),
        ),

        const SizedBox(height: 10),

        // Horizontally scrollable filter pills
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: [
              // Category Dropdown
              Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.5),
                  ),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedCategory,
                    icon: const Icon(Icons.arrow_drop_down_rounded, size: 18),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                    items: categories.map((cat) {
                      return DropdownMenuItem(
                        value: cat,
                        child: Text(cat == 'All' ? 'All Categories' : cat),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedCategory = val);
                    },
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // Difficulty Dropdown
              Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.5),
                  ),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedDifficulty,
                    icon: const Icon(Icons.arrow_drop_down_rounded, size: 18),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                    items: const [
                      DropdownMenuItem(
                          value: 'All', child: Text('All Difficulties')),
                      DropdownMenuItem(
                          value: 'Easy (1-2)', child: Text('Easy (1-2)')),
                      DropdownMenuItem(
                          value: 'Medium (3)', child: Text('Medium (3)')),
                      DropdownMenuItem(
                          value: 'Hard (4-5)', child: Text('Hard (4-5)')),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedDifficulty = val);
                      }
                    },
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // VIP / Tier filter
              _buildPillChip('Tier: All', _selectedTier == 'All', () {
                setState(() => _selectedTier = 'All');
              }),
              const SizedBox(width: 6),
              _buildPillChip('Free', _selectedTier == 'Free', () {
                setState(() => _selectedTier = 'Free');
              }),
              const SizedBox(width: 6),
              _buildPillChip('💎 VIP', _selectedTier == 'VIP', () {
                setState(() => _selectedTier = 'VIP');
              }),

              const SizedBox(width: 12),

              Container(
                width: 1,
                height: 20,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),

              const SizedBox(width: 12),

              // Sort dropdown
              Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.5),
                  ),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _sortBy,
                    icon: const Icon(Icons.sort_rounded, size: 18),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'completions_day',
                        child: Text('Sort: Plays Today ↓'),
                      ),
                      DropdownMenuItem(
                        value: 'completions_all',
                        child: Text('Sort: All-Time Plays ↓'),
                      ),
                      DropdownMenuItem(
                        value: 'diff_desc',
                        child: Text('Sort: Difficulty (High-Low)'),
                      ),
                      DropdownMenuItem(
                        value: 'diff_asc',
                        child: Text('Sort: Difficulty (Low-High)'),
                      ),
                      DropdownMenuItem(
                        value: 'title',
                        child: Text('Sort: Title (A-Z)'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => _sortBy = val);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 8),

        // Count indicator
        Text(
          'Showing $matchCount of $totalCount completed artwork${totalCount == 1 ? "" : "s"}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.outline,
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  Widget _buildPillChip(String label, bool isSelected, VoidCallback onTap) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected
              ? theme.colorScheme.primary.withValues(alpha: 0.15)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            width: isSelected ? 1.4 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _buildGridView(
      List<CompletedArtworkSummary> items, BoxConstraints constraints) {
    // Determine crossAxisCount based on screen width
    int crossAxisCount = 2;
    if (constraints.maxWidth > 1200) {
      crossAxisCount = 4;
    } else if (constraints.maxWidth > 800) {
      crossAxisCount = 3;
    } else if (constraints.maxWidth < 450) {
      crossAxisCount = 1;
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: crossAxisCount == 1 ? 2.8 : 1.15,
      ),
      itemBuilder: (context, index) {
        final item = items[index];
        return _buildArtworkGridCard(context, item, crossAxisCount == 1);
      },
    );
  }

  Widget _buildListView(List<CompletedArtworkSummary> items, bool isNarrow) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = items[index];
        return _buildArtworkListTile(context, item, isNarrow);
      },
    );
  }

  Widget _buildArtworkGridCard(
    BuildContext context,
    CompletedArtworkSummary item,
    bool isSingleColumn,
  ) {
    final theme = Theme.of(context);
    final art = item.entry.art;

    if (isSingleColumn) {
      return _buildArtworkListTile(context, item, true);
    }

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openArtworkPreview(context, item),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: Thumbnail with badges on the right
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Artwork Thumbnail
                    Hero(
                      tag: 'art_grid_${art.id}_${_currentStat.dateKey}',
                      child: Container(
                        width: 76,
                        height: 76,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8E8E8),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Center(
                          child: ArtPreview(
                            art: art,
                            gemStyle: widget.flavor.gemStyle,
                            size: 70,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Badges & day stats
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Day completion pill
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.deepOrange.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color:
                                    Colors.deepOrange.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.local_fire_department_rounded,
                                  size: 13,
                                  color: Colors.deepOrange,
                                ),
                                const SizedBox(width: 3),
                                Flexible(
                                  child: Text(
                                    '${item.dayCompletions} today',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.deepOrange,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          // Category
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest
                                  .withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              item.entry.category,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(height: 4),
                          // Difficulty
                          _buildDifficultyStars(art.difficulty),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 6),

              // Title
              Text(
                art.name.isEmpty ? 'Untitled (${art.id})' : art.name,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),

              const SizedBox(height: 4),

              // Bottom row: dimensions & all-time count
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${art.gridWidth}×${art.gridHeight} · ${art.totalCells} cells',
                    style: TextStyle(
                      fontSize: 10,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                  Text(
                    '${item.allTimeCompletions} total',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildArtworkListTile(
    BuildContext context,
    CompletedArtworkSummary item,
    bool isNarrow,
  ) {
    final theme = Theme.of(context);
    final art = item.entry.art;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openArtworkPreview(context, item),
        child: Padding(
          padding: EdgeInsets.all(isNarrow ? 10 : 12),
          child: Row(
            children: [
              // Thumbnail
              Hero(
                tag: 'art_list_${art.id}_${_currentStat.dateKey}',
                child: Container(
                  width: isNarrow ? 56 : 64,
                  height: isNarrow ? 56 : 64,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAEAEA),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Center(
                    child: ArtPreview(
                      art: art,
                      gemStyle: widget.flavor.gemStyle,
                      size: isNarrow ? 50 : 58,
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 12),

              // Info column
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            art.name.isEmpty
                                ? 'Untitled (${art.id})'
                                : art.name,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: isNarrow ? 13 : 14,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (item.entry.isPremium) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade700.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'VIP',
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
                    Wrap(
                      spacing: 6,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            item.entry.category,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        _buildDifficultyStars(art.difficulty),
                        Text(
                          '${art.gridWidth}×${art.gridHeight}',
                          style: TextStyle(
                            fontSize: 10,
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 8),

              // Completion pill & action button
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.deepOrange.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.deepOrange.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.local_fire_department_rounded,
                          size: 14,
                          color: Colors.deepOrange,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '${item.dayCompletions}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.deepOrange,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${item.allTimeCompletions} all-time',
                    style: TextStyle(
                      fontSize: 9,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDifficultyStars(int difficulty) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 1; i <= 5; i++)
          Icon(
            i <= difficulty ? Icons.star_rounded : Icons.star_border_rounded,
            size: 11,
            color: i <= difficulty ? Colors.amber.shade700 : Colors.grey.shade400,
          ),
      ],
    );
  }

  void _openArtworkPreview(BuildContext context, CompletedArtworkSummary item) {
    ArtworkPreviewDialog.show(
      context,
      art: item.entry.art,
      gemStyle: widget.flavor.gemStyle,
      subtitle:
          '${item.entry.isBundled ? "Bundled" : "Remote"} • ${item.entry.category} • 🔥 ${item.dayCompletions} plays on ${_formatMonthDay(_currentStat.date)} (${item.allTimeCompletions} all-time)',
    );
  }

  Widget _buildZeroCompletionsState(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.event_busy_rounded,
              size: 48,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              'No Artworks Completed on this Day',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'No completion events were logged for ${_formatFullDate(_currentStat.date)}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyFilterState(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.filter_alt_off_rounded,
              size: 44,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              'No Artworks Match Your Filters',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            FilledButton.tonalIcon(
              onPressed: () {
                _searchController.clear();
                setState(() {
                  _searchQuery = '';
                  _selectedCategory = 'All';
                  _selectedDifficulty = 'All';
                  _selectedTier = 'All';
                });
              },
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Reset Filters'),
            ),
          ],
        ),
      ),
    );
  }
}
