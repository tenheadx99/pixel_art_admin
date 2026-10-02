import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/flavors.dart';
import '../core/schema/ads_config.dart';
import '../services/config_service.dart';
import '../state/admin_state.dart';

/// Enhanced Ads Configuration screen featuring responsive two-column layout,
/// live AdMob ID validation, test unit auto-fill, flavor cloning, and pacing presets.
class AdsConfigScreen extends StatefulWidget {
  const AdsConfigScreen({super.key});

  @override
  State<AdsConfigScreen> createState() => _AdsConfigScreenState();
}

class _AdsConfigScreenState extends State<AdsConfigScreen> {
  bool _loading = true;
  bool _saving = false;
  bool _isDirty = false;

  bool? _showAds;
  final _banner = TextEditingController();
  final _interstitial = TextEditingController();
  final _rewarded = TextEditingController();
  final _rewardedInterstitial = TextEditingController();
  final _native = TextEditingController();
  final _appOpen = TextEditingController();
  final _interstitialCooldown = TextEditingController();
  final _interstitialMinSession = TextEditingController();
  final _appOpenCooldown = TextEditingController();

  String get _flavorId => context.read<AdminState>().flavor.id;

  static final RegExp _adMobRegex = RegExp(r'^ca-app-pub-\d{16}\/\d{10}$');

  @override
  void initState() {
    super.initState();
    _load();
    for (final c in _controllers) {
      c.addListener(_markDirty);
    }
  }

  void _markDirty() {
    if (!_loading && !_isDirty && mounted) {
      setState(() => _isDirty = true);
    }
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.removeListener(_markDirty);
      c.dispose();
    }
    super.dispose();
  }

  List<TextEditingController> get _controllers => [
        _banner,
        _interstitial,
        _rewarded,
        _rewardedInterstitial,
        _native,
        _appOpen,
        _interstitialCooldown,
        _interstitialMinSession,
        _appOpenCooldown,
      ];

  Future<void> _load() async {
    setState(() => _loading = true);
    final config = await context.read<ConfigService>().loadAds(_flavorId);
    if (!mounted) return;
    setState(() {
      _showAds = config.showAds;
      _banner.text = config.bannerAdUnitId ?? '';
      _interstitial.text = config.interstitialAdUnitId ?? '';
      _rewarded.text = config.rewardedAdUnitId ?? '';
      _rewardedInterstitial.text = config.rewardedInterstitialAdUnitId ?? '';
      _native.text = config.nativeAdUnitId ?? '';
      _appOpen.text = config.appOpenAdUnitId ?? '';
      _interstitialCooldown.text =
          config.interstitialCooldownS?.toString() ?? '';
      _interstitialMinSession.text =
          config.interstitialMinSessionS?.toString() ?? '';
      _appOpenCooldown.text = config.appOpenCooldownS?.toString() ?? '';
      _loading = false;
      _isDirty = false;
    });
  }

  void _fillGoogleTestIds() {
    setState(() {
      _banner.text = 'ca-app-pub-3940256099942544/6300978111';
      _interstitial.text = 'ca-app-pub-3940256099942544/1033173712';
      _rewarded.text = 'ca-app-pub-3940256099942544/5224354917';
      _rewardedInterstitial.text = 'ca-app-pub-3940256099942544/5354046379';
      _native.text = 'ca-app-pub-3940256099942544/2247696110';
      _appOpen.text = 'ca-app-pub-3940256099942544/9257395921';
      _isDirty = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Filled official Google AdMob test IDs for all slots'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _cloneFromOtherFlavor() async {
    final otherFlavors = kFlavors.where((f) => f.id != _flavorId).toList();
    if (otherFlavors.isEmpty) return;

    final selected = await showDialog<Flavor>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clone Ads Config From Flavor'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Copy ad unit IDs and pacing rules from another flavor into this form. Unsaved changes will be replaced.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),
              ...otherFlavors.map(
                (f) => ListTile(
                  leading: CircleAvatar(radius: 8, backgroundColor: f.brandColor),
                  title: Text(f.displayName),
                  subtitle: Text(f.androidAppId, style: const TextStyle(fontSize: 11)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  onTap: () => Navigator.pop(ctx, f),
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
        ],
      ),
    );

    if (selected == null || !mounted) return;

    final sourceConfig = await context.read<ConfigService>().loadAds(selected.id);
    if (!mounted) return;

    setState(() {
      _showAds = sourceConfig.showAds;
      _banner.text = sourceConfig.bannerAdUnitId ?? '';
      _interstitial.text = sourceConfig.interstitialAdUnitId ?? '';
      _rewarded.text = sourceConfig.rewardedAdUnitId ?? '';
      _rewardedInterstitial.text = sourceConfig.rewardedInterstitialAdUnitId ?? '';
      _native.text = sourceConfig.nativeAdUnitId ?? '';
      _appOpen.text = sourceConfig.appOpenAdUnitId ?? '';
      _interstitialCooldown.text =
          sourceConfig.interstitialCooldownS?.toString() ?? '';
      _interstitialMinSession.text =
          sourceConfig.interstitialMinSessionS?.toString() ?? '';
      _appOpenCooldown.text = sourceConfig.appOpenCooldownS?.toString() ?? '';
      _isDirty = true;
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cloned ads config values from ${selected.displayName}'),
        ),
      );
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final config = AdsConfig(
      showAds: _showAds,
      bannerAdUnitId: _banner.text.trim().isEmpty ? null : _banner.text.trim(),
      interstitialAdUnitId:
          _interstitial.text.trim().isEmpty ? null : _interstitial.text.trim(),
      rewardedAdUnitId:
          _rewarded.text.trim().isEmpty ? null : _rewarded.text.trim(),
      rewardedInterstitialAdUnitId: _rewardedInterstitial.text.trim().isEmpty
          ? null
          : _rewardedInterstitial.text.trim(),
      nativeAdUnitId:
          _native.text.trim().isEmpty ? null : _native.text.trim(),
      appOpenAdUnitId:
          _appOpen.text.trim().isEmpty ? null : _appOpen.text.trim(),
      interstitialCooldownS: int.tryParse(_interstitialCooldown.text),
      interstitialMinSessionS: int.tryParse(_interstitialMinSession.text),
      appOpenCooldownS: int.tryParse(_appOpenCooldown.text),
    );
    try {
      await context.read<ConfigService>().saveAds(_flavorId, config);
      if (mounted) {
        setState(() => _isDirty = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                SizedBox(width: 10),
                Text('Ads configuration successfully saved'),
              ],
            ),
            backgroundColor: Colors.green.shade800,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Save failed: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final flavor = context.watch<AdminState>().flavor;
    final theme = Theme.of(context);
    final isDesktop = MediaQuery.of(context).size.width > 920;

    final isMobile = MediaQuery.of(context).size.width < 700;

    return Stack(
      children: [
        ListView(
          padding: EdgeInsets.fromLTRB(
            isMobile ? 16 : 24,
            isMobile ? 16 : 24,
            isMobile ? 16 : 24,
            _isDirty ? (isMobile ? 130 : 100) : 32,
          ),
          children: [
            // Top Header & Action Row
            if (isMobile)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(radius: 6, backgroundColor: flavor.brandColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${flavor.displayName} — Ads Control',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Placements, frequency capping, and fallback rules for ${flavor.androidAppId}.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        onPressed: _cloneFromOtherFlavor,
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: const Text('Clone', style: TextStyle(fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        onPressed: _fillGoogleTestIds,
                        icon: const Icon(Icons.science_outlined, size: 15),
                        label: const Text('Test IDs', style: TextStyle(fontSize: 12)),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Reload',
                        onPressed: _load,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                      ),
                    ],
                  ),
                ],
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(radius: 6, backgroundColor: flavor.brandColor),
                            const SizedBox(width: 8),
                            Text(
                              '${flavor.displayName} — Ads Control',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Manage AdMob placements, frequency capping, and fallback rules for ${flavor.androidAppId}.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _cloneFromOtherFlavor,
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Clone from Flavor'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _fillGoogleTestIds,
                        icon: const Icon(Icons.science_outlined, size: 16),
                        label: const Text('Test IDs'),
                      ),
                      IconButton(
                        tooltip: 'Reload',
                        onPressed: _load,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            const SizedBox(height: 20),

            // Master Ads Switch Card
            _buildMasterSwitchCard(context, flavor),
            const SizedBox(height: 20),

            // 2-Column Responsive Layout
            if (isDesktop)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: _buildAdUnitsCard(context)),
                  const SizedBox(width: 20),
                  Expanded(flex: 4, child: _buildPacingCard(context)),
                ],
              )
            else ...[
              _buildAdUnitsCard(context),
              const SizedBox(height: 20),
              _buildPacingCard(context),
            ],
          ],
        ),

        // Floating Sticky Unsaved Changes Bar
        if (_isDirty)
          Positioned(
            left: isMobile ? 12 : 24,
            right: isMobile ? 12 : 24,
            bottom: isMobile ? 12 : 24,
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(14),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 14 : 20,
                  vertical: isMobile ? 10 : 12,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: 0.5),
                  ),
                ),
                child: isMobile
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.edit_note_rounded,
                                  size: 18, color: theme.colorScheme.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Unsaved changes for ${flavor.displayName}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: _load,
                                child: const Text('Discard', style: TextStyle(fontSize: 12)),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                ),
                                onPressed: _saving ? null : _save,
                                icon: _saving
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.save_rounded, size: 16),
                                label: Text(
                                  _saving ? 'Saving…' : 'Save Changes',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Icon(Icons.edit_note_rounded,
                              color: theme.colorScheme.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'Unsaved Ads Configuration',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  'You have modified ad settings for ${flavor.displayName}.',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: _load,
                            child: const Text('Discard'),
                          ),
                          const SizedBox(width: 8),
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
                            label: Text(_saving ? 'Saving…' : 'Save Changes'),
                          ),
                        ],
                      ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMasterSwitchCard(BuildContext context, Flavor flavor) {
    final statusColor = _showAds == null
        ? Colors.grey
        : (_showAds! ? Colors.green : Colors.red);
    final statusText = _showAds == null
        ? 'DEFAULT'
        : (_showAds! ? 'ENABLED' : 'DISABLED');

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              secondary: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _showAds == false
                      ? Icons.block_rounded
                      : Icons.campaign_rounded,
                  color: statusColor,
                ),
              ),
              title: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  const Text(
                    'Global Ads Delivery',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      statusText,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
              subtitle: Text(
                _showAds == null
                    ? 'No override — mobile app reads Remote Config (${flavor.id == 'original' ? 'pixelyart' : flavor.id}_show_ads) with local fallback.'
                    : (_showAds!
                        ? 'Forced ON: ads will display in this flavor regardless of Remote Config.'
                        : 'Forced OFF: all ads (banner, interstitial, rewarded) are muted in this flavor.'),
                style: const TextStyle(fontSize: 12),
              ),
              value: _showAds ?? false,
              onChanged: (v) {
                setState(() {
                  _showAds = v;
                  _isDirty = true;
                });
              },
            ),
            if (_showAds != null)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 4),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      setState(() {
                        _showAds = null;
                        _isDirty = true;
                      });
                    },
                    icon: const Icon(Icons.undo_rounded, size: 14),
                    label: const Text('Reset to Remote Config default'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdUnitsCard(BuildContext context) {
    const d = AdsConfig.defaults;
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.token_rounded,
                    size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Text(
                  'AdMob Ad Unit Placements',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Enter individual unit IDs. Leave blank to inherit Remote Config or default test units.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 18),
            _adUnitField(
              controller: _banner,
              formatTag: 'BANNER',
              icon: Icons.splitscreen_rounded,
              label: 'Banner Ad Unit ID',
              hint: d.bannerAdUnitId ?? '',
            ),
            _adUnitField(
              controller: _interstitial,
              formatTag: 'INTERSTITIAL',
              icon: Icons.fullscreen_rounded,
              label: 'Interstitial Ad Unit ID',
              hint: d.interstitialAdUnitId ?? '',
            ),
            _adUnitField(
              controller: _rewarded,
              formatTag: 'REWARDED 💎',
              icon: Icons.workspace_premium_rounded,
              label: 'Rewarded Video Ad Unit ID',
              hint: d.rewardedAdUnitId ?? '',
            ),
            _adUnitField(
              controller: _rewardedInterstitial,
              formatTag: 'REWARDED INTERSTITIAL',
              icon: Icons.auto_awesome_motion_rounded,
              label: 'Rewarded Interstitial Ad Unit ID',
              hint: d.rewardedInterstitialAdUnitId ??
                  'ca-app-pub-9064606616675657/5354046379',
            ),
            _adUnitField(
              controller: _native,
              formatTag: 'NATIVE FEED',
              icon: Icons.view_quilt_rounded,
              label: 'Native Ad Unit ID',
              hint: d.nativeAdUnitId ??
                  'ca-app-pub-9064606616675657/2247696110',
            ),
            _adUnitField(
              controller: _appOpen,
              formatTag: 'APP OPEN',
              icon: Icons.launch_rounded,
              label: 'App Open Ad Unit ID',
              hint: d.appOpenAdUnitId ?? '',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPacingCard(BuildContext context) {
    const d = AdsConfig.defaults;
    final theme = Theme.of(context);

    return Column(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.speed_rounded,
                        size: 20, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Text(
                      'Pacing & Frequency Capping',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Controls delay intervals to protect retention and comply with AdMob policy.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
                const SizedBox(height: 18),
                _pacingField(
                  controller: _interstitialCooldown,
                  label: 'Interstitial Cooldown',
                  hint: '${d.interstitialCooldownS} s',
                  presets: [45, 60, 90, 120],
                ),
                const SizedBox(height: 16),
                _pacingField(
                  controller: _interstitialMinSession,
                  label: 'Initial Session Grace Period',
                  hint: '${d.interstitialMinSessionS} s',
                  presets: [15, 30, 45, 60],
                ),
                const SizedBox(height: 16),
                _pacingField(
                  controller: _appOpenCooldown,
                  label: 'App Open Ad Cooldown',
                  hint: '${d.appOpenCooldownS} s',
                  presets: [60, 120, 240, 360],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        // AdMob Compliance Notice Card
        Card(
          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline_rounded,
                    size: 20, color: Colors.blueAccent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'AdMob Best Practice Guidelines',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Ensure interstitial cooldown is at least 45–60 seconds to avoid unexpected clicks. Always provide a grace period (>= 15s) upon app launch before showing fullscreen ads.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _adUnitField({
    required TextEditingController controller,
    required String formatTag,
    required IconData icon,
    required String label,
    required String hint,
  }) {
    final text = controller.text.trim();
    final isValid = text.isEmpty || _adMobRegex.hasMatch(text);
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  formatTag,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: controller,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: InputDecoration(
              hintText: hint,
              isDense: true,
              errorText: isValid ? null : 'Unusual format (expected: ca-app-pub-XXXX/YYYY)',
              prefixIcon: Icon(
                text.isEmpty
                    ? Icons.crop_square_rounded
                    : (_adMobRegex.hasMatch(text)
                        ? Icons.check_circle_rounded
                        : Icons.warning_amber_rounded),
                size: 16,
                color: text.isEmpty
                    ? Colors.grey
                    : (_adMobRegex.hasMatch(text) ? Colors.green : Colors.amber),
              ),
              suffixIcon: text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear override',
                      icon: const Icon(Icons.backspace_outlined, size: 16),
                      onPressed: () {
                        controller.clear();
                        _markDirty();
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pacingField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required List<int> presets,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            hintText: hint,
            suffixText: 'sec',
            isDense: true,
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded, size: 16),
                    onPressed: () {
                      controller.clear();
                      _markDirty();
                    },
                  ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            const Text(
              'Presets: ',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
            for (final p in presets)
              InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () {
                  controller.text = '$p';
                  _markDirty();
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '${p}s',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
