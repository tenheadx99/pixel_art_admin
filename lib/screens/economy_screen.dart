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
  bool _isShopEnabled = true;
  final Map<String, TextEditingController> _fields = {};
  final List<_DiamondPackControllers> _packControllers = [];
  late TabController _tabController;

  String get _flavorId => context.read<AdminState>().flavor.id;

  static const _groups = <String, ({IconData icon, Color color, List<(String, String, int)> items})>{
    'Earning diamonds': (
      icon: Icons.monetization_on_rounded,
      color: Colors.green,
      items: [
        ('startingDiamonds', 'Starting balance (fresh installs)', 320),
        ('diamondsPerCompletion', 'Per artwork completion', 50),
        ('diamondsDailyBonus', 'Daily art bonus', 25),
        ('diamondsPerLevelUp', 'Per level-up', 50),
        ('diamondsPerAchievement', 'Per achievement', 15),
        ('doubleRewardMultiplier', '"Watch ad to double" multiplier', 2),
      ],
    ),
    'Shop prices (diamonds)': (
      icon: Icons.storefront_rounded,
      color: Colors.blue,
      items: [
        ('diamondCostUnlockArt', 'Unlock a premium artwork', 200),
        ('diamondCostHint', 'Hint powerup', 30),
        ('diamondCostWand', 'Magic wand powerup', 40),
        ('diamondCostBomb', 'Bomb powerup', 40),
        ('diamondCostBrush', 'Brush powerup', 40),
      ],
    ),
    'Rewarded ads & purchases': (
      icon: Icons.card_giftcard_rounded,
      color: Colors.orange,
      items: [
        ('hintsPerRewardedAd', 'Hints per rewarded ad', 3),
        ('wandsPerRewardedAd', 'Wands per rewarded ad', 2),
        ('hintsPerPurchase', 'Hints per IAP pack', 5),
        ('wandsPerPurchase', 'Wands per IAP pack', 10),
      ],
    ),
    'XP & levels': (
      icon: Icons.trending_up_rounded,
      color: Colors.purple,
      items: [
        ('xpPerCell', 'XP per colored cell', 1),
        ('xpPerCompletion', 'XP per artwork completion', 100),
        ('xpLevelDivisor', 'Level curve divisor', 100),
      ],
    ),
    'Milestone gifts (30% / 65% / 100%)': (
      icon: Icons.military_tech_rounded,
      color: Colors.amber,
      items: [
        ('milestone30Bomb', 'Bombs gift at 30%', 1),
        ('milestone65Diamonds', 'Diamonds gift at 65%', 20),
        ('milestone100Diamonds', 'Diamonds gift at 100%', 30),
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
      _isShopEnabled = config.isShopEnabled;
      for (final group in _groups.values) {
        for (final (key, _, _) in group.items) {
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

  Future<void> _save() async {
    setState(() => _saving = true);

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

    try {
      await context.read<ConfigService>().saveDiamondShop(
            _flavorId,
            isShopEnabled: _isShopEnabled,
            economyFields: economyFields,
            diamondPacks: packs,
          );
      if (mounted) {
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
        title: const Text('Reset Diamond Shop to Defaults?'),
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
                _isShopEnabled = EconomyConfig.defaults.isShopEnabled;
                _clearPackControllers();
                for (final pack in EconomyConfig.defaultDiamondPacks) {
                  _packControllers.add(_DiamondPackControllers.fromConfig(pack));
                }
              });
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

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final flavor = context.watch<AdminState>().flavor;
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 768;

    return ListView(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      children: [
        // Header Card
        Container(
          padding: const EdgeInsets.all(20),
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
                            Text(
                              'Diamond Shop & In-Game Economy',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                fontSize: isMobile ? 18 : 22,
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
                          'Configure consumable diamond IAP packs, shop prices, earning rates, rewards, and XP progression.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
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
                      _isShopEnabled ? Icons.storefront_rounded : Icons.storefront_outlined,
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
                      onChanged: (val) => _toggleShopEnabled(val),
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
                text: isMobile ? 'Diamond Packs' : 'Diamond IAP Packs & Bundles',
              ),
              Tab(
                icon: const Icon(Icons.tune_rounded, size: 18),
                text: isMobile ? 'Economy Values' : 'Economy & Balancing Values',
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Diamond Packs (${_packControllers.length})',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _addDiamondPack,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Pack'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Products displayed in the Diamond Shop with Play Store IDs and bonuses.',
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
                    onPressed: _addDiamondPack,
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
                  color: Colors.amber.withValues(alpha: 0.15),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                )
              ]
            : null,
      ),
      child: Column(
        children: [
          // Pack Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: isMobile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: theme.colorScheme.primaryContainer,
                            child: Text(
                              '#${i + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onPrimaryContainer,
                              ),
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
                            onPressed: () => _removeDiamondPack(i),
                            tooltip: 'Delete Pack',
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          FilterChip(
                            avatar: Icon(
                              pc.isFeatured ? Icons.star_rounded : Icons.star_border_rounded,
                              size: 15,
                              color: pc.isFeatured ? Colors.amber : null,
                            ),
                            selected: pc.isFeatured,
                            label: const Text('Gold Glow', style: TextStyle(fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            onSelected: (val) {
                              setState(() {
                                pc.isFeatured = val;
                              });
                            },
                          ),
                          if (pc.isFeatured) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: Colors.amber.withValues(alpha: 0.5)),
                              ),
                              child: const Text(
                                'FEATURED',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.amber,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  )
                : Row(
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: theme.colorScheme.primaryContainer,
                        child: Text(
                          '#${i + 1}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Row(
                          children: [
                            Text(
                              pc.title.text.trim().isNotEmpty
                                  ? pc.title.text.trim()
                                  : 'Pack #${i + 1}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (pc.isFeatured) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                      color: Colors.amber.withValues(alpha: 0.5)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.star_rounded,
                                        color: Colors.amber, size: 12),
                                    SizedBox(width: 4),
                                    Text(
                                      'FEATURED GLOW',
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
                      ),
                      // Featured toggle chip
                      FilterChip(
                        avatar: Icon(
                          pc.isFeatured ? Icons.star_rounded : Icons.star_border_rounded,
                          size: 16,
                          color: pc.isFeatured ? Colors.amber : null,
                        ),
                        selected: pc.isFeatured,
                        label: const Text('Gold Glow', style: TextStyle(fontSize: 11)),
                        onSelected: (val) {
                          setState(() {
                            pc.isFeatured = val;
                          });
                        },
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded,
                            color: Colors.redAccent, size: 20),
                        onPressed: () => _removeDiamondPack(i),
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
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Product ID (IAP SKU)',
                          hintText: 'pixel_art_diamonds_500',
                          prefixIcon: Icon(Icons.tag_rounded, size: 18),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: isMobile ? double.infinity : 150,
                      child: TextField(
                        controller: pc.amount,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Diamonds Amount',
                          hintText: '500',
                          prefixIcon: Icon(Icons.diamond_rounded,
                              size: 18, color: Colors.cyan),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: isMobile ? double.infinity : 200,
                      child: TextField(
                        controller: pc.title,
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
                      width: isMobile ? double.infinity : 160,
                      child: TextField(
                        controller: pc.badge,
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
                      width: isMobile ? double.infinity : 160,
                      child: TextField(
                        controller: pc.bonusText,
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
                      width: isMobile ? double.infinity : 130,
                      child: TextField(
                        controller: pc.bonusBombs,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Bonus Bombs',
                          hintText: '0',
                          prefixIcon: Icon(Icons.circle_rounded,
                              size: 14, color: Colors.deepOrange),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: isMobile ? double.infinity : 130,
                      child: TextField(
                        controller: pc.bonusWands,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Bonus Wands',
                          hintText: '0',
                          prefixIcon: Icon(Icons.auto_fix_high_rounded,
                              size: 14, color: Colors.purple),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Live Mini-Card Preview
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.preview_rounded, size: 14, color: Colors.grey),
                      const SizedBox(width: 8),
                      Text(
                        'Store Preview: ',
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const Icon(Icons.diamond_rounded, size: 14, color: Colors.cyan),
                      const SizedBox(width: 4),
                      Text(
                        '${pc.amount.text.trim().isNotEmpty ? pc.amount.text.trim() : "500"} Diamonds',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                      if (pc.badge.text.trim().isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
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
                        const SizedBox(width: 8),
                        Text(
                          pc.bonusText.text.trim(),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.green,
                          ),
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
                      for (final (key, label, def) in group.value.items)
                        SizedBox(
                          width: isMobile ? double.infinity : 260,
                          child: TextField(
                            controller: _fields[key],
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: InputDecoration(
                              labelText: label,
                              helperText: 'Default value: $def',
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
