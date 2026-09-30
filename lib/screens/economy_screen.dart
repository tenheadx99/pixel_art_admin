import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/schema/economy_config.dart';
import '../services/config_service.dart';
import '../state/admin_state.dart';

/// Grouped numeric form over every tunable economy value. The app's built-in
/// default is shown next to each field; a single Save writes the whole doc.
///
/// Note: values only affect app versions that read Firestore config, and
/// startingDiamonds only affects fresh installs — balances live on-device.
class EconomyScreen extends StatefulWidget {
  const EconomyScreen({super.key});

  @override
  State<EconomyScreen> createState() => _EconomyScreenState();
}

class _EconomyScreenState extends State<EconomyScreen> {
  bool _loading = true;
  bool _saving = false;
  bool _isShopEnabled = true;
  final Map<String, TextEditingController> _fields = {};
  final List<_DiamondPackControllers> _packControllers = [];

  String get _flavorId => context.read<AdminState>().flavor.id;

  // (key, label, default) grouped by section — keys match EconomyConfig maps.
  static const _groups = <String, List<(String, String, int)>>{
    'Earning diamonds': [
      ('startingDiamonds', 'Starting balance (fresh installs)', 320),
      ('diamondsPerCompletion', 'Per artwork completion', 50),
      ('diamondsDailyBonus', 'Daily art bonus', 25),
      ('diamondsPerLevelUp', 'Per level-up', 50),
      ('diamondsPerAchievement', 'Per achievement', 15),
      ('doubleRewardMultiplier', '"Watch ad to double" multiplier', 2),
    ],
    'Shop prices (diamonds)': [
      ('diamondCostUnlockArt', 'Unlock a premium artwork', 200),
      ('diamondCostHint', 'Hint', 30),
      ('diamondCostWand', 'Magic wand', 40),
      ('diamondCostBomb', 'Bomb', 40),
      ('diamondCostBrush', 'Brush', 40),
    ],
    'Rewarded ads & purchases': [
      ('hintsPerRewardedAd', 'Hints per rewarded ad', 3),
      ('wandsPerRewardedAd', 'Wands per rewarded ad', 2),
      ('hintsPerPurchase', 'Hints per IAP pack', 5),
      ('wandsPerPurchase', 'Wands per IAP pack', 10),
    ],
    'XP & levels': [
      ('xpPerCell', 'XP per cell', 1),
      ('xpPerCompletion', 'XP per completion', 100),
      ('xpLevelDivisor', 'Level curve divisor', 100),
    ],
    'Milestone gifts (30% / 65% / 100%)': [
      ('milestone30Bomb', 'Bombs at 30%', 1),
      ('milestone65Diamonds', 'Diamonds at 65%', 20),
      ('milestone100Diamonds', 'Diamonds at 100%', 30),
    ],
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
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
        for (final (key, _, _) in group) {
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
    final map = <String, dynamic>{
      'isShopEnabled': _isShopEnabled,
      for (final e in _fields.entries)
        if (int.tryParse(e.value.text.trim()) != null)
          e.key: int.parse(e.value.text.trim()),
    };

    final packMaps = <Map<String, dynamic>>[];
    for (final pc in _packControllers) {
      final pId = pc.productId.text.trim();
      final amt = int.tryParse(pc.amount.text.trim()) ?? 0;
      if (pId.isNotEmpty && amt > 0) {
        packMaps.add({
          'productId': pId,
          'amount': amt,
          'title': pc.title.text.trim(),
          'badge': pc.badge.text.trim(),
          'bonusText': pc.bonusText.text.trim(),
          'isFeatured': pc.isFeatured,
          'bonusBombs': int.tryParse(pc.bonusBombs.text.trim()) ?? 0,
          'bonusWands': int.tryParse(pc.bonusWands.text.trim()) ?? 0,
        });
      }
    }
    map['diamondPacks'] = packMaps;

    try {
      await context
          .read<ConfigService>()
          .saveEconomy(_flavorId, EconomyConfig.fromMap(map));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Economy config saved')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _resetDefaults() {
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
    final isMobile = MediaQuery.of(context).size.width < 768;

    return ListView(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      children: [
        Text(
          '${flavor.displayName} — economy',
          style: isMobile
              ? Theme.of(context).textTheme.titleLarge
              : Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          'Changes apply to app versions that read remote config. Player '
          'balances are stored on-device and are not affected; the starting '
          'balance only applies to fresh installs.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        Card(
          margin: const EdgeInsets.only(bottom: 20),
          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          child: SwitchListTile(
            value: _isShopEnabled,
            onChanged: (val) {
              setState(() {
                _isShopEnabled = val;
              });
            },
            title: const Text('Enable Dynamic Diamond Shop', style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
              _isShopEnabled
                  ? 'Shop is active and accessible to users across the app.'
                  : 'Shop is currently disabled across the app by admin override.',
            ),
            secondary: Icon(
              Icons.storefront_rounded,
              color: _isShopEnabled ? Colors.green : Colors.grey,
              size: 28,
            ),
          ),
        ),
        for (final group in _groups.entries) ...[
          Text(group.key, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final (key, label, def) in group.value)
                SizedBox(
                  width: isMobile ? double.infinity : 260,
                  child: TextField(
                    controller: _fields[key],
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: label,
                      helperText: 'default: $def',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
        ],
        // Dynamic Diamond IAP Packs Section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Dynamic Diamond IAP Packs & Featured Bundles',
                style: Theme.of(context).textTheme.titleMedium),
            TextButton.icon(
              onPressed: _addDiamondPack,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Pack'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Configure Google Play / App Store consumable product IDs, diamond rewards, featured highlights, and bonus powerups.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        for (int i = 0; i < _packControllers.length; i++) ...[
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Pack #${i + 1}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          if (_packControllers[i].isFeatured) ...[
                            const SizedBox(width: 8),
                            const Chip(
                              label: Text('MOST POPULAR / FEATURED', style: TextStyle(fontSize: 10, color: Colors.amber)),
                              backgroundColor: Colors.black87,
                            ),
                          ],
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded,
                            color: Colors.redAccent),
                        onPressed: () => _removeDiamondPack(i),
                        tooltip: 'Remove Pack',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 220,
                        child: TextField(
                          controller: _packControllers[i].productId,
                          decoration: const InputDecoration(
                            labelText: 'Product ID (IAP)',
                            hintText: 'e.g. pixel_art_diamonds_500',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 130,
                        child: TextField(
                          controller: _packControllers[i].amount,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Diamonds',
                            hintText: 'e.g. 500',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 180,
                        child: TextField(
                          controller: _packControllers[i].title,
                          decoration: const InputDecoration(
                            labelText: 'Pack Title',
                            hintText: 'e.g. Bag of Diamonds',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 150,
                        child: TextField(
                          controller: _packControllers[i].badge,
                          decoration: const InputDecoration(
                            labelText: 'Badge (Ribbon)',
                            hintText: 'e.g. MOST POPULAR',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 150,
                        child: TextField(
                          controller: _packControllers[i].bonusText,
                          decoration: const InputDecoration(
                            labelText: 'Bonus Text',
                            hintText: 'e.g. +50% EXTRA',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: _packControllers[i].bonusBombs,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Bonus Bombs',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: _packControllers[i].bonusWands,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Bonus Wands',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      FilterChip(
                        selected: _packControllers[i].isFeatured,
                        label: const Text('Gold Featured Glow'),
                        onSelected: (val) {
                          setState(() {
                            _packControllers[i].isFeatured = val;
                          });
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_rounded),
              label: Text(_saving ? 'Saving…' : 'Save economy config'),
            ),
            OutlinedButton(
              onPressed: _resetDefaults,
              child: const Text('Reset all to defaults'),
            ),
          ],
        ),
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


