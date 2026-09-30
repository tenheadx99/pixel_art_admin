import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/catalog_service.dart';
import '../state/admin_state.dart';
import '../widgets/art_preview.dart';

/// Schedule a specific artwork as the Daily Pixel for chosen dates
/// (`daily_schedule/{yyyy-MM-dd}` → artId). Unscheduled days fall back to
/// the app's built-in rotation.
class DailyScheduleScreen extends StatefulWidget {
  const DailyScheduleScreen({super.key});

  @override
  State<DailyScheduleScreen> createState() => _DailyScheduleScreenState();
}

class _DailyScheduleScreenState extends State<DailyScheduleScreen> {
  Map<String, String>? _schedule; // date -> artId
  List<CatalogEntry>? _catalog;
  String? _error;

  String get _flavorId => context.read<AdminState>().flavor.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final service = context.read<CatalogService>();
      final (catalog, schedule) = await (
        service.loadCatalog(_flavorId),
        service.loadSchedule(_flavorId),
      ).wait;
      if (mounted) {
        setState(() {
          _catalog = catalog;
          _schedule = schedule;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  CatalogEntry? _entryFor(String artId) {
    for (final e in _catalog ?? const <CatalogEntry>[]) {
      if (e.art.id == artId) return e;
    }
    return null;
  }

  Future<void> _addEntry() async {
    final catalog = _catalog;
    if (catalog == null || catalog.isEmpty) return;
    final service = context.read<CatalogService>();

    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;

    final selectable =
        catalog.where((e) => !e.hidden).toList();
    final flavor = context.read<AdminState>().flavor;
    final artId = await _ArtworkPickerDialog.show(
      context,
      date: date,
      selectable: selectable,
      gemStyle: flavor.gemStyle,
    );
    if (artId == null) return;

    try {
      await service.saveScheduleEntry(
          _flavorId, CatalogService.dateKey(date), artId);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  Future<void> _delete(String date) async {
    try {
      await context.read<CatalogService>().deleteScheduleEntry(_flavorId, date);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final flavor = context.watch<AdminState>().flavor;
    final isMobile = MediaQuery.of(context).size.width < 768;
    if (_error != null) return Center(child: Text('Failed to load: $_error'));
    final schedule = _schedule;
    if (schedule == null || _catalog == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(isMobile ? 16 : 24, isMobile ? 16 : 24, isMobile ? 16 : 24, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  isMobile ? 'Daily Pixel' : '${flavor.displayName} — Daily Pixel schedule',
                  style: isMobile
                      ? Theme.of(context).textTheme.titleLarge
                      : Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              FilledButton.icon(
                onPressed: _addEntry,
                icon: const Icon(Icons.event_available_rounded),
                label: Text(isMobile ? 'Schedule' : 'Schedule a day'),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(isMobile ? 16 : 24, 8, isMobile ? 16 : 24, 0),
          child: Text(
            'Unscheduled days use the app\'s automatic rotation. Great for '
            'holidays and themed days.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (schedule.isEmpty)
          const Expanded(
            child: Center(child: Text('Nothing scheduled — rotation applies.')),
          )
        else
          Expanded(
            child: ListView(
              padding: EdgeInsets.all(isMobile ? 16 : 24),
              children: [
                for (final entry in schedule.entries)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: _entryFor(entry.value) == null
                          ? const Icon(Icons.broken_image_rounded)
                          : ArtPreview(
                              art: _entryFor(entry.value)!.art,
                              gemStyle: flavor.gemStyle,
                              size: 48,
                            ),
                      title: Text(entry.key),
                      subtitle: Text(
                        _entryFor(entry.value)?.art.name ??
                            '${entry.value} (not in catalog!)',
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove (rotation applies again)',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () => _delete(entry.key),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ArtworkPickerDialog extends StatefulWidget {
  final DateTime date;
  final List<CatalogEntry> selectable;
  final bool gemStyle;

  const _ArtworkPickerDialog({
    required this.date,
    required this.selectable,
    required this.gemStyle,
  });

  static Future<String?> show(
    BuildContext context, {
    required DateTime date,
    required List<CatalogEntry> selectable,
    required bool gemStyle,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => _ArtworkPickerDialog(
        date: date,
        selectable: selectable,
        gemStyle: gemStyle,
      ),
    );
  }

  @override
  State<_ArtworkPickerDialog> createState() => _ArtworkPickerDialogState();
}

class _ArtworkPickerDialogState extends State<_ArtworkPickerDialog> {
  String _query = '';
  String _selectedCategory = 'All';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = [
      'All',
      ...{for (final e in widget.selectable) e.category}
    ];

    final filtered = widget.selectable.where((e) {
      if (_selectedCategory != 'All' && e.category != _selectedCategory) {
        return false;
      }
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        final matchesName = e.art.name.toLowerCase().contains(q);
        final matchesId = e.art.id.toLowerCase().contains(q);
        final matchesCat = e.category.toLowerCase().contains(q);
        if (!matchesName && !matchesId && !matchesCat) return false;
      }
      return true;
    }).toList();

    return AlertDialog(
      title: Text('Daily Pixel for ${CatalogService.dateKey(widget.date)}'),
      content: SizedBox(
        width: 520,
        height: 520,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                hintText: 'Search by artwork name or ID...',
                prefixIcon: Icon(Icons.search_rounded, size: 20),
                isDense: true,
              ),
              onChanged: (val) => setState(() => _query = val.trim()),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final cat in categories)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(cat, style: const TextStyle(fontSize: 12)),
                        selected: _selectedCategory == cat,
                        onSelected: (selected) {
                          if (selected) {
                            setState(() => _selectedCategory = cat);
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Divider(height: 1),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        'No matching artworks found',
                        style: TextStyle(color: theme.colorScheme.outline),
                      ),
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, i) {
                        final entry = filtered[i];
                        return ListTile(
                          leading: ArtPreview(
                            art: entry.art,
                            size: 42,
                            gemStyle: widget.gemStyle,
                          ),
                          title: Text(entry.art.name),
                          subtitle: Text(
                            '${entry.category} • ${entry.art.gridWidth}x${entry.art.gridHeight}',
                            style: theme.textTheme.bodySmall,
                          ),
                          trailing: entry.isPremium
                              ? const Icon(Icons.diamond_rounded,
                                  size: 16, color: Colors.amber)
                              : null,
                          onTap: () => Navigator.pop(context, entry.art.id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
