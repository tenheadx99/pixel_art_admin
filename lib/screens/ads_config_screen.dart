import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/flavors.dart';
import '../core/schema/ads_config.dart';
import '../services/config_service.dart';
import '../state/admin_state.dart';
import '../widgets/flavor_icon.dart';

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
  bool _isEditMode = false;
  AdsConfig? _originalConfig;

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
  String get _rcPrefix => _flavorId == 'original' ? 'pixelyart' : _flavorId;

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
      _originalConfig = config;
      _isEditMode = false;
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
      _isEditMode = true;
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

  void _fillFlavorProductionIds() {
    final d = AdsConfig.defaultsForFlavor(_flavorId);
    setState(() {
      _isEditMode = true;
      _banner.text = d.bannerAdUnitId ?? '';
      _interstitial.text = d.interstitialAdUnitId ?? '';
      _rewarded.text = d.rewardedAdUnitId ?? '';
      _rewardedInterstitial.text = d.rewardedInterstitialAdUnitId ?? '';
      _native.text = d.nativeAdUnitId ?? '';
      _appOpen.text = d.appOpenAdUnitId ?? '';
      _isDirty = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Filled official production ad IDs for ${flavorById(_flavorId).displayName}'),
        duration: const Duration(seconds: 2),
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
                  leading: FlavorIcon(flavor: f, size: 28, borderRadius: 7),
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
      _isEditMode = true;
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

  void _showKeysDialog() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final flavor = context.read<AdminState>().flavor;

    final configMap = {
      'showAds': _showAds,
      'bannerAdUnitId': _banner.text.trim().isEmpty ? null : _banner.text.trim(),
      'interstitialAdUnitId':
          _interstitial.text.trim().isEmpty ? null : _interstitial.text.trim(),
      'rewardedAdUnitId':
          _rewarded.text.trim().isEmpty ? null : _rewarded.text.trim(),
      'rewardedInterstitialAdUnitId': _rewardedInterstitial.text.trim().isEmpty
          ? null
          : _rewardedInterstitial.text.trim(),
      'nativeAdUnitId':
          _native.text.trim().isEmpty ? null : _native.text.trim(),
      'appOpenAdUnitId':
          _appOpen.text.trim().isEmpty ? null : _appOpen.text.trim(),
      'interstitialCooldownS': int.tryParse(_interstitialCooldown.text),
      'interstitialMinSessionS': int.tryParse(_interstitialMinSession.text),
      'appOpenCooldownS': int.tryParse(_appOpenCooldown.text),
    };

    final jsonPretty = const JsonEncoder.withIndent('  ').convert(configMap);

    final rcPrefix = flavor.id == 'original' ? 'pixelyart' : flavor.id;
    final d = AdsConfig.defaultsForFlavor(_flavorId);

    final keysList = [
      (
        key: 'showAds',
        rcKey: '${rcPrefix}_show_ads',
        type: 'bool?',
        desc: 'Master switch to force all ads ON or OFF for this flavor',
        current: _showAds?.toString() ?? '(inherits Remote Config)'
      ),
      (
        key: 'bannerAdUnitId',
        rcKey: '${rcPrefix}_banner_ad_unit_id',
        type: 'String?',
        desc: 'AdMob Banner unit ID',
        current: _banner.text.trim().isEmpty
            ? (d.bannerAdUnitId ?? '')
            : _banner.text.trim()
      ),
      (
        key: 'interstitialAdUnitId',
        rcKey: '${rcPrefix}_interstitial_ad_unit_id',
        type: 'String?',
        desc: 'AdMob Interstitial unit ID',
        current: _interstitial.text.trim().isEmpty
            ? (d.interstitialAdUnitId ?? '')
            : _interstitial.text.trim()
      ),
      (
        key: 'rewardedAdUnitId',
        rcKey: '${rcPrefix}_rewarded_ad_unit_id',
        type: 'String?',
        desc: 'AdMob Rewarded Video unit ID',
        current: _rewarded.text.trim().isEmpty
            ? (d.rewardedAdUnitId ?? '')
            : _rewarded.text.trim()
      ),
      (
        key: 'rewardedInterstitialAdUnitId',
        rcKey: '${rcPrefix}_rewarded_interstitial_ad_unit_id',
        type: 'String?',
        desc: 'AdMob Rewarded Interstitial unit ID',
        current: _rewardedInterstitial.text.trim().isEmpty
            ? (d.rewardedInterstitialAdUnitId ?? '')
            : _rewardedInterstitial.text.trim()
      ),
      (
        key: 'nativeAdUnitId',
        rcKey: '${rcPrefix}_native_ad_unit_id',
        type: 'String?',
        desc: 'AdMob Native Ad unit ID',
        current: _native.text.trim().isEmpty
            ? (d.nativeAdUnitId ?? '')
            : _native.text.trim()
      ),
      (
        key: 'appOpenAdUnitId',
        rcKey: '${rcPrefix}_app_open_ad_unit_id',
        type: 'String?',
        desc: 'AdMob App Open unit ID',
        current: _appOpen.text.trim().isEmpty
            ? (d.appOpenAdUnitId ?? '')
            : _appOpen.text.trim()
      ),
      (
        key: 'interstitialCooldownS',
        rcKey: '${rcPrefix}_interstitial_cooldown_s',
        type: 'int?',
        desc: 'Minimum seconds between consecutive interstitials',
        current: _interstitialCooldown.text.trim().isEmpty
            ? '${d.interstitialCooldownS ?? 90}s'
            : '${_interstitialCooldown.text}s'
      ),
      (
        key: 'interstitialMinSessionS',
        rcKey: '${rcPrefix}_interstitial_min_session_s',
        type: 'int?',
        desc: 'Grace period (seconds) after launch before first interstitial',
        current: _interstitialMinSession.text.trim().isEmpty
            ? '${d.interstitialMinSessionS ?? 120}s'
            : '${_interstitialMinSession.text}s'
      ),
      (
        key: 'appOpenCooldownS',
        rcKey: '${rcPrefix}_app_open_cooldown_s',
        type: 'int?',
        desc: 'Minimum seconds between consecutive app open ads',
        current: _appOpenCooldown.text.trim().isEmpty
            ? '${d.appOpenCooldownS ?? 14400}s'
            : '${_appOpenCooldown.text}s'
      ),
    ];

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.key_rounded, size: 20),
            SizedBox(width: 8),
            Text('Ads Configuration Keys & Schema'),
          ],
        ),
        content: SizedBox(
          width: 640,
          child: DefaultTabController(
            length: 2,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant
                          .withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.folder_open_rounded, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Firestore Document Path:',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.bold)),
                            SelectableText(
                              'pixel_art/${flavor.id}/config/ads',
                              style: TextStyle(
                                fontSize: 12,
                                fontFamily: 'monospace',
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy path',
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(
                              text: 'pixel_art/${flavor.id}/config/ads'));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Document path copied to clipboard'),
                              duration: Duration(seconds: 1),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const TabBar(
                  tabs: [
                    Tab(
                      icon: Icon(Icons.list_alt_rounded, size: 16),
                      text: 'Key Reference (10)',
                    ),
                    Tab(
                      icon: Icon(Icons.code_rounded, size: 16),
                      text: 'Active JSON',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 380,
                  child: TabBarView(
                    children: [
                      // Tab 1: Keys list
                      ListView.separated(
                        shrinkWrap: true,
                        itemCount: keysList.length,
                        separatorBuilder: (context, index) => const Divider(height: 1),
                        itemBuilder: (ctx, i) {
                          final item = keysList[i];
                          return ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 2),
                            title: Row(
                              children: [
                                SelectableText(
                                  item.key,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: theme
                                        .colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    item.type,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.desc,
                                    style: const TextStyle(fontSize: 11)),
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    const Icon(Icons.cloud_outlined,
                                        size: 12, color: Colors.orange),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Remote Config: ',
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          color: theme.colorScheme.outline),
                                    ),
                                    SelectableText(
                                      item.rcKey,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontFamily: 'monospace',
                                        color: Colors.orange,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(3),
                                      onTap: () {
                                        Clipboard.setData(
                                            ClipboardData(text: item.rcKey));
                                        ScaffoldMessenger.of(context)
                                            .hideCurrentSnackBar();
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                                'Copied Remote Config key "${item.rcKey}"'),
                                            duration: const Duration(seconds: 1),
                                            behavior:
                                                SnackBarBehavior.floating,
                                            width: 320,
                                          ),
                                        );
                                      },
                                      child: const Padding(
                                        padding: EdgeInsets.all(2.0),
                                        child: Icon(Icons.copy_rounded,
                                            size: 11, color: Colors.orange),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Current: ${item.current}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontFamily: 'monospace',
                                    color: theme.colorScheme.outline,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                            trailing: IconButton(
                              tooltip: 'Copy key name',
                              icon: const Icon(Icons.copy_rounded, size: 14),
                              onPressed: () {
                                Clipboard.setData(
                                    ClipboardData(text: item.key));
                                ScaffoldMessenger.of(context).hideCurrentSnackBar();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Copied key "${item.key}"'),
                                    duration: const Duration(seconds: 1),
                                    behavior: SnackBarBehavior.floating,
                                    width: 260,
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      ),
                      // Tab 2: JSON
                      SingleChildScrollView(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color:
                                isDark ? Colors.black26 : Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant
                                  .withValues(alpha: 0.3),
                            ),
                          ),
                          child: SelectableText(
                            jsonPretty,
                            style: const TextStyle(
                                fontFamily: 'monospace', fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy_all_rounded, size: 16),
            label: const Text('Copy JSON'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: jsonPretty));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Copied JSON payload to clipboard'),
                  duration: Duration(seconds: 1),
                ),
              );
            },
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _copyField(String label, String value) {
    if (value.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$label is empty. Tap "Unlock to Edit" to configure it.'),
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
            Text('Confirm Ads Config Changes'),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Please review the ${diffs.length} change(s) before saving to Firestore & Remote Config:',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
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

    final diffs = <({String name, String oldValue, String newValue})>[];
    if (_originalConfig != null) {
      void check(String name, String? oldVal, String? newVal) {
        final o = (oldVal ?? '').trim();
        final n = (newVal ?? '').trim();
        if (o != n) {
          diffs.add((name: name, oldValue: o, newValue: n));
        }
      }

      check('Global Ads Delivery', _originalConfig!.showAds?.toString(),
          config.showAds?.toString());
      check('Banner Ad Unit ID', _originalConfig!.bannerAdUnitId,
          config.bannerAdUnitId);
      check('Interstitial Ad Unit ID', _originalConfig!.interstitialAdUnitId,
          config.interstitialAdUnitId);
      check('Rewarded Ad Unit ID', _originalConfig!.rewardedAdUnitId,
          config.rewardedAdUnitId);
      check('Rewarded Interstitial Ad Unit ID',
          _originalConfig!.rewardedInterstitialAdUnitId,
          config.rewardedInterstitialAdUnitId);
      check('Native Ad Unit ID', _originalConfig!.nativeAdUnitId,
          config.nativeAdUnitId);
      check('App Open Ad Unit ID', _originalConfig!.appOpenAdUnitId,
          config.appOpenAdUnitId);
      check(
          'Interstitial Cooldown (sec)',
          _originalConfig!.interstitialCooldownS?.toString(),
          config.interstitialCooldownS?.toString());
      check(
          'Interstitial Min Session (sec)',
          _originalConfig!.interstitialMinSessionS?.toString(),
          config.interstitialMinSessionS?.toString());
      check(
          'App Open Cooldown (sec)',
          _originalConfig!.appOpenCooldownS?.toString(),
          config.appOpenCooldownS?.toString());
    }

    if (diffs.isNotEmpty) {
      final confirmed = await _showSaveDiffDialog(context, diffs);
      if (!confirmed) return;
    }

    setState(() => _saving = true);
    try {
      await context.read<ConfigService>().saveAds(_flavorId, config);
      if (mounted) {
        setState(() {
          _originalConfig = config;
          _isEditMode = false;
          _isDirty = false;
        });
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

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: Stack(
        children: [
          ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              isMobile ? 16 : 24,
              isMobile ? 16 : 24,
              isMobile ? 16 : 24,
              _isDirty ? (isMobile ? 130 : 100) : 32,
            ),
            children: [
            // Top Executive Header Card
            Container(
              padding: EdgeInsets.all(isMobile ? 16 : 20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    flavor.brandColor.withValues(alpha: 0.12),
                    Colors.deepPurple.withValues(alpha: 0.08),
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
                          color: Colors.deepPurple.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.deepPurple.withValues(alpha: 0.4)),
                        ),
                        child: const Icon(
                          Icons.campaign_rounded,
                          color: Colors.deepPurpleAccent,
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
                                    '${flavor.displayName} — Ads Control',
                                    style: theme.textTheme.headlineSmall?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      fontSize: isMobile ? 18 : 22,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
                              'Manage AdMob placements, frequency pacing, and fallback rules for ${flavor.androidAppId}.',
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
                  const SizedBox(height: 14),
                  // Metric Pills & Firestore Path
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: (_showAds == null
                                  ? Colors.cyan
                                  : (_showAds! ? Colors.green : Colors.red))
                              .withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: (_showAds == null
                                    ? Colors.cyan
                                    : (_showAds! ? Colors.green : Colors.red))
                                .withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _showAds == null
                                  ? Icons.cloud_outlined
                                  : (_showAds! ? Icons.check_circle_rounded : Icons.block_rounded),
                              size: 14,
                              color: _showAds == null
                                  ? Colors.cyan
                                  : (_showAds! ? Colors.green : Colors.red),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Delivery: ',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                            ),
                            Text(
                              _showAds == null
                                  ? 'REMOTE CONFIG'
                                  : (_showAds! ? 'FORCED ON' : 'FORCED OFF'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: _showAds == null
                                    ? Colors.cyan
                                    : (_showAds! ? Colors.green : Colors.red),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.deepPurple.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.deepPurple.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.token_rounded, size: 14, color: Colors.deepPurpleAccent),
                            const SizedBox(width: 6),
                            const Text('Units Active: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500)),
                            Text(
                              '${[_banner, _interstitial, _rewarded, _rewardedInterstitial, _native, _appOpen].where((c) => c.text.trim().isNotEmpty).length} / 6 Slots',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.deepPurpleAccent),
                            ),
                          ],
                        ),
                      ),
                      if (flavor.admobAppId != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.ad_units_rounded, size: 14, color: Colors.amber),
                              const SizedBox(width: 6),
                              SelectableText(
                                'App ID: ${flavor.admobAppId}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.amber,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.folder_open_rounded, size: 13, color: theme.colorScheme.outline),
                          const SizedBox(width: 4),
                          SelectableText(
                            'pixel_art/${flavor.id}/config/ads',
                            style: TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Action buttons strip
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          backgroundColor: _isEditMode
                              ? Colors.amber.shade700
                              : Colors.teal.withValues(alpha: 0.15),
                          foregroundColor:
                              _isEditMode ? Colors.white : Colors.teal.shade800,
                        ),
                        onPressed: () {
                          setState(() {
                            _isEditMode = !_isEditMode;
                            if (!_isEditMode) FocusScope.of(context).unfocus();
                          });
                        },
                        icon: Icon(
                          _isEditMode
                              ? Icons.lock_open_rounded
                              : Icons.lock_rounded,
                          size: 15,
                        ),
                        label: Text(
                          _isEditMode ? 'Edit Mode ON' : 'Unlock to Edit',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        onPressed: _showKeysDialog,
                        icon: const Icon(Icons.key_rounded, size: 15),
                        label: const Text('View Keys', style: TextStyle(fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        onPressed: _cloneFromOtherFlavor,
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: const Text('Clone From Flavor', style: TextStyle(fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        onPressed: _fillFlavorProductionIds,
                        icon: const Icon(Icons.verified_rounded, size: 15),
                        label: const Text('Fill Flavor IDs', style: TextStyle(fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        onPressed: _fillGoogleTestIds,
                        icon: const Icon(Icons.science_outlined, size: 15),
                        label: const Text('Fill Test IDs', style: TextStyle(fontSize: 12)),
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
              ),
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
    ),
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
                  const _KeyBadge(keyName: 'showAds'),
                  _RcKeyBadge(rcKey: '${_rcPrefix}_show_ads'),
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
              onChanged: _isEditMode
                  ? (v) {
                      setState(() {
                        _showAds = v;
                        _isDirty = true;
                      });
                    }
                  : null,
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
                    onPressed: _isEditMode
                        ? () {
                            setState(() {
                              _showAds = null;
                              _isDirty = true;
                            });
                          }
                        : null,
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
    final d = AdsConfig.defaultsForFlavor(_flavorId);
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
              keyName: 'bannerAdUnitId',
              rcKey: '${_rcPrefix}_banner_ad_unit_id',
              formatTag: 'BANNER',
              icon: Icons.splitscreen_rounded,
              label: 'Banner Ad Unit ID',
              hint: d.bannerAdUnitId ?? '',
            ),
            _adUnitField(
              controller: _interstitial,
              keyName: 'interstitialAdUnitId',
              rcKey: '${_rcPrefix}_interstitial_ad_unit_id',
              formatTag: 'INTERSTITIAL',
              icon: Icons.fullscreen_rounded,
              label: 'Interstitial Ad Unit ID',
              hint: d.interstitialAdUnitId ?? '',
            ),
            _adUnitField(
              controller: _rewarded,
              keyName: 'rewardedAdUnitId',
              rcKey: '${_rcPrefix}_rewarded_ad_unit_id',
              formatTag: 'REWARDED 💎',
              icon: Icons.workspace_premium_rounded,
              label: 'Rewarded Video Ad Unit ID',
              hint: d.rewardedAdUnitId ?? '',
            ),
            _adUnitField(
              controller: _rewardedInterstitial,
              keyName: 'rewardedInterstitialAdUnitId',
              rcKey: '${_rcPrefix}_rewarded_interstitial_ad_unit_id',
              formatTag: 'REWARDED INTERSTITIAL',
              icon: Icons.auto_awesome_motion_rounded,
              label: 'Rewarded Interstitial Ad Unit ID',
              hint: d.rewardedInterstitialAdUnitId ?? '',
            ),
            _adUnitField(
              controller: _native,
              keyName: 'nativeAdUnitId',
              rcKey: '${_rcPrefix}_native_ad_unit_id',
              formatTag: 'NATIVE FEED',
              icon: Icons.view_quilt_rounded,
              label: 'Native Ad Unit ID',
              hint: d.nativeAdUnitId ?? '',
            ),
            _adUnitField(
              controller: _appOpen,
              keyName: 'appOpenAdUnitId',
              rcKey: '${_rcPrefix}_app_open_ad_unit_id',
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
    final d = AdsConfig.defaultsForFlavor(_flavorId);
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
                  keyName: 'interstitialCooldownS',
                  rcKey: '${_rcPrefix}_interstitial_cooldown_s',
                  label: 'Interstitial Cooldown',
                  hint: '${d.interstitialCooldownS} s',
                  presets: [45, 60, 90, 120],
                ),
                const SizedBox(height: 16),
                _pacingField(
                  controller: _interstitialMinSession,
                  keyName: 'interstitialMinSessionS',
                  rcKey: '${_rcPrefix}_interstitial_min_session_s',
                  label: 'Initial Session Grace Period',
                  hint: '${d.interstitialMinSessionS} s',
                  presets: [15, 30, 45, 60],
                ),
                const SizedBox(height: 16),
                _pacingField(
                  controller: _appOpenCooldown,
                  keyName: 'appOpenCooldownS',
                  rcKey: '${_rcPrefix}_app_open_cooldown_s',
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
    required String keyName,
    required String rcKey,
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
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    _KeyBadge(keyName: keyName),
                    _RcKeyBadge(rcKey: rcKey),
                  ],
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
            readOnly: !_isEditMode,
            onTap: !_isEditMode ? () => _copyField(label, text) : null,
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
              suffixIcon: !_isEditMode
                  ? (text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Copy ID',
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          onPressed: () => _copyField(label, text),
                        ))
                  : (text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear override',
                          icon: const Icon(Icons.backspace_outlined, size: 16),
                          onPressed: () {
                            controller.clear();
                            _markDirty();
                          },
                        )),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pacingField({
    required TextEditingController controller,
    required String keyName,
    required String rcKey,
    required String label,
    required String hint,
    required List<int> presets,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            _KeyBadge(keyName: keyName),
            _RcKeyBadge(rcKey: rcKey),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          readOnly: !_isEditMode,
          onTap: !_isEditMode
              ? () => _copyField(label, controller.text)
              : null,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            hintText: hint,
            suffixText: 'sec',
            isDense: true,
            suffixIcon: !_isEditMode
                ? (controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Copy value',
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        onPressed: () =>
                            _copyField(label, controller.text),
                      ))
                : (controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close_rounded, size: 16),
                        onPressed: () {
                          controller.clear();
                          _markDirty();
                        },
                      )),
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
                onTap: _isEditMode
                    ? () {
                        controller.text = '$p';
                        _markDirty();
                      }
                    : () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                                'Tap "Unlock to Edit" above to apply presets.'),
                            duration: Duration(seconds: 1),
                          ),
                        );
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

/// A compact, interactive badge showing a configuration key name with click-to-copy.
class _KeyBadge extends StatelessWidget {
  final String keyName;

  const _KeyBadge({
    required this.keyName,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Tooltip(
      message: 'Firestore Key: "$keyName"\n(Click to copy)',
      waitDuration: const Duration(milliseconds: 300),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () {
          Clipboard.setData(ClipboardData(text: keyName));
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.copy_rounded, color: Colors.white, size: 14),
                  const SizedBox(width: 8),
                  Text('Copied key "$keyName" to clipboard'),
                ],
              ),
              duration: const Duration(seconds: 1),
              behavior: SnackBarBehavior.floating,
              width: 320,
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: isDark
                ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6)
                : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'key: ',
                style: TextStyle(
                  fontSize: 10,
                  color: theme.colorScheme.outline,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                keyName,
                style: TextStyle(
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.copy_rounded,
                size: 10,
                color: theme.colorScheme.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A compact, interactive badge showing the Firebase Remote Config key with click-to-copy.
class _RcKeyBadge extends StatelessWidget {
  final String rcKey;

  const _RcKeyBadge({required this.rcKey});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final orangeColor = isDark ? Colors.orangeAccent : Colors.orange.shade800;

    return Tooltip(
      message: 'Firebase Remote Config Key: "$rcKey"\nClick to copy for Firebase Console',
      waitDuration: const Duration(milliseconds: 300),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () {
          Clipboard.setData(ClipboardData(text: rcKey));
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_done_rounded, color: Colors.white, size: 14),
                  const SizedBox(width: 8),
                  Text('Copied Remote Config key "$rcKey" to clipboard'),
                ],
              ),
              duration: const Duration(seconds: 1),
              behavior: SnackBarBehavior.floating,
              width: 360,
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.orange.withValues(alpha: 0.12)
                : Colors.orange.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: orangeColor.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_outlined,
                size: 10,
                color: orangeColor,
              ),
              const SizedBox(width: 3),
              Text(
                'RC: ',
                style: TextStyle(
                  fontSize: 9.5,
                  color: orangeColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                rcKey,
                style: TextStyle(
                  fontSize: 10,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                  color: orangeColor,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.copy_rounded,
                size: 9.5,
                color: orangeColor.withValues(alpha: 0.8),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
