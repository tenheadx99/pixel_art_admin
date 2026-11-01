import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/schema/economy_config.dart';
import '../services/config_service.dart';
import '../state/admin_state.dart';

/// Screen for managing the Diamond Shop, Consumable Diamond IAP Packs, and In-Game Economy values.
class EconomyScreen extends StatefulWidget {
  const EconomyScreen({super.key});

  @override
  State<EconomyScreen> createState() => _EconomyScreenState();
}

class _EconomyScreenState extends State<EconomyScreen>
    with SingleTickerProviderStateMixin {
  bool _loading = true;
  bool _saving = false;
  bool _isEditMode = false;
  EconomyConfig? _originalEconomy;
  bool _isShopEnabled = true;
  final Map<String, TextEditingController> _fields = {};
  final List<_DiamondPackControllers> _packControllers = [];
  late TabController _tabController;

  String get _flavorId => context.read<AdminState>().flavor.id;

  static const _groups = <String, ({IconData icon, Color color, List<(String, String, int, String)> items})>{
    'Earning diamonds': (
      icon: Icons.monetization_on_rounded,
      color: Colors.green,
      items: [
        ('startingDiamonds', 'Starting balance (fresh installs)', 320, '💎 initial player balance'),
        ('diamondsPerCompletion', 'Per artwork completion', 50, '💎 awarded after 100% completion'),
        ('diamondsDailyBonus', 'Daily art bonus', 25, '💎 awarded for daily puzzle check-in'),
        ('diamondsPerLevelUp', 'Per level-up reward', 50, '💎 bonus on player level threshold'),
        ('diamondsPerAchievement', 'Per achievement unlocked', 15, '💎 trophy milestone bonus'),
        ('doubleRewardMultiplier', '"Watch ad to double" multiplier', 2, 'x multiplier on victory screen'),
      ],
    ),
    'Shop prices (diamonds)': (
      icon: Icons.storefront_rounded,
      color: Colors.blue,
      items: [
        ('diamondCostUnlockArt', 'Unlock a premium artwork', 200, '💎 cost to unlock single VIP/locked art'),
        ('diamondCostHint', 'Hint powerup price', 30, '💎 highlights next cell number'),
        ('diamondCostWand', 'Magic wand powerup price', 40, '💎 auto-colors contiguous cluster'),
        ('diamondCostBomb', 'Bomb powerup price', 40, '💎 auto-colors 3x3 surrounding zone'),
        ('diamondCostBrush', 'Brush powerup price', 40, '💎 fast-drag coloring tool'),
      ],
    ),
    'Rewarded ads & purchases': (
      icon: Icons.card_giftcard_rounded,
      color: Colors.orange,
      items: [
        ('hintsPerRewardedAd', 'Hints per rewarded ad', 3, 'powerup items received per video ad'),
        ('wandsPerRewardedAd', 'Wands per rewarded ad', 2, 'powerup items received per video ad'),
        ('hintsPerPurchase', 'Hints per IAP pack', 5, 'bundled booster bonus items'),
        ('wandsPerPurchase', 'Wands per IAP pack', 10, 'bundled booster bonus items'),
      ],
    ),
    'XP & level progression': (
      icon: Icons.trending_up_rounded,
      color: Colors.purple,
      items: [
        ('xpPerCell', 'XP per colored cell', 1, 'XP points per pixel colored'),
        ('xpPerCompletion', 'XP per artwork completion', 100, 'XP points per completed canvas'),
        ('xpLevelDivisor', 'Level curve divisor', 100, 'formula: level = sqrt(xp / divisor)'),
      ],
    ),
    'Milestone gifts (30% / 65% / 100%)': (
      icon: Icons.military_tech_rounded,
      color: Colors.amber,
      items: [
        ('milestone30Bomb', 'Bombs gift at 30% progress', 1, '💣 in-progress morale booster'),
        ('milestone65Diamonds', 'Diamonds gift at 65% progress', 20, '💎 mid-way milestone reward'),
        ('milestone100Diamonds', 'Diamonds gift at 100% completion', 30, '💎 completion chest diamonds'),
      ],
    ),
  };

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    _clearPackControllers();
    super.dispose();
  }

  void _clearPackControllers() {
    for (final pc in _packControllers) {
      pc.dispose();
    }
    _packControllers.clear();
  }

  Future<void> _load() async {
    final config =
        await context.read<ConfigService>().loadEconomy(_flavorId);
    if (!mounted) return;
    final map = config.toMap();
    setState(() {
      _originalEconomy = config;
      _isEditMode = false;
      _isShopEnabled = config.isShopEnabled;
      for (final group in _groups.values) {
        for (final (key, _, _, _) in group.items) {
          _fields[key] = TextEditingController(text: '${map[key]}');
        }
      }
      _clearPackControllers();
      for (final pack in config.diamondPacks) {
        _packControllers.add(_DiamondPackControllers.fromConfig(pack));
      }
      _loading = false;
    });
  }

  void _copyField(String label, String value) {
    if (value.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text('$label is empty. Tap "Unlock to Edit" to configure it.'),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    Clipboard.setData(ClipboardData(text: value.trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.copy_rounded, color: Colors.white, size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text('Copied $label: ${value.trim()}')),
          ],
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<bool> _showSaveDiffDialog(
    BuildContext context,
    List<({String name, String oldValue, String newValue})> diffs,
  ) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.shield_outlined, color: Colors.amber),
            SizedBox(width: 8),
            Text('Confirm Economy Changes'),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Please review the ${diffs.length} change(s) before saving to Firestore:',
                style:
                    const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: diffs.length,
                  separatorBuilder: (_, __) => const Divider(height: 12),
                  itemBuilder: (_, i) {
                    final d = diffs[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.name,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12)),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Old: ${d.oldValue.isEmpty ? "(empty)" : d.oldValue}',
                                style: TextStyle(
                                    color: Colors.red.shade700,
                                    fontSize: 11,
                                    fontFamily: 'monospace'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 6),
                              child: Icon(Icons.arrow_forward_rounded,
                                  size: 12, color: Colors.grey),
                            ),
                            Expanded(
                              child: Text(
                                'New: ${d.newValue.isEmpty ? "(empty)" : d.newValue}',
                                style: TextStyle(
                                    color: Colors.green.shade700,
                                    fontSize: 11,
                                    fontFamily: 'monospace'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel / Revert'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.check_rounded, size: 16),
            label: const Text('Confirm & Save'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _save() async {
    final economyFields = <String, dynamic>{};
    for (final e in _fields.entries) {
      if (int.tryParse(e.value.text.trim()) != null) {
        economyFields[e.key] = int.parse(e.value.text.trim());
      }
    }

    final packs = <DiamondPackConfig>[];
    for (final pc in _packControllers) {
      final pId = pc.productId.text.trim();
      final amt = int.tryParse(pc.amount.text.trim()) ?? 0;
      if (pId.isNotEmpty && amt > 0) {
        packs.add(DiamondPackConfig(
          productId: pId,
          amount: amt,
          title: pc.title.text.trim(),
          badge: pc.badge.text.trim(),
          bonusText: pc.bonusText.text.trim(),
          isFeatured: pc.isFeatured,
          bonusBombs: int.tryParse(pc.bonusBombs.text.trim()) ?? 0,
          bonusWands: int.tryParse(pc.bonusWands.text.trim()) ?? 0,
        ));
      }
    }

    final diffs = <({String name, String oldValue, String newValue})>[];
    if (_originalEconomy != null) {
      void check(String name, dynamic oldVal, dynamic newVal) {
        final o = (oldVal?.toString() ?? '').trim();
        final n = (newVal?.toString() ?? '').trim();
        if (o != n) {
          diffs.add((name: name, oldValue: o, newValue: n));
        }
      }

      check('Diamond Shop Enabled', _originalEconomy!.isShopEnabled,
          _isShopEnabled);
      check('Total Diamond Packs', _originalEconomy!.diamondPacks.length,
          packs.length);

      final origMap = _originalEconomy!.toMap();
      for (final e in economyFields.entries) {
        if (origMap.containsKey(e.key)) {
          check(e.key, origMap[e.key], e.value);
        }
      }
    }

    if (diffs.isNotEmpty) {
      final confirmed = await _showSaveDiffDialog(context, diffs);
      if (!confirmed) return;
    }

    setState(() => _saving = true);

    try {
      await context.read<ConfigService>().saveDiamondShop(
            _flavorId,
            isShopEnabled: _isShopEnabled,
            economyFields: economyFields,
            diamondPacks: packs,
          );
      if (mounted) {
        setState(() {
          _isEditMode = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                Icon(Icons.check_circle_rounded, color: Colors.white),
                SizedBox(width: 8),
                Text('Diamond Shop & Economy config saved successfully'),
              ],
            ),
            backgroundColor: Colors.green.shade700,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Save failed: $e'),
            backgroundColor: Colors.red.shade700,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleShopEnabled(bool val) async {
    setState(() => _isShopEnabled = val);
    final flavor = context.read<AdminState>().flavor;
    try {
      final economyFields = <String, dynamic>{};
      for (final e in _fields.entries) {
        if (int.tryParse(e.value.text.trim()) != null) {
          economyFields[e.key] = int.parse(e.value.text.trim());
        }
      }
      final packs = <DiamondPackConfig>[];
      for (final pc in _packControllers) {
        final pId = pc.productId.text.trim();
        final amt = int.tryParse(pc.amount.text.trim()) ?? 0;
        if (pId.isNotEmpty && amt > 0) {
          packs.add(DiamondPackConfig(
            productId: pId,
            amount: amt,
            title: pc.title.text.trim(),
            badge: pc.badge.text.trim(),
            bonusText: pc.bonusText.text.trim(),
            isFeatured: pc.isFeatured,
            bonusBombs: int.tryParse(pc.bonusBombs.text.trim()) ?? 0,
            bonusWands: int.tryParse(pc.bonusWands.text.trim()) ?? 0,
          ));
        }
      }
      await context.read<ConfigService>().saveDiamondShop(
            _flavorId,
            isShopEnabled: val,
            economyFields: economyFields,
            diamondPacks: packs,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(
                  val ? Icons.check_circle_rounded : Icons.block_rounded,
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
                Text(val
                    ? 'Diamond Shop ENABLED for ${flavor.displayName}'
                    : 'Diamond Shop DISABLED for ${flavor.displayName}'),
              ],
            ),
            backgroundColor: val ? Colors.green.shade700 : Colors.orange.shade800,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update shop status: $e'),
            backgroundColor: Colors.red.shade700,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _resetDefaults() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.restore_rounded, color: Colors.redAccent),
            SizedBox(width: 8),
            Text('Reset Diamond Shop to Defaults?'),
          ],
        ),
        content: const Text(
          'This will restore all economy parameters and diamond IAP packs to the hardcoded app defaults. Unsaved changes will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              Navigator.pop(ctx);
              final map = EconomyConfig.defaults.toMap();
              for (final e in _fields.entries) {
                e.value.text = '${map[e.key]}';
              }
              setState(() {
                _isEditMode = true;
                _isShopEnabled = EconomyConfig.defaults.isShopEnabled;
                _clearPackControllers();
                for (final pack in EconomyConfig.defaultDiamondPacks) {
                  _packControllers.add(_DiamondPackControllers.fromConfig(pack));
                }
              });
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Restored hardcoded economy and diamond shop defaults'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            child: const Text('Reset to Defaults'),
          ),
        ],
      ),
    );
  }

  void _addDiamondPack() {
    setState(() {
      _packControllers.add(_DiamondPackControllers.fromConfig(
        const DiamondPackConfig(
          productId: 'pixel_art_diamonds_new',
          amount: 500,
          title: 'New Diamond Pack',
          badge: '',
        ),
      ));
    });
  }

  void _removeDiamondPack(int index) {
    setState(() {
      final pc = _packControllers.removeAt(index);
      pc.dispose();
    });
  }

  void _showLiveShopPreviewModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _DiamondShopLivePreviewSheet(
        isShopEnabled: _isShopEnabled,
        packs: _packControllers.map((pc) {
          return DiamondPackConfig(
            productId: pc.productId.text.trim(),
            amount: int.tryParse(pc.amount.text.trim()) ?? 500,
            title: pc.title.text.trim().isNotEmpty ? pc.title.text.trim() : 'Diamond Pack',
            badge: pc.badge.text.trim(),
            bonusText: pc.bonusText.text.trim(),
            isFeatured: pc.isFeatured,
            bonusBombs: int.tryParse(pc.bonusBombs.text.trim()) ?? 0,
            bonusWands: int.tryParse(pc.bonusWands.text.trim()) ?? 0,
          );
        }).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final flavor = context.watch<AdminState>().flavor;
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 768;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.all(isMobile ? 16 : 24),
        children: [
        // Header Card with Brand Tint & Metrics
        Container(
          padding: EdgeInsets.all(isMobile ? 16 : 20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                flavor.brandColor.withValues(alpha: 0.12),
                Colors.cyan.withValues(alpha: 0.08),
                theme.colorScheme.surface,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: flavor.brandColor.withValues(alpha: 0.3),
              width: 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.cyan.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.cyan.withValues(alpha: 0.4)),
                    ),
                    child: const Icon(
                      Icons.diamond_rounded,
                      color: Colors.cyan,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'Diamond Shop & Economy',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: isMobile ? 18 : 22,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: flavor.brandColor.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                flavor.displayName,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: flavor.brandColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Configure consumable diamond packs, shop prices, earning multipliers, and powerup balancing.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontSize: isMobile ? 12 : 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Live Summary Badges
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  ActionChip(
                    avatar: Icon(
                      _isEditMode
                          ? Icons.lock_open_rounded
                          : Icons.lock_rounded,
                      size: 16,
                      color: _isEditMode
                          ? Colors.amber.shade900
                          : Colors.teal.shade700,
                    ),
                    label: Text(
                      _isEditMode ? 'Edit Mode ON' : 'Unlock to Edit',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _isEditMode
                            ? Colors.amber.shade900
                            : Colors.teal.shade700,
                      ),
                    ),
                    backgroundColor: _isEditMode
                        ? Colors.amber.withValues(alpha: 0.18)
                        : Colors.teal.withValues(alpha: 0.1),
                    side: BorderSide(
                      color: _isEditMode
                          ? Colors.amber.shade700
                          : Colors.teal.shade400,
                      width: 1.2,
                    ),
                    onPressed: () {
                      setState(() {
                        _isEditMode = !_isEditMode;
                        if (!_isEditMode) FocusScope.of(context).unfocus();
                      });
                    },
                  ),
                  _buildMetricBadge(
                    icon: _isShopEnabled ? Icons.storefront_rounded : Icons.storefront_outlined,
                    label: 'Shop Status',
                    value: _isShopEnabled ? 'ACTIVE' : 'DISABLED',
                    color: _isShopEnabled ? Colors.green : Colors.orange,
                  ),
                  _buildMetricBadge(
                    icon: Icons.diamond_rounded,
                    label: 'Packs Available',
                    value: '${_packControllers.length} Packs',
                    color: Colors.cyan,
                  ),
                  _buildMetricBadge(
                    icon: Icons.star_rounded,
                    label: 'Featured Pack',
                    value: _packControllers.any((p) => p.isFeatured)
                        ? _packControllers.firstWhere((p) => p.isFeatured).title.text.trim()
                        : 'None Set',
                    color: Colors.amber,
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.remove_red_eye_rounded, size: 16, color: Colors.cyan),
                    label: const Text('Live Shop Preview', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    backgroundColor: Colors.cyan.withValues(alpha: 0.1),
                    side: BorderSide(color: Colors.cyan.withValues(alpha: 0.4)),
                    onPressed: _showLiveShopPreviewModal,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Master Shop Status Banner
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: _isShopEnabled
                      ? Colors.green.withValues(alpha: 0.1)
                      : Colors.orange.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _isShopEnabled
                        ? Colors.green.withValues(alpha: 0.3)
                        : Colors.orange.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _isShopEnabled ? Icons.check_circle_rounded : Icons.block_rounded,
                      color: _isShopEnabled ? Colors.green : Colors.orange,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isShopEnabled
                                ? 'Dynamic Diamond Shop: Active & Accessible'
                                : 'Dynamic Diamond Shop: Disabled by Admin',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: _isShopEnabled ? Colors.green.shade800 : Colors.orange.shade800,
                            ),
                          ),
                          Text(
                            _isShopEnabled
                                ? 'Players can open the diamond shop to purchase consumable packs.'
                                : 'Shop access is temporarily blocked across app menus and diamond shortcuts.',
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _isShopEnabled,
                      activeThumbColor: Colors.green,
                      onChanged: _isEditMode
                          ? (val) => _toggleShopEnabled(val)
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Tabs to cleanly separate Diamond IAP Packs from Economy Tuning
        Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
          ),
          child: TabBar(
            controller: _tabController,
            indicatorSize: TabBarIndicatorSize.tab,
            indicator: BoxDecoration(
              color: flavor.brandColor.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: flavor.brandColor.withValues(alpha: 0.5)),
            ),
            labelColor: flavor.brandColor,
            unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
            dividerColor: Colors.transparent,
            tabs: [
              Tab(
                icon: const Icon(Icons.diamond_outlined, size: 18),
                text: isMobile ? 'Diamond Packs (${_packControllers.length})' : 'Diamond IAP Packs & Bundles (${_packControllers.length})',
              ),
              Tab(
                icon: const Icon(Icons.tune_rounded, size: 18),
                text: isMobile ? 'Economy Balancing' : 'Economy & Progression Balancing',
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        AnimatedBuilder(
          animation: _tabController,
          builder: (context, _) {
            if (_tabController.index == 0) {
              return _buildPacksTab(context, isMobile, flavor);
            } else {
              return _buildEconomyValuesTab(context, isMobile, flavor);
            }
          },
        ),

        const SizedBox(height: 28),

        // Bottom Action Bar - fully responsive for mobile
        Card(
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 14 : 20,
              vertical: isMobile ? 12 : 14,
            ),
            child: isMobile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.save_rounded, size: 18),
                        label: Text(_saving ? 'Saving...' : 'Save Diamond Shop'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _resetDefaults,
                        icon: const Icon(Icons.restore_rounded, size: 18),
                        label: const Text('Reset Defaults'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.save_rounded),
                        label: Text(_saving
                            ? 'Saving...'
                            : 'Save Diamond Shop Changes'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                        ),
                      ),
                      const SizedBox(width: 12),
                      OutlinedButton.icon(
                        onPressed: _resetDefaults,
                        icon: const Icon(Icons.restore_rounded),
                        label: const Text('Reset Defaults'),
                      ),
                      const Spacer(),
                      Text(
                        'Values apply to remote-config clients upon launch',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 30),
      ],
    ),
  );
}

  Widget _buildMetricBadge({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
          Flexible(
            child: Text.rich(
              TextSpan(
                text: '$label: ',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                children: [
                  TextSpan(
                    text: value,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ],
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }

  // TAB 1: Diamond Packs
  Widget _buildPacksTab(BuildContext context, bool isMobile, dynamic flavor) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        isMobile
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Text(
                        'Diamond Packs (${_packControllers.length})',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _isEditMode ? _addDiamondPack : null,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Pack'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Products displayed in the Diamond Shop with Play Store IDs, bonuses, and badges.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Consumable Diamond IAP Packs (${_packControllers.length})',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Products displayed in the Diamond Shop with Play Store IDs, bonuses, and badges.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.tonalIcon(
                    onPressed: _isEditMode ? _addDiamondPack : null,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Pack'),
                  ),
                ],
              ),
        const SizedBox(height: 14),
        for (int i = 0; i < _packControllers.length; i++) ...[
          _buildPackCard(i, isMobile),
          const SizedBox(height: 14),
        ],
        if (_packControllers.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  const Icon(Icons.inventory_2_outlined, size: 48, color: Colors.grey),
                  const SizedBox(height: 12),
                  const Text('No Diamond Packs configured'),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: _addDiamondPack,
                    child: const Text('Add First Pack'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPackCard(int i, bool isMobile) {
    final pc = _packControllers[i];
    final theme = Theme.of(context);
    final amt = int.tryParse(pc.amount.text.trim()) ?? 0;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: pc.isFeatured
              ? Colors.amber
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
          width: pc.isFeatured ? 2 : 1,
        ),
        boxShadow: pc.isFeatured
            ? [
                BoxShadow(
                  color: Colors.amber.withValues(alpha: 0.18),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                )
              ]
            : null,
      ),
      child: Column(
        children: [
          // Pack Header with Diamond Icon tier
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: isMobile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: pc.isFeatured
                                  ? Colors.amber.withValues(alpha: 0.18)
                                  : Colors.cyan.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: pc.isFeatured
                                    ? Colors.amber.withValues(alpha: 0.5)
                                    : Colors.cyan.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Icon(
                              amt >= 10000
                                  ? Icons.workspace_premium_rounded
                                  : (amt >= 2000
                                      ? Icons.diamond_rounded
                                      : Icons.diamond_outlined),
                              size: 20,
                              color: pc.isFeatured
                                  ? Colors.amber.shade800
                                  : Colors.cyan,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              pc.title.text.trim().isNotEmpty
                                  ? pc.title.text.trim()
                                  : 'Pack #${i + 1}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded,
                                color: Colors.redAccent, size: 20),
                            onPressed: _isEditMode ? () => _removeDiamondPack(i) : null,
                            tooltip: 'Delete Pack',
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilterChip(
                            avatar: Icon(
                              pc.isFeatured
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              size: 15,
                              color: pc.isFeatured ? Colors.amber : null,
                            ),
                            selected: pc.isFeatured,
                            label: const Text('Gold Glow',
                                style: TextStyle(fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                            onSelected: _isEditMode
                                ? (val) {
                                    setState(() {
                                      pc.isFeatured = val;
                                    });
                                  }
                                : null,
                          ),
                          if (pc.isFeatured) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: Colors.amber.withValues(alpha: 0.6)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.star_rounded,
                                      color: Colors.amber, size: 12),
                                  SizedBox(width: 3),
                                  Text(
                                    'FEATURED HERO',
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.amber,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          Text(
                            'SKU: ${pc.productId.text.trim().isNotEmpty ? pc.productId.text.trim() : "Not set"} • ${pc.amount.text.trim().isNotEmpty ? pc.amount.text.trim() : "0"} 💎',
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: pc.isFeatured
                              ? Colors.amber.withValues(alpha: 0.18)
                              : Colors.cyan.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: pc.isFeatured
                                ? Colors.amber.withValues(alpha: 0.5)
                                : Colors.cyan.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Icon(
                          amt >= 10000
                              ? Icons.workspace_premium_rounded
                              : (amt >= 2000
                                  ? Icons.diamond_rounded
                                  : Icons.diamond_outlined),
                          size: 20,
                          color: pc.isFeatured
                              ? Colors.amber.shade800
                              : Colors.cyan,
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
                                    pc.title.text.trim().isNotEmpty
                                        ? pc.title.text.trim()
                                        : 'Pack #${i + 1}',
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (pc.isFeatured) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.amber.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                          color: Colors.amber.withValues(alpha: 0.6)),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.star_rounded,
                                            color: Colors.amber, size: 12),
                                        SizedBox(width: 3),
                                        Text(
                                          'FEATURED HERO',
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.amber,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              'SKU: ${pc.productId.text.trim().isNotEmpty ? pc.productId.text.trim() : "Not set"} • ${pc.amount.text.trim().isNotEmpty ? pc.amount.text.trim() : "0"} 💎',
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.onSurfaceVariant,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilterChip(
                        avatar: Icon(
                          pc.isFeatured
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          size: 15,
                          color: pc.isFeatured ? Colors.amber : null,
                        ),
                        selected: pc.isFeatured,
                        label: const Text('Gold Glow',
                            style: TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        onSelected: _isEditMode
                            ? (val) {
                                setState(() {
                                  pc.isFeatured = val;
                                });
                              }
                            : null,
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded,
                            color: Colors.redAccent, size: 20),
                        onPressed: _isEditMode ? () => _removeDiamondPack(i) : null,
                        tooltip: 'Delete Pack',
                      ),
                    ],
                  ),
          ),
          const Divider(height: 1),
          // Form inputs
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    SizedBox(
                      width: isMobile ? double.infinity : 240,
                      child: TextField(
                        controller: pc.productId,
                        readOnly: !_isEditMode,
                        onTap: !_isEditMode
                            ? () => _copyField('Product ID', pc.productId.text)
                            : null,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Product ID (Play Store SKU)',
                          hintText: 'pixel_art_diamonds_500',
                          prefixIcon: const Icon(Icons.tag_rounded, size: 18),
                          suffixIcon: !_isEditMode && pc.productId.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.copy_rounded, size: 16),
                                  tooltip: 'Copy SKU',
                                  onPressed: () => _copyField('Product ID', pc.productId.text),
                                )
                              : null,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: isMobile ? double.infinity : 160,
                      child: TextField(
                        controller: pc.amount,
                        keyboardType: TextInputType.number,
                        readOnly: !_isEditMode,
                        onTap: !_isEditMode
                            ? () => _copyField('Diamonds Amount', pc.amount.text)
                            : null,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Diamonds Amount',
                          hintText: '500',
                          suffixText: '💎',
                          prefixIcon: Icon(Icons.diamond_rounded,
                              size: 18, color: Colors.cyan),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: isMobile ? double.infinity : 220,
                      child: TextField(
                        controller: pc.title,
                        readOnly: !_isEditMode,
                        onTap: !_isEditMode
                            ? () => _copyField('Pack Title', pc.title.text)
                            : null,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Pack Title',
                          hintText: 'Bag of Diamonds',
                          prefixIcon: Icon(Icons.title_rounded, size: 18),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: isMobile ? double.infinity : 170,
                      child: TextField(
                        controller: pc.badge,
                        readOnly: !_isEditMode,
                        onTap: !_isEditMode
                            ? () => _copyField('Ribbon Badge', pc.badge.text)
                            : null,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Ribbon Badge',
                          hintText: 'MOST POPULAR',
                          prefixIcon: Icon(Icons.bookmark_border_rounded, size: 18),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: isMobile ? double.infinity : 170,
                      child: TextField(
                        controller: pc.bonusText,
                        readOnly: !_isEditMode,
                        onTap: !_isEditMode
                            ? () => _copyField('Bonus Subtitle', pc.bonusText.text)
                            : null,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Bonus Subtitle',
                          hintText: '+50% EXTRA',
                          prefixIcon: Icon(Icons.card_giftcard_rounded, size: 18),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: isMobile ? double.infinity : 140,
                      child: TextField(
                        controller: pc.bonusBombs,
                        keyboardType: TextInputType.number,
                        readOnly: !_isEditMode,
                        onTap: !_isEditMode
                            ? () => _copyField('Bonus Bombs', pc.bonusBombs.text)
                            : null,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Bonus Bombs',
                          hintText: '0',
                          suffixText: '💣',
                          prefixIcon: Icon(Icons.circle_rounded,
                              size: 14, color: Colors.deepOrange),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: isMobile ? double.infinity : 140,
                      child: TextField(
                        controller: pc.bonusWands,
                        keyboardType: TextInputType.number,
                        readOnly: !_isEditMode,
                        onTap: !_isEditMode
                            ? () => _copyField('Bonus Wands', pc.bonusWands.text)
                            : null,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Bonus Wands',
                          hintText: '0',
                          suffixText: '🪄',
                          prefixIcon: Icon(Icons.auto_fix_high_rounded,
                              size: 14, color: Colors.purple),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // Live Mini-Card Preview
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: pc.isFeatured
                        ? Colors.amber.withValues(alpha: 0.08)
                        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: pc.isFeatured
                          ? Colors.amber.withValues(alpha: 0.3)
                          : theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      const Icon(Icons.preview_rounded, size: 16, color: Colors.cyan),
                      Text(
                        'Live Shop Card Preview: ',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      // Pack chip simulation
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.cyan.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.diamond_rounded, size: 13, color: Colors.cyan),
                            const SizedBox(width: 4),
                            Text(
                              '${pc.amount.text.trim().isNotEmpty ? pc.amount.text.trim() : "500"} 💎',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      if (pc.badge.text.trim().isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.amber,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            pc.badge.text.trim(),
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      ],
                      if (pc.bonusText.text.trim().isNotEmpty) ...[
                        Text(
                          pc.bonusText.text.trim(),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.green,
                          ),
                        ),
                      ],
                      if ((int.tryParse(pc.bonusBombs.text.trim()) ?? 0) > 0) ...[
                        Text(
                          '+${pc.bonusBombs.text.trim()} 💣',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.deepOrange),
                        ),
                      ],
                      if ((int.tryParse(pc.bonusWands.text.trim()) ?? 0) > 0) ...[
                        Text(
                          '+${pc.bonusWands.text.trim()} 🪄',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.purple),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // TAB 2: Economy & Balancing Values
  Widget _buildEconomyValuesTab(BuildContext context, bool isMobile, dynamic flavor) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final group in _groups.entries) ...[
          Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6)),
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
                          color: group.value.color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(group.value.icon,
                            color: group.value.color, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        group.key,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      for (final (key, label, def, hint) in group.value.items)
                        SizedBox(
                          width: isMobile ? double.infinity : 280,
                          child: TextField(
                            controller: _fields[key],
                            keyboardType: TextInputType.number,
                            readOnly: !_isEditMode,
                            onTap: !_isEditMode
                                ? () => _copyField(label, _fields[key]?.text ?? '')
                                : null,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: InputDecoration(
                              labelText: label,
                              helperText: '$hint (default: $def)',
                              helperMaxLines: 2,
                              suffixIcon: !_isEditMode && (_fields[key]?.text.isNotEmpty ?? false)
                                  ? IconButton(
                                      icon: const Icon(Icons.copy_rounded, size: 16),
                                      tooltip: 'Copy value',
                                      onPressed: () => _copyField(label, _fields[key]?.text ?? ''),
                                    )
                                  : null,
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DiamondPackControllers {
  final TextEditingController productId;
  final TextEditingController amount;
  final TextEditingController title;
  final TextEditingController badge;
  final TextEditingController bonusText;
  final TextEditingController bonusBombs;
  final TextEditingController bonusWands;
  bool isFeatured;

  _DiamondPackControllers({
    required this.productId,
    required this.amount,
    required this.title,
    required this.badge,
    required this.bonusText,
    required this.bonusBombs,
    required this.bonusWands,
    required this.isFeatured,
  });

  factory _DiamondPackControllers.fromConfig(DiamondPackConfig config) {
    return _DiamondPackControllers(
      productId: TextEditingController(text: config.productId),
      amount: TextEditingController(text: '${config.amount}'),
      title: TextEditingController(text: config.title),
      badge: TextEditingController(text: config.badge),
      bonusText: TextEditingController(text: config.bonusText),
      bonusBombs: TextEditingController(text: '${config.bonusBombs}'),
      bonusWands: TextEditingController(text: '${config.bonusWands}'),
      isFeatured: config.isFeatured,
    );
  }

  void dispose() {
    productId.dispose();
    amount.dispose();
    title.dispose();
    badge.dispose();
    bonusText.dispose();
    bonusBombs.dispose();
    bonusWands.dispose();
  }
}

/// Modal bottom sheet simulating how the Diamond Shop looks inside the game player's device
class _DiamondShopLivePreviewSheet extends StatelessWidget {
  final bool isShopEnabled;
  final List<DiamondPackConfig> packs;

  const _DiamondShopLivePreviewSheet({
    required this.isShopEnabled,
    required this.packs,
  });

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 768;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
        maxWidth: 620,
      ),
      margin: EdgeInsets.all(isMobile ? 0 : 20),
      decoration: BoxDecoration(
        color: const Color(0xFF141824),
        borderRadius: BorderRadius.vertical(
          top: const Radius.circular(24),
          bottom: Radius.circular(isMobile ? 0 : 24),
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Container(
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // Modal Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.cyan.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.storefront_rounded, color: Colors.cyan, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Player In-App Diamond Shop Preview',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        isShopEnabled ? 'Live simulation of player store catalog' : 'Shop is currently marked as DISABLED',
                        style: TextStyle(
                          color: isShopEnabled ? Colors.greenAccent : Colors.orangeAccent,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Colors.white12),
          // Player's Balance Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            color: Colors.white.withValues(alpha: 0.04),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.account_balance_wallet_rounded, color: Colors.white70, size: 16),
                    SizedBox(width: 8),
                    Text(
                      'Your Balance:',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.cyan.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.cyan.withValues(alpha: 0.4)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.diamond_rounded, color: Colors.cyan, size: 14),
                      SizedBox(width: 4),
                      Text(
                        '1,450 💎',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Packs Grid / List
          Flexible(
            child: ListView.separated(
              padding: const EdgeInsets.all(20),
              itemCount: packs.length,
              separatorBuilder: (context, index) => const SizedBox(height: 12),
              itemBuilder: (ctx, i) {
                final p = packs[i];
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.isFeatured
                        ? const Color(0xFF262215)
                        : const Color(0xFF1B2032),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: p.isFeatured
                          ? Colors.amber.withValues(alpha: 0.6)
                          : Colors.white12,
                      width: p.isFeatured ? 1.5 : 1,
                    ),
                    boxShadow: p.isFeatured
                        ? [
                            BoxShadow(
                              color: Colors.amber.withValues(alpha: 0.15),
                              blurRadius: 10,
                              offset: const Offset(0, 2),
                            )
                          ]
                        : null,
                  ),
                  child: Row(
                    children: [
                      // Diamond icon
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.isFeatured
                              ? Colors.amber.withValues(alpha: 0.2)
                              : Colors.cyan.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          p.amount >= 10000
                              ? Icons.workspace_premium_rounded
                              : (p.amount >= 2000 ? Icons.diamond_rounded : Icons.diamond_outlined),
                          color: p.isFeatured ? Colors.amber : Colors.cyan,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  p.title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                if (p.badge.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.amber,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      p.badge,
                                      style: const TextStyle(
                                        color: Colors.black87,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 9,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Text(
                                  '${p.amount} Diamonds',
                                  style: const TextStyle(
                                    color: Colors.cyanAccent,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                if (p.bonusText.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    p.bonusText,
                                    style: const TextStyle(
                                      color: Colors.greenAccent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (p.bonusBombs > 0 || p.bonusWands > 0) ...[
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  if (p.bonusBombs > 0)
                                    Text(
                                      '+${p.bonusBombs} 💣  ',
                                      style: const TextStyle(color: Colors.orangeAccent, fontSize: 11),
                                    ),
                                  if (p.bonusWands > 0)
                                    Text(
                                      '+${p.bonusWands} 🪄',
                                      style: const TextStyle(color: Colors.purpleAccent, fontSize: 11),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      // Mock Buy Button
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: p.isFeatured
                                ? [Colors.amber.shade700, Colors.orange.shade700]
                                : [Colors.cyan.shade700, Colors.blue.shade700],
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'Buy',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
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
