import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/flavors.dart';
import '../core/schema/achievements_config.dart';
import '../services/config_service.dart';
import '../state/admin_state.dart';
import '../widgets/flavor_icon.dart';

class AchievementsConfigScreen extends StatefulWidget {
  const AchievementsConfigScreen({super.key});

  @override
  State<AchievementsConfigScreen> createState() => _AchievementsConfigScreenState();
}

class _AchievementsConfigScreenState extends State<AchievementsConfigScreen> {
  bool _loading = true;
  bool _saving = false;

  AchievementsConfig? _originalConfig;
  bool _isEnabled = true;
  List<AchievementItem> _achievements = [];
  String _selectedCategory = 'all';

  String get _flavorId => context.read<AdminState>().flavor.id;
  Flavor get _currentFlavor => context.read<AdminState>().flavor;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final config =
          await context.read<ConfigService>().loadAchievements(_flavorId);
      if (!mounted) return;
      setState(() {
        _originalConfig = config;
        _isEnabled = config.isEnabled;
        _achievements = List.from(config.achievements)
          ..sort((a, b) => a.order.compareTo(b.order));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load achievements: $e')),
      );
    }
  }

  List<AchievementItem> get _filteredAchievements {
    if (_selectedCategory == 'all') return _achievements;
    return _achievements.where((a) => a.category == _selectedCategory).toList();
  }

  bool get _hasUnsavedChanges {
    if (_originalConfig == null) return false;
    if (_isEnabled != _originalConfig!.isEnabled) return true;
    if (_achievements.length != _originalConfig!.achievements.length) return true;
    for (int i = 0; i < _achievements.length; i++) {
      final a = _achievements[i];
      final orig = _originalConfig!.achievements.firstWhere(
        (o) => o.id == a.id,
        orElse: () => const AchievementItem(
          id: '',
          title: '',
          description: '',
          howToUnlock: '',
          metricType: '',
          targetValue: 0,
        ),
      );
      if (orig.id.isEmpty) return true;
      if (a.title != orig.title ||
          a.description != orig.description ||
          a.howToUnlock != orig.howToUnlock ||
          a.metricType != orig.metricType ||
          a.targetValue != orig.targetValue ||
          a.diamondsReward != orig.diamondsReward ||
          a.xpReward != orig.xpReward ||
          a.iconName != orig.iconName ||
          a.colorHex != orig.colorHex ||
          a.category != orig.category ||
          a.isEnabled != orig.isEnabled ||
          a.order != orig.order) {
        return true;
      }
    }
    return false;
  }

  Future<void> _save() async {
    // Normalize order
    final normalized = <AchievementItem>[];
    for (int i = 0; i < _achievements.length; i++) {
      normalized.add(_achievements[i].copyWith(order: i + 1));
    }

    final newConfig = AchievementsConfig(
      isEnabled: _isEnabled,
      achievements: normalized,
    );

    setState(() => _saving = true);
    try {
      await context.read<ConfigService>().saveAchievements(_flavorId, newConfig);
      if (!mounted) return;
      setState(() {
        _originalConfig = newConfig;
        _achievements = normalized;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Achievements updated successfully for ${_currentFlavor.displayName}!'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save achievements: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _copyToAllFlavors() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Broadcast to All Flavors?'),
        content: Text(
          'This will overwrite the achievements configuration for ALL ${kFlavors.length} flavors with the current ${_currentFlavor.displayName} setup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Broadcast All'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!mounted) return;

    final configService = context.read<ConfigService>();
    final flavorId = _flavorId;
    setState(() => _saving = true);
    try {
      final normalized = <AchievementItem>[];
      for (int i = 0; i < _achievements.length; i++) {
        normalized.add(_achievements[i].copyWith(order: i + 1));
      }
      final config = AchievementsConfig(
        isEnabled: _isEnabled,
        achievements: normalized,
      );

      final count = await configService.copyAchievementsToAllFlavors(flavorId, config);

      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Successfully broadcast achievements to $count flavors!'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Broadcast failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  void _showAddEditDialog([AchievementItem? existing]) {
    final isMobile = MediaQuery.of(context).size.width < 600;
    final isNew = existing == null;
    final idController = TextEditingController(text: existing?.id ?? '');
    final titleController = TextEditingController(text: existing?.title ?? '');
    final descController = TextEditingController(text: existing?.description ?? '');
    final howController = TextEditingController(text: existing?.howToUnlock ?? '');
    final targetController = TextEditingController(text: (existing?.targetValue ?? 1).toString());
    final diamondsController = TextEditingController(text: (existing?.diamondsReward ?? 50).toString());
    final xpController = TextEditingController(text: (existing?.xpReward ?? 100).toString());
    final colorController = TextEditingController(text: existing?.colorHex ?? 'FFFF9F43');

    String selectedMetric = existing?.metricType ?? 'completed_arts';
    String selectedCategory = existing?.category ?? 'milestones';
    String selectedIcon = existing?.iconName ?? 'auto_awesome';
    bool isItemEnabled = existing?.isEnabled ?? true;

    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Row(
            children: [
              Icon(
                isNew ? Icons.add_circle_outline_rounded : Icons.edit_note_rounded,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  isNew ? 'New Achievement' : 'Edit Achievement',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: isMobile ? 360 : 550),
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isNew) ...[
                      TextFormField(
                        controller: idController,
                        decoration: const InputDecoration(
                          labelText: 'Unique ID (snake_case)',
                          hintText: 'e.g. daily_streak_14',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return 'ID is required';
                          if (_achievements.any((a) => a.id == v.trim())) {
                            return 'ID already exists';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'Achievement Title',
                        hintText: 'e.g. Dedicated Artist',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Title required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: descController,
                      decoration: const InputDecoration(
                        labelText: 'Flavor Description / Lore',
                        hintText: 'e.g. Hours of focus turning empty squares into art.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: howController,
                      decoration: const InputDecoration(
                        labelText: 'How to Unlock (User Instruction)',
                        hintText: 'e.g. Color 100 pixels in a single artwork.',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Instruction required' : null,
                    ),
                    const SizedBox(height: 16),
                    if (isMobile) ...[
                      DropdownButtonFormField<String>(
                        value: selectedCategory,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          border: OutlineInputBorder(),
                        ),
                        items: AchievementCategory.values
                            .map((c) => DropdownMenuItem(
                                  value: c.id,
                                  child: Row(
                                    children: [
                                      Icon(c.icon, size: 18),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          c.label,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ))
                            .toList(),
                        onChanged: (v) => setDialogState(() => selectedCategory = v!),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: selectedMetric,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Trigger Metric',
                          border: OutlineInputBorder(),
                        ),
                        items: AchievementMetricType.values
                            .map((m) => DropdownMenuItem(
                                  value: m.id,
                                  child: Text(m.label, overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (v) => setDialogState(() => selectedMetric = v!),
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: selectedCategory,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Category',
                                border: OutlineInputBorder(),
                              ),
                              items: AchievementCategory.values
                                  .map((c) => DropdownMenuItem(
                                        value: c.id,
                                        child: Row(
                                          children: [
                                            Icon(c.icon, size: 18),
                                            const SizedBox(width: 8),
                                            Flexible(
                                              child: Text(
                                                c.label,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (v) => setDialogState(() => selectedCategory = v!),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: selectedMetric,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Trigger Metric',
                                border: OutlineInputBorder(),
                              ),
                              items: AchievementMetricType.values
                                  .map((m) => DropdownMenuItem(
                                        value: m.id,
                                        child: Text(m.label, overflow: TextOverflow.ellipsis),
                                      ))
                                  .toList(),
                              onChanged: (v) => setDialogState(() => selectedMetric = v!),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (isMobile) ...[
                      TextFormField(
                        controller: targetController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Target Value',
                          hintText: 'e.g. 10',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final n = int.tryParse(v?.trim() ?? '');
                          if (n == null || n <= 0) return 'Must be > 0';
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: diamondsController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Diamonds 💎',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: xpController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'XP Reward ⭐',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: targetController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Target Value',
                                hintText: 'e.g. 10',
                                border: OutlineInputBorder(),
                              ),
                              validator: (v) {
                                final n = int.tryParse(v?.trim() ?? '');
                                if (n == null || n <= 0) return 'Must be > 0';
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: diamondsController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Diamonds 💎',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: xpController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'XP Reward ⭐',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (isMobile) ...[
                      DropdownButtonFormField<String>(
                        value: selectedIcon,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Badge Icon',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'auto_awesome', child: Text('✨ Auto Awesome')),
                          DropdownMenuItem(value: 'brush', child: Text('🖌️ Paint Brush')),
                          DropdownMenuItem(value: 'palette', child: Text('🎨 Palette')),
                          DropdownMenuItem(value: 'workspace_premium', child: Text('🏅 Ribbon / Medal')),
                          DropdownMenuItem(value: 'local_fire_department', child: Text('🔥 Fire Flame')),
                          DropdownMenuItem(value: 'bolt', child: Text('⚡ Lightning Bolt')),
                          DropdownMenuItem(value: 'today', child: Text('📅 Calendar / Daily')),
                          DropdownMenuItem(value: 'emoji_events', child: Text('🏆 Trophy')),
                          DropdownMenuItem(value: 'military_tech', child: Text('🎖️ Shield / Star')),
                          DropdownMenuItem(value: 'camera_alt', child: Text('📷 Camera')),
                          DropdownMenuItem(value: 'diamond', child: Text('💎 Diamond')),
                          DropdownMenuItem(value: 'star', child: Text('⭐ Star')),
                          DropdownMenuItem(value: 'cleaning_services', child: Text('🧹 Eraser / Broom')),
                        ],
                        onChanged: (v) => setDialogState(() => selectedIcon = v!),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: colorController,
                        decoration: const InputDecoration(
                          labelText: 'Badge Hex Color',
                          hintText: 'e.g. FFFF9F43',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: selectedIcon,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Badge Icon',
                                border: OutlineInputBorder(),
                              ),
                              items: const [
                                DropdownMenuItem(value: 'auto_awesome', child: Text('✨ Auto Awesome')),
                                DropdownMenuItem(value: 'brush', child: Text('🖌️ Paint Brush')),
                                DropdownMenuItem(value: 'palette', child: Text('🎨 Palette')),
                                DropdownMenuItem(value: 'workspace_premium', child: Text('🏅 Ribbon / Medal')),
                                DropdownMenuItem(value: 'local_fire_department', child: Text('🔥 Fire Flame')),
                                DropdownMenuItem(value: 'bolt', child: Text('⚡ Lightning Bolt')),
                                DropdownMenuItem(value: 'today', child: Text('📅 Calendar / Daily')),
                                DropdownMenuItem(value: 'emoji_events', child: Text('🏆 Trophy')),
                                DropdownMenuItem(value: 'military_tech', child: Text('🎖️ Shield / Star')),
                                DropdownMenuItem(value: 'camera_alt', child: Text('📷 Camera')),
                                DropdownMenuItem(value: 'diamond', child: Text('💎 Diamond')),
                                DropdownMenuItem(value: 'star', child: Text('⭐ Star')),
                                DropdownMenuItem(value: 'cleaning_services', child: Text('🧹 Eraser / Broom')),
                              ],
                              onChanged: (v) => setDialogState(() => selectedIcon = v!),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: colorController,
                              decoration: const InputDecoration(
                                labelText: 'Badge Hex Color',
                                hintText: 'e.g. FFFF9F43',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    SwitchListTile(
                      title: const Text('Active in App'),
                      subtitle: const Text('Players can see and unlock this achievement'),
                      value: isItemEnabled,
                      onChanged: (v) => setDialogState(() => isItemEnabled = v),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                final newItem = AchievementItem(
                  id: isNew ? idController.text.trim() : existing.id,
                  title: titleController.text.trim(),
                  description: descController.text.trim(),
                  howToUnlock: howController.text.trim(),
                  metricType: selectedMetric,
                  targetValue: int.tryParse(targetController.text.trim()) ?? 1,
                  diamondsReward: int.tryParse(diamondsController.text.trim()) ?? 50,
                  xpReward: int.tryParse(xpController.text.trim()) ?? 100,
                  iconName: selectedIcon,
                  colorHex: colorController.text.trim(),
                  category: selectedCategory,
                  isEnabled: isItemEnabled,
                  order: existing?.order ?? (_achievements.length + 1),
                );

                setState(() {
                  if (isNew) {
                    _achievements.add(newItem);
                  } else {
                    final idx = _achievements.indexWhere((a) => a.id == existing.id);
                    if (idx >= 0) _achievements[idx] = newItem;
                  }
                });
                Navigator.pop(ctx);
              },
              child: Text(isNew ? 'Add Achievement' : 'Save Details'),
            ),
          ],
        ),
      ),
    );
  }

  void _deleteAchievement(AchievementItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Achievement?'),
        content: Text('Are you sure you want to remove "${item.title}"?'),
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
      ),
    );

    if (confirmed == true) {
      setState(() {
        _achievements.removeWhere((a) => a.id == item.id);
      });
    }
  }

  void _resetToDefaults() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset to Defaults?'),
        content: const Text(
          'This will replace your current achievements with the default 15 standard achievements.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() {
        _achievements = List.from(AchievementsConfig.defaultAchievements);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 768;

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(isMobile ? 12 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Toolbar
                  Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: EdgeInsets.all(isMobile ? 14 : 18),
                      child: isMobile
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    FlavorIcon(flavor: _currentFlavor, size: 36, borderRadius: 8),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${_currentFlavor.displayName} Achievements',
                                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 2),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: _isEnabled
                                                  ? Colors.green.withAlpha(25)
                                                  : Colors.red.withAlpha(25),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              _isEnabled ? 'ENABLED' : 'DISABLED',
                                              style: TextStyle(
                                                color: _isEnabled ? Colors.green : Colors.red,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Switch(
                                      value: _isEnabled,
                                      onChanged: (v) => setState(() {
                                        _isEnabled = v;
                                      }),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Manage rewards, unlock thresholds, and add new achievements for users.',
                                  style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                        onPressed: _saving ? null : _copyToAllFlavors,
                                        icon: const Icon(Icons.copy_all_rounded, size: 16),
                                        label: const Text('Broadcast All', overflow: TextOverflow.ellipsis),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: FilledButton.icon(
                                        style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                                        onPressed: (_hasUnsavedChanges && !_saving) ? _save : null,
                                        icon: _saving
                                            ? const SizedBox(
                                                width: 14,
                                                height: 14,
                                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                              )
                                            : const Icon(Icons.save_rounded, size: 16),
                                        label: const Text('Save Changes', overflow: TextOverflow.ellipsis),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                FlavorIcon(flavor: _currentFlavor, size: 40, borderRadius: 10),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              '${_currentFlavor.displayName} Achievements',
                                              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: _isEnabled
                                                  ? Colors.green.withAlpha(25)
                                                  : Colors.red.withAlpha(25),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              _isEnabled ? 'ENABLED' : 'DISABLED',
                                              style: TextStyle(
                                                color: _isEnabled ? Colors.green : Colors.red,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Manage rewards, unlock thresholds, and add new achievements for users.',
                                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: _isEnabled,
                                  onChanged: (v) => setState(() {
                                    _isEnabled = v;
                                  }),
                                ),
                                const SizedBox(width: 16),
                                OutlinedButton.icon(
                                  onPressed: _saving ? null : _copyToAllFlavors,
                                  icon: const Icon(Icons.copy_all_rounded),
                                  label: const Text('Broadcast All'),
                                ),
                                const SizedBox(width: 12),
                                FilledButton.icon(
                                  onPressed: (_hasUnsavedChanges && !_saving) ? _save : null,
                                  icon: _saving
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                        )
                                      : const Icon(Icons.save_rounded),
                                  label: const Text('Save Changes'),
                                ),
                              ],
                            ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Filter & Action Bar
                  isMobile
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                    onPressed: _resetToDefaults,
                                    icon: const Icon(Icons.refresh_rounded, size: 16),
                                    label: const Text('Defaults', overflow: TextOverflow.ellipsis),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                                    onPressed: () => _showAddEditDialog(),
                                    icon: const Icon(Icons.add_rounded, size: 16),
                                    label: const Text('Add Achievement', overflow: TextOverflow.ellipsis),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  FilterChip(
                                    label: Text('All (${_achievements.length})'),
                                    selected: _selectedCategory == 'all',
                                    onSelected: (_) => setState(() => _selectedCategory = 'all'),
                                  ),
                                  const SizedBox(width: 8),
                                  ...AchievementCategory.values.map((c) {
                                    final count = _achievements.where((a) => a.category == c.id).length;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: FilterChip(
                                        avatar: Icon(c.icon, size: 16),
                                        label: Text('${c.label} ($count)'),
                                        selected: _selectedCategory == c.id,
                                        onSelected: (_) => setState(() => _selectedCategory = c.id),
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            // Category Filter Chips
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    FilterChip(
                                      label: Text('All (${_achievements.length})'),
                                      selected: _selectedCategory == 'all',
                                      onSelected: (_) => setState(() => _selectedCategory = 'all'),
                                    ),
                                    const SizedBox(width: 8),
                                    ...AchievementCategory.values.map((c) {
                                      final count = _achievements.where((a) => a.category == c.id).length;
                                      return Padding(
                                        padding: const EdgeInsets.only(right: 8),
                                        child: FilterChip(
                                          avatar: Icon(c.icon, size: 16),
                                          label: Text('${c.label} ($count)'),
                                          selected: _selectedCategory == c.id,
                                          onSelected: (_) => setState(() => _selectedCategory = c.id),
                                        ),
                                      );
                                    }),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            OutlinedButton.icon(
                              onPressed: _resetToDefaults,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Defaults'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              onPressed: () => _showAddEditDialog(),
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Add Achievement'),
                            ),
                          ],
                        ),
                ],
              ),
            ),
          ),

          // List of Achievements
          SliverPadding(
            padding: EdgeInsets.fromLTRB(isMobile ? 12 : 24, 0, isMobile ? 12 : 24, isMobile ? 16 : 24),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = _filteredAchievements[index];
                  return _buildAchievementCard(item, index, isMobile);
                },
                childCount: _filteredAchievements.length,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAchievementCard(AchievementItem item, int index, bool isMobile) {
    final theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: item.isEnabled
              ? theme.dividerColor.withAlpha(80)
              : Colors.red.withAlpha(60),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(isMobile ? 12 : 16),
        child: isMobile
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Badge Avatar Preview
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [item.color, item.color.withAlpha(180)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: item.color.withAlpha(80),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Icon(
                          item.iconData,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    item.title,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: item.isEnabled ? null : theme.disabledColor,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    item.cat.label,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '#${item.order}',
                                  style: TextStyle(fontSize: 10, color: theme.hintColor),
                                ),
                              ],
                            ),
                            if (item.description.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                item.description,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.hintColor,
                                  fontStyle: FontStyle.italic,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Switch(
                        value: item.isEnabled,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: (v) {
                          setState(() {
                            final idx = _achievements.indexWhere((a) => a.id == item.id);
                            if (idx >= 0) {
                              _achievements[idx] = item.copyWith(isEnabled: v);
                            }
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '🎯 How to unlock: ${item.howToUnlock}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.primary,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Chip(
                              avatar: const Icon(Icons.flag_rounded, size: 12),
                              label: Text('${item.metric.label}: ${item.targetValue}', style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            Chip(
                              avatar: const Text('💎', style: TextStyle(fontSize: 10)),
                              label: Text('+${item.diamondsReward}', style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            Chip(
                              avatar: const Text('⭐', style: TextStyle(fontSize: 10)),
                              label: Text('+${item.xpReward} XP', style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.edit_rounded, size: 18),
                        tooltip: 'Edit Details',
                        onPressed: () => _showAddEditDialog(item),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                        tooltip: 'Delete Achievement',
                        onPressed: () => _deleteAchievement(item),
                      ),
                    ],
                  ),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Badge Avatar Preview
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [item.color, item.color.withAlpha(180)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: item.color.withAlpha(80),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(
                      item.iconData,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Details
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                item.title,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: item.isEnabled ? null : theme.disabledColor,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                item.cat.label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '#${item.order}',
                              style: TextStyle(fontSize: 11, color: theme.hintColor),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.hintColor,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '🎯 How to unlock: ${item.howToUnlock}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        // Metric & Reward Chips
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Chip(
                              avatar: const Icon(Icons.flag_rounded, size: 14),
                              label: Text('${item.metric.label}: ${item.targetValue}'),
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            Chip(
                              avatar: const Text('💎', style: TextStyle(fontSize: 12)),
                              label: Text('+${item.diamondsReward} Diamonds'),
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            Chip(
                              avatar: const Text('⭐', style: TextStyle(fontSize: 12)),
                              label: Text('+${item.xpReward} XP'),
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 16),

                  // Controls
                  Column(
                    children: [
                      Switch(
                        value: item.isEnabled,
                        onChanged: (v) {
                          setState(() {
                            final idx = _achievements.indexWhere((a) => a.id == item.id);
                            if (idx >= 0) {
                              _achievements[idx] = item.copyWith(isEnabled: v);
                            }
                          });
                        },
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_rounded, size: 20),
                            tooltip: 'Edit Details',
                            onPressed: () => _showAddEditDialog(item),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.red),
                            tooltip: 'Delete Achievement',
                            onPressed: () => _deleteAchievement(item),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
