import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/schema/economy_config.dart';
import '../services/config_service.dart';
import '../state/admin_state.dart';

/// Screen for managing VIP Pass, Subscriptions, and In-App Purchase Paywall
/// configurations per flavor.
class VipSubscriptionScreen extends StatefulWidget {
  const VipSubscriptionScreen({super.key});

  @override
  State<VipSubscriptionScreen> createState() => _VipSubscriptionScreenState();
}

class _VipSubscriptionScreenState extends State<VipSubscriptionScreen>
    with SingleTickerProviderStateMixin {
  bool _loading = true;
  bool _saving = false;
  bool _isEditMode = false;
  PaywallConfig? _originalPaywall;
  late TabController _tabController;

  // Controllers
  final _plusYearlyId = TextEditingController();
  final _plusYearlyPrice = TextEditingController();
  final _plusYearlyOffer = TextEditingController();

  final _plusMonthlyId = TextEditingController();
  final _plusMonthlyPrice = TextEditingController();
  final _plusMonthlyOffer = TextEditingController();

  final _plusWeeklyId = TextEditingController();
  final _plusWeeklyPrice = TextEditingController();
  final _plusWeeklyOffer = TextEditingController();

  final _plus1DayId = TextEditingController();
  final _plus1DayPrice = TextEditingController();
  final _plus1DayOffer = TextEditingController();

  final _removeAdsId = TextEditingController();
  final _removeAdsPrice = TextEditingController();
  final _removeAdsOffer = TextEditingController();

  final _lifetimeId = TextEditingController();
  final _lifetimePrice = TextEditingController();

  // Global toggle & A/B testing & Paywall options
  bool _isVipSubscriptionEnabled = true;
  String _defaultPlan = 'yearly';
  bool _showYearlyPlan = true;
  bool _showMonthlyPlan = true;
  bool _showWeeklyPlan = true;
  bool _show1DayPlan = true;
  bool _showRemoveAdsPlan = true;
  bool _showLifetimePlan = true;

  bool _showUrgencyTimer = true;
  final _urgencyDurationHours = TextEditingController();
  final _urgencyHeadline = TextEditingController();

  String get _flavorId => context.read<AdminState>().flavor.id;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _plusYearlyId.dispose();
    _plusYearlyPrice.dispose();
    _plusYearlyOffer.dispose();
    _plusMonthlyId.dispose();
    _plusMonthlyPrice.dispose();
    _plusMonthlyOffer.dispose();
    _plusWeeklyId.dispose();
    _plusWeeklyPrice.dispose();
    _plusWeeklyOffer.dispose();
    _plus1DayId.dispose();
    _plus1DayPrice.dispose();
    _plus1DayOffer.dispose();
    _removeAdsId.dispose();
    _removeAdsPrice.dispose();
    _removeAdsOffer.dispose();
    _lifetimeId.dispose();
    _lifetimePrice.dispose();
    _urgencyDurationHours.dispose();
    _urgencyHeadline.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final eco = await context.read<ConfigService>().loadEconomy(_flavorId);
    if (!mounted) return;
    final pw = eco.paywall;

    setState(() {
      _plusYearlyId.text = pw.plusYearlyProductId;
      _plusYearlyPrice.text = pw.plusYearlyFallbackPrice;
      _plusYearlyOffer.text = pw.plusYearlyOffer;

      _plusMonthlyId.text = pw.plusMonthlyProductId;
      _plusMonthlyPrice.text = pw.plusMonthlyFallbackPrice;
      _plusMonthlyOffer.text = pw.plusMonthlyOffer;

      _plusWeeklyId.text = pw.plusWeeklyProductId;
      _plusWeeklyPrice.text = pw.plusWeeklyFallbackPrice;
      _plusWeeklyOffer.text = pw.plusWeeklyOffer;

      _plus1DayId.text = pw.plus1DayProductId;
      _plus1DayPrice.text = pw.plus1DayFallbackPrice;
      _plus1DayOffer.text = pw.plus1DayOffer;

      _removeAdsId.text = pw.removeAdsProductId;
      _removeAdsPrice.text = pw.removeAdsFallbackPrice;
      _removeAdsOffer.text = pw.removeAdsOffer;

      _lifetimeId.text = pw.lifetimeProductId;
      _lifetimePrice.text = pw.lifetimeFallbackPrice;

      _isVipSubscriptionEnabled = pw.isVipSubscriptionEnabled;
      _defaultPlan = pw.defaultPlan;
      _showYearlyPlan = pw.showYearlyPlan;
      _showMonthlyPlan = pw.showMonthlyPlan;
      _showWeeklyPlan = pw.showWeeklyPlan;
      _show1DayPlan = pw.show1DayPlan;
      _showRemoveAdsPlan = pw.showRemoveAdsPlan;
      _showLifetimePlan = pw.showLifetimePlan;

      _showUrgencyTimer = pw.showUrgencyTimer;
      _urgencyDurationHours.text = '${pw.urgencyDurationHours}';
      _urgencyHeadline.text = pw.urgencyHeadline;
      _originalPaywall = pw;
      _isEditMode = false;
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
            Text('Confirm VIP & Subscription Changes'),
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
    final paywall = PaywallConfig(
      isVipSubscriptionEnabled: _isVipSubscriptionEnabled,
      plus1DayProductId: _plus1DayId.text.trim(),
      plusWeeklyProductId: _plusWeeklyId.text.trim(),
      plusMonthlyProductId: _plusMonthlyId.text.trim(),
      plusYearlyProductId: _plusYearlyId.text.trim(),
      removeAdsProductId: _removeAdsId.text.trim(),
      lifetimeProductId: _lifetimeId.text.trim(),
      plus1DayFallbackPrice: _plus1DayPrice.text.trim(),
      plusWeeklyFallbackPrice: _plusWeeklyPrice.text.trim(),
      plusMonthlyFallbackPrice: _plusMonthlyPrice.text.trim(),
      plusYearlyFallbackPrice: _plusYearlyPrice.text.trim(),
      removeAdsFallbackPrice: _removeAdsPrice.text.trim(),
      lifetimeFallbackPrice: _lifetimePrice.text.trim(),
      plus1DayOffer: _plus1DayOffer.text.trim(),
      plusWeeklyOffer: _plusWeeklyOffer.text.trim(),
      plusMonthlyOffer: _plusMonthlyOffer.text.trim(),
      plusYearlyOffer: _plusYearlyOffer.text.trim(),
      removeAdsOffer: _removeAdsOffer.text.trim(),
      defaultPlan: _defaultPlan,
      show1DayPlan: _show1DayPlan,
      showWeeklyPlan: _showWeeklyPlan,
      showMonthlyPlan: _showMonthlyPlan,
      showYearlyPlan: _showYearlyPlan,
      showRemoveAdsPlan: _showRemoveAdsPlan,
      showLifetimePlan: _showLifetimePlan,
      showUrgencyTimer: _showUrgencyTimer,
      urgencyDurationHours:
          int.tryParse(_urgencyDurationHours.text.trim()) ?? 24,
      urgencyHeadline: _urgencyHeadline.text.trim(),
    );

    final diffs = <({String name, String oldValue, String newValue})>[];
    if (_originalPaywall != null) {
      void check(String name, dynamic oldVal, dynamic newVal) {
        final o = (oldVal?.toString() ?? '').trim();
        final n = (newVal?.toString() ?? '').trim();
        if (o != n) {
          diffs.add((name: name, oldValue: o, newValue: n));
        }
      }

      check('VIP Master Enabled', _originalPaywall!.isVipSubscriptionEnabled,
          paywall.isVipSubscriptionEnabled);
      check('Default Pre-Selected Plan', _originalPaywall!.defaultPlan,
          paywall.defaultPlan);
      check('Yearly VIP SKU', _originalPaywall!.plusYearlyProductId,
          paywall.plusYearlyProductId);
      check('Yearly VIP Price', _originalPaywall!.plusYearlyFallbackPrice,
          paywall.plusYearlyFallbackPrice);
      check('Monthly VIP SKU', _originalPaywall!.plusMonthlyProductId,
          paywall.plusMonthlyProductId);
      check('Monthly VIP Price', _originalPaywall!.plusMonthlyFallbackPrice,
          paywall.plusMonthlyFallbackPrice);
      check('Weekly VIP SKU', _originalPaywall!.plusWeeklyProductId,
          paywall.plusWeeklyProductId);
      check('Weekly VIP Price', _originalPaywall!.plusWeeklyFallbackPrice,
          paywall.plusWeeklyFallbackPrice);
      check('24-Hour Pass SKU', _originalPaywall!.plus1DayProductId,
          paywall.plus1DayProductId);
      check('Remove Ads SKU', _originalPaywall!.removeAdsProductId,
          paywall.removeAdsProductId);
      check('Lifetime VIP SKU', _originalPaywall!.lifetimeProductId,
          paywall.lifetimeProductId);
      check('Urgency Timer Active', _originalPaywall!.showUrgencyTimer,
          paywall.showUrgencyTimer);
      check('Urgency Duration (Hours)', _originalPaywall!.urgencyDurationHours,
          paywall.urgencyDurationHours);
      check('Urgency Headline', _originalPaywall!.urgencyHeadline,
          paywall.urgencyHeadline);
    }

    if (diffs.isNotEmpty) {
      final confirmed = await _showSaveDiffDialog(context, diffs);
      if (!confirmed) return;
    }

    setState(() => _saving = true);

    try {
      await context.read<ConfigService>().savePaywall(_flavorId, paywall);
      if (mounted) {
        setState(() {
          _originalPaywall = paywall;
          _isEditMode = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                Icon(Icons.check_circle_rounded, color: Colors.white),
                SizedBox(width: 8),
                Text('VIP Pass & Subscription configuration saved successfully'),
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
            content: Text('Failed to save configuration: $e'),
            backgroundColor: Colors.red.shade700,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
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
            Text('Reset to Defaults?'),
          ],
        ),
        content: const Text(
          'This will overwrite all current VIP and subscription settings with default values. Unsaved changes will be lost.',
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
              const pw = PaywallConfig();
              setState(() {
                _plusYearlyId.text = pw.plusYearlyProductId;
                _plusYearlyPrice.text = pw.plusYearlyFallbackPrice;
                _plusYearlyOffer.text = pw.plusYearlyOffer;

                _plusMonthlyId.text = pw.plusMonthlyProductId;
                _plusMonthlyPrice.text = pw.plusMonthlyFallbackPrice;
                _plusMonthlyOffer.text = pw.plusMonthlyOffer;

                _plusWeeklyId.text = pw.plusWeeklyProductId;
                _plusWeeklyPrice.text = pw.plusWeeklyFallbackPrice;
                _plusWeeklyOffer.text = pw.plusWeeklyOffer;

                _plus1DayId.text = pw.plus1DayProductId;
                _plus1DayPrice.text = pw.plus1DayFallbackPrice;
                _plus1DayOffer.text = pw.plus1DayOffer;

                _removeAdsId.text = pw.removeAdsProductId;
                _removeAdsPrice.text = pw.removeAdsFallbackPrice;
                _removeAdsOffer.text = pw.removeAdsOffer;

                _lifetimeId.text = pw.lifetimeProductId;
                _lifetimePrice.text = pw.lifetimeFallbackPrice;

                _isVipSubscriptionEnabled = pw.isVipSubscriptionEnabled;
                _defaultPlan = pw.defaultPlan;
                _showYearlyPlan = pw.showYearlyPlan;
                _showMonthlyPlan = pw.showMonthlyPlan;
                _showWeeklyPlan = pw.showWeeklyPlan;
                _show1DayPlan = pw.show1DayPlan;
                _showRemoveAdsPlan = pw.showRemoveAdsPlan;
                _showLifetimePlan = pw.showLifetimePlan;

                _showUrgencyTimer = pw.showUrgencyTimer;
                _urgencyDurationHours.text = '${pw.urgencyDurationHours}';
                _urgencyHeadline.text = pw.urgencyHeadline;
                _isEditMode = true;
              });
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Restored VIP Pass & Subscription defaults'),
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

  void _showLivePaywallPreviewModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _VipPaywallLivePreviewSheet(
        isEnabled: _isVipSubscriptionEnabled,
        defaultPlan: _defaultPlan,
        showUrgencyTimer: _showUrgencyTimer,
        urgencyHours: _urgencyDurationHours.text.trim(),
        urgencyHeadline: _urgencyHeadline.text.trim(),
        plans: [
          if (_showYearlyPlan)
            _PreviewPlanItem(
              id: 'yearly',
              title: 'Yearly VIP Pass',
              price: _plusYearlyPrice.text.trim().isNotEmpty ? _plusYearlyPrice.text.trim() : '\$29.99 / yr',
              offer: _plusYearlyOffer.text.trim().isNotEmpty ? _plusYearlyOffer.text.trim() : 'Save 65% Best Value',
              isBestValue: true,
            ),
          if (_showMonthlyPlan)
            _PreviewPlanItem(
              id: 'monthly',
              title: 'Monthly VIP Pass',
              price: _plusMonthlyPrice.text.trim().isNotEmpty ? _plusMonthlyPrice.text.trim() : '\$7.99 / mo',
              offer: _plusMonthlyOffer.text.trim().isNotEmpty ? _plusMonthlyOffer.text.trim() : 'Most Popular',
              isBestValue: false,
            ),
          if (_showWeeklyPlan)
            _PreviewPlanItem(
              id: 'weekly',
              title: 'Weekly VIP Pass',
              price: _plusWeeklyPrice.text.trim().isNotEmpty ? _plusWeeklyPrice.text.trim() : '\$2.99 / wk',
              offer: _plusWeeklyOffer.text.trim().isNotEmpty ? _plusWeeklyOffer.text.trim() : '7 Days Free Trial',
              isBestValue: false,
            ),
          if (_show1DayPlan)
            _PreviewPlanItem(
              id: '1day',
              title: '24-Hour Day Pass',
              price: _plus1DayPrice.text.trim().isNotEmpty ? _plus1DayPrice.text.trim() : '\$0.99 / day',
              offer: _plus1DayOffer.text.trim().isNotEmpty ? _plus1DayOffer.text.trim() : '24-Hour Pass',
              isBestValue: false,
            ),
          if (_showRemoveAdsPlan)
            _PreviewPlanItem(
              id: 'remove_ads',
              title: 'Remove Ads',
              price: _removeAdsPrice.text.trim().isNotEmpty ? _removeAdsPrice.text.trim() : '\$4.99',
              offer: _removeAdsOffer.text.trim().isNotEmpty ? _removeAdsOffer.text.trim() : 'One-Time Purchase',
              isBestValue: false,
            ),
          if (_showLifetimePlan)
            _PreviewPlanItem(
              id: 'lifetime',
              title: 'Lifetime Pro',
              price: _lifetimePrice.text.trim().isNotEmpty ? _lifetimePrice.text.trim() : '\$19.99',
              offer: 'Forever Access',
              isBestValue: false,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final flavor = context.watch<AdminState>().flavor;
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 768;

    final activePlansCount = [
      _showYearlyPlan,
      _showMonthlyPlan,
      _showWeeklyPlan,
      _show1DayPlan,
      _showRemoveAdsPlan,
      _showLifetimePlan,
    ].where((e) => e).length;

    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.all(isMobile ? 16 : 24),
          children: [
          // Header Card with Royal Tint
          Container(
            padding: EdgeInsets.all(isMobile ? 16 : 20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  flavor.brandColor.withValues(alpha: 0.12),
                  Colors.amber.withValues(alpha: 0.1),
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
                        color: Colors.amber.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
                      ),
                      child: const Icon(
                        Icons.workspace_premium_rounded,
                        color: Colors.amber,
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
                                  'VIP Pass & Subscription Plans',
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
                            'Configure IAP subscription tiers, conversion A/B test defaults, countdown discount timers, and product SKUs.',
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
                // Overview metrics badges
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
                    _buildMetricChip(
                      icon: _isVipSubscriptionEnabled ? Icons.power_settings_new_rounded : Icons.power_off_rounded,
                      label: 'VIP Status',
                      value: _isVipSubscriptionEnabled ? 'ENABLED' : 'DISABLED',
                      color: _isVipSubscriptionEnabled ? Colors.green : Colors.red,
                    ),
                    _buildMetricChip(
                      icon: Icons.checklist_rounded,
                      label: 'Active Plans',
                      value: '$activePlansCount / 6 Enabled',
                      color: Colors.teal,
                    ),
                    _buildMetricChip(
                      icon: Icons.star_rounded,
                      label: 'Default Pre-Selected',
                      value: _planDisplayName(_defaultPlan),
                      color: Colors.amber,
                    ),
                    _buildMetricChip(
                      icon: Icons.timer_outlined,
                      label: 'Countdown Banner',
                      value: _showUrgencyTimer
                          ? '${_urgencyDurationHours.text.trim()}h Active'
                          : 'Disabled',
                      color: _showUrgencyTimer ? Colors.deepOrange : Colors.grey,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.remove_red_eye_rounded, size: 16, color: Colors.amber),
                      label: const Text('Live Paywall Preview', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      backgroundColor: Colors.amber.withValues(alpha: 0.12),
                      side: BorderSide(color: Colors.amber.withValues(alpha: 0.5)),
                      onPressed: _showLivePaywallPreviewModal,
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Master Switch Card for VIP & Subscriptions
          Card(
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: _isVipSubscriptionEnabled
                    ? Colors.green.withValues(alpha: 0.5)
                    : Colors.red.withValues(alpha: 0.5),
                width: 1.5,
              ),
            ),
            color: _isVipSubscriptionEnabled
                ? Colors.green.withValues(alpha: 0.06)
                : Colors.red.withValues(alpha: 0.06),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SwitchListTile(
                value: _isVipSubscriptionEnabled,
                onChanged: _isEditMode
                    ? (val) {
                        setState(() {
                          _isVipSubscriptionEnabled = val;
                        });
                      }
                    : null,
                secondary: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _isVipSubscriptionEnabled
                        ? Colors.green.withValues(alpha: 0.15)
                        : Colors.red.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _isVipSubscriptionEnabled
                        ? Icons.check_circle_rounded
                        : Icons.cancel_rounded,
                    color: _isVipSubscriptionEnabled ? Colors.green : Colors.red,
                    size: 26,
                  ),
                ),
                title: Text(
                  'VIP & Subscription Feature',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  _isVipSubscriptionEnabled
                      ? 'VIP Pass & Subscription features are ENABLED. Users will see VIP paywalls and subscription options.'
                      : 'VIP Pass & Subscription features are DISABLED. All VIP paywalls and subscription options are turned off in the app.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Tab Bar for clean organization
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
                  icon: const Icon(Icons.card_membership_rounded, size: 18),
                  text: isMobile ? 'Plans & Tiers ($activePlansCount/6)' : 'Subscription Plans & Tiers ($activePlansCount/6 active)',
                ),
                Tab(
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  text: isMobile ? 'A/B & Urgency' : 'Paywall A/B & Urgency Settings',
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Tab Contents inside a responsive view
          AnimatedBuilder(
            animation: _tabController,
            builder: (context, _) {
              if (_tabController.index == 0) {
                return _buildPlansTab(context, isMobile);
              } else {
                return _buildSettingsTab(context, isMobile, flavor);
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
                          label: Text(_saving ? 'Saving...' : 'Save VIP Config'),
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
                              : 'Save VIP & Subscription Config'),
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
                          'Changes take effect on app clients next startup',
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
    ),
  );
}

  Widget _buildMetricChip({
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

  String _planDisplayName(String key) {
    switch (key) {
      case 'yearly':
        return 'Yearly VIP';
      case 'monthly':
        return 'Monthly VIP';
      case 'weekly':
        return 'Weekly VIP';
      case '1day':
        return '24-Hour Pass';
      case 'remove_ads':
        return 'Remove Ads';
      case 'lifetime':
        return 'Lifetime Pro';
      default:
        return key;
    }
  }

  // TAB 1: Plans
  Widget _buildPlansTab(BuildContext context, bool isMobile) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildPlanCard(
          title: 'Yearly VIP Pass',
          subtitle: 'Highest LTV & conversion tier. Typically bundled with best discount.',
          icon: Icons.workspace_premium_rounded,
          accentColor: Colors.amber,
          isRecommended: true,
          isDefault: _defaultPlan == 'yearly',
          isEnabled: _showYearlyPlan,
          onToggleEnabled: (v) => setState(() => _showYearlyPlan = v),
          onSetDefault: () => setState(() => _defaultPlan = 'yearly'),
          productIdController: _plusYearlyId,
          priceController: _plusYearlyPrice,
          offerController: _plusYearlyOffer,
          pricePlaceholder: '\$29.99 / yr',
          offerPlaceholder: 'Save 65% Best Value',
          productIdPlaceholder: 'pixel_art_plus_yearly',
          isMobile: isMobile,
        ),
        const SizedBox(height: 14),
        _buildPlanCard(
          title: 'Monthly VIP Pass',
          subtitle: 'Mid-tier monthly recurring subscription for steady retention.',
          icon: Icons.diamond_outlined,
          accentColor: Colors.purpleAccent,
          isRecommended: false,
          isDefault: _defaultPlan == 'monthly',
          isEnabled: _showMonthlyPlan,
          onToggleEnabled: (v) => setState(() => _showMonthlyPlan = v),
          onSetDefault: () => setState(() => _defaultPlan = 'monthly'),
          productIdController: _plusMonthlyId,
          priceController: _plusMonthlyPrice,
          offerController: _plusMonthlyOffer,
          pricePlaceholder: '\$7.99 / mo',
          offerPlaceholder: 'Most Popular',
          productIdPlaceholder: 'pixel_art_plus_monthly',
          isMobile: isMobile,
        ),
        const SizedBox(height: 14),
        _buildPlanCard(
          title: 'Weekly VIP Pass',
          subtitle: 'Low barrier entry with optional trial duration.',
          icon: Icons.flash_on_rounded,
          accentColor: Colors.blueAccent,
          isRecommended: false,
          isDefault: _defaultPlan == 'weekly',
          isEnabled: _showWeeklyPlan,
          onToggleEnabled: (v) => setState(() => _showWeeklyPlan = v),
          onSetDefault: () => setState(() => _defaultPlan = 'weekly'),
          productIdController: _plusWeeklyId,
          priceController: _plusWeeklyPrice,
          offerController: _plusWeeklyOffer,
          pricePlaceholder: '\$2.99 / wk',
          offerPlaceholder: '7 Days Free Trial',
          productIdPlaceholder: 'pixel_art_plus_weekly',
          isMobile: isMobile,
        ),
        const SizedBox(height: 14),
        _buildPlanCard(
          title: '24-Hour Day Pass',
          subtitle: 'Micro-purchase for instant impulse unblocking without recurring fee.',
          icon: Icons.hourglass_top_rounded,
          accentColor: Colors.teal,
          isRecommended: false,
          isDefault: _defaultPlan == '1day',
          isEnabled: _show1DayPlan,
          onToggleEnabled: (v) => setState(() => _show1DayPlan = v),
          onSetDefault: () => setState(() => _defaultPlan = '1day'),
          productIdController: _plus1DayId,
          priceController: _plus1DayPrice,
          offerController: _plus1DayOffer,
          pricePlaceholder: '\$0.99 / day',
          offerPlaceholder: '24-Hour Pass',
          productIdPlaceholder: 'pixel_art_plus_1day',
          isMobile: isMobile,
        ),
        const SizedBox(height: 14),
        _buildPlanCard(
          title: 'Standalone Remove Ads',
          subtitle: 'Non-consumable IAP strictly for removing interstitial and banner ads.',
          icon: Icons.block_flipped,
          accentColor: Colors.deepOrangeAccent,
          isRecommended: false,
          isDefault: _defaultPlan == 'remove_ads',
          isEnabled: _showRemoveAdsPlan,
          onToggleEnabled: (v) => setState(() => _showRemoveAdsPlan = v),
          onSetDefault: () => setState(() => _defaultPlan = 'remove_ads'),
          productIdController: _removeAdsId,
          priceController: _removeAdsPrice,
          offerController: _removeAdsOffer,
          pricePlaceholder: '\$4.99',
          offerPlaceholder: 'One-Time Purchase',
          productIdPlaceholder: 'pixel_art_remove_ads',
          isMobile: isMobile,
        ),
        const SizedBox(height: 14),
        _buildPlanCard(
          title: 'Lifetime Pro',
          subtitle: 'Permanent all-access lifetime unlock for VIP artwork & features.',
          icon: Icons.all_inclusive_rounded,
          accentColor: Colors.indigoAccent,
          isRecommended: false,
          isDefault: _defaultPlan == 'lifetime',
          isEnabled: _showLifetimePlan,
          onToggleEnabled: (v) => setState(() => _showLifetimePlan = v),
          onSetDefault: () => setState(() => _defaultPlan = 'lifetime'),
          productIdController: _lifetimeId,
          priceController: _lifetimePrice,
          pricePlaceholder: '\$19.99',
          productIdPlaceholder: 'pixel_art_pro',
          isMobile: isMobile,
        ),
      ],
    );
  }

  Widget _buildPlanCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required bool isRecommended,
    required bool isDefault,
    required bool isEnabled,
    required ValueChanged<bool> onToggleEnabled,
    required VoidCallback onSetDefault,
    required TextEditingController productIdController,
    required TextEditingController priceController,
    TextEditingController? offerController,
    required String pricePlaceholder,
    String? offerPlaceholder,
    required String productIdPlaceholder,
    required bool isMobile,
  }) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: isEnabled
            ? theme.colorScheme.surface
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDefault
              ? accentColor
              : (isEnabled
                  ? theme.colorScheme.outlineVariant.withValues(alpha: 0.7)
                  : theme.colorScheme.outlineVariant.withValues(alpha: 0.3)),
          width: isDefault ? 2 : 1,
        ),
        boxShadow: isDefault
            ? [
                BoxShadow(
                  color: accentColor.withValues(alpha: 0.15),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                )
              ]
            : null,
      ),
      child: Column(
        children: [
          // Plan Header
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
                              color: accentColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(icon, color: accentColor, size: 20),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              title,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Switch(
                            value: isEnabled,
                            onChanged: onToggleEnabled,
                            activeThumbColor: accentColor,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (isRecommended) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
                              ),
                              child: const Text(
                                'RECOMMENDED',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.amber,
                                ),
                              ),
                            ),
                          ],
                          if (isDefault) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'DEFAULT PRE-SELECTED',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ],
                          if (!isDefault && isEnabled)
                            ActionChip(
                              avatar: const Icon(Icons.radio_button_unchecked, size: 13),
                              label: const Text('Set Default', style: TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              onPressed: onSetDefault,
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(icon, color: accentColor, size: 20),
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
                                    title,
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (isRecommended) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.amber.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
                                    ),
                                    child: const Text(
                                      'RECOMMENDED',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.amber,
                                      ),
                                    ),
                                  ),
                                ],
                                if (isDefault) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'DEFAULT PRE-SELECTED',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      if (!isDefault && isEnabled)
                        ActionChip(
                          avatar: const Icon(Icons.radio_button_unchecked, size: 13),
                          label: const Text('Set Default', style: TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          onPressed: _isEditMode ? onSetDefault : null,
                        ),
                      const SizedBox(width: 6),
                      Switch(
                        value: isEnabled,
                        onChanged: _isEditMode ? onToggleEnabled : null,
                        activeThumbColor: accentColor,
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
                      width: isMobile ? double.infinity : 280,
                      child: TextField(
                        controller: productIdController,
                        enabled: isEnabled,
                        readOnly: !_isEditMode,
                        onTap: !_isEditMode
                            ? () => _copyField('$title SKU', productIdController.text)
                            : null,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Product ID (IAP SKU)',
                          hintText: productIdPlaceholder,
                          prefixIcon: const Icon(Icons.tag_rounded, size: 18),
                          suffixIcon: !_isEditMode && productIdController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.copy_rounded, size: 16),
                                  tooltip: 'Copy SKU',
                                  onPressed: () => _copyField('$title SKU', productIdController.text),
                                )
                              : null,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: isMobile ? double.infinity : 180,
                      child: TextField(
                        controller: priceController,
                        enabled: isEnabled,
                        readOnly: !_isEditMode,
                        onTap: !_isEditMode
                            ? () => _copyField('$title Price', priceController.text)
                            : null,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Fallback Price',
                          hintText: pricePlaceholder,
                          prefixIcon: const Icon(Icons.attach_money_rounded, size: 18),
                          suffixIcon: !_isEditMode && priceController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.copy_rounded, size: 16),
                                  tooltip: 'Copy Price',
                                  onPressed: () => _copyField('$title Price', priceController.text),
                                )
                              : null,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    if (offerController != null)
                      SizedBox(
                        width: isMobile ? double.infinity : 220,
                        child: TextField(
                          controller: offerController,
                          enabled: isEnabled,
                          readOnly: !_isEditMode,
                          onTap: !_isEditMode
                              ? () => _copyField('$title Offer', offerController.text)
                              : null,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Offer Subtitle / Badge',
                            hintText: offerPlaceholder,
                            prefixIcon: const Icon(Icons.loyalty_rounded, size: 18),
                            suffixIcon: !_isEditMode && offerController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.copy_rounded, size: 16),
                                    tooltip: 'Copy Offer',
                                    onPressed: () => _copyField('$title Offer', offerController.text),
                                  )
                                : null,
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                // Mini Live Paywall Option Preview
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDefault
                        ? accentColor.withValues(alpha: 0.1)
                        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isDefault
                          ? accentColor.withValues(alpha: 0.4)
                          : Colors.transparent,
                    ),
                  ),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      const Icon(Icons.visibility_outlined, size: 14, color: Colors.grey),
                      Text(
                        'Paywall Pill: ',
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                      Text(
                        priceController.text.trim().isNotEmpty
                            ? priceController.text.trim()
                            : pricePlaceholder,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (offerController != null &&
                          offerController.text.trim().isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: accentColor,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            offerController.text.trim(),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87,
                            ),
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

  // TAB 2: Settings & Urgency
  Widget _buildSettingsTab(
      BuildContext context, bool isMobile, dynamic flavor) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A/B Testing Card
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.call_split_rounded,
                          color: theme.colorScheme.onPrimaryContainer, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Default Plan Selection (A/B Conversion Focus)',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Pick which tier is pre-selected and emphasized when users hit a paywall in this flavor.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _buildPlanSelectorPill(
                      id: 'yearly',
                      title: 'Yearly VIP',
                      subtitle: 'Highest ARR, 65% OFF',
                      icon: Icons.workspace_premium_rounded,
                      color: Colors.amber,
                    ),
                    _buildPlanSelectorPill(
                      id: 'monthly',
                      title: 'Monthly VIP',
                      subtitle: 'Flexible recurring',
                      icon: Icons.diamond_outlined,
                      color: Colors.purpleAccent,
                    ),
                    _buildPlanSelectorPill(
                      id: 'weekly',
                      title: 'Weekly VIP',
                      subtitle: 'Free trial gateway',
                      icon: Icons.flash_on_rounded,
                      color: Colors.blueAccent,
                    ),
                    _buildPlanSelectorPill(
                      id: '1day',
                      title: '24-Hour Pass',
                      subtitle: 'Instant cheap unlock',
                      icon: Icons.hourglass_top_rounded,
                      color: Colors.teal,
                    ),
                    _buildPlanSelectorPill(
                      id: 'remove_ads',
                      title: 'Remove Ads',
                      subtitle: 'Ad-free one-time',
                      icon: Icons.block_flipped,
                      color: Colors.deepOrangeAccent,
                    ),
                    _buildPlanSelectorPill(
                      id: 'lifetime',
                      title: 'Lifetime Pro',
                      subtitle: 'Permanent all-access',
                      icon: Icons.all_inclusive_rounded,
                      color: Colors.indigoAccent,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 20),

        // Urgency Timer & Countdown Card
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.deepOrange.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.timer_rounded,
                                color: Colors.deepOrange, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Urgency Discount Timer & Promo Headline',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  'Display an animated countdown banner at top of paywall to drive quick purchasing decisions.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _showUrgencyTimer,
                      onChanged: _isEditMode
                          ? (val) => setState(() => _showUrgencyTimer = val)
                          : null,
                      activeThumbColor: Colors.deepOrange,
                    ),
                  ],
                ),
                if (_showUrgencyTimer) ...[
                  const Divider(height: 28),
                  Wrap(
                    spacing: 16,
                    runSpacing: 14,
                    children: [
                      SizedBox(
                        width: isMobile ? double.infinity : 180,
                        child: TextField(
                          controller: _urgencyDurationHours,
                          keyboardType: TextInputType.number,
                          readOnly: !_isEditMode,
                          onTap: !_isEditMode
                              ? () => _copyField('Urgency Duration', _urgencyDurationHours.text)
                              : null,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Duration (Hours)',
                            hintText: '24',
                            prefixIcon: Icon(Icons.schedule_rounded, size: 18),
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: isMobile ? double.infinity : 380,
                        child: TextField(
                          controller: _urgencyHeadline,
                          readOnly: !_isEditMode,
                          onTap: !_isEditMode
                              ? () => _copyField('Headline', _urgencyHeadline.text)
                              : null,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Banner Headline Text',
                            hintText: 'Special Welcome Offer • 65% OFF',
                            prefixIcon: Icon(Icons.campaign_rounded, size: 18),
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Quick hours preset chips
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      const Text('Presets: ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      ActionChip(
                        label: const Text('12 Hours', style: TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        onPressed: _isEditMode
                            ? () => setState(() => _urgencyDurationHours.text = '12')
                            : null,
                      ),
                      ActionChip(
                        label: const Text('24 Hours', style: TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        onPressed: _isEditMode
                            ? () => setState(() => _urgencyDurationHours.text = '24')
                            : null,
                      ),
                      ActionChip(
                        label: const Text('48 Hours', style: TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        onPressed: _isEditMode
                            ? () => setState(() => _urgencyDurationHours.text = '48')
                            : null,
                      ),
                      ActionChip(
                        label: const Text('72 Hours', style: TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() => _urgencyDurationHours.text = '72'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Sleek Live Urgency Banner Preview
                  Text(
                    'Live In-App Banner Preview:',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.deepOrange.shade800,
                          Colors.red.shade700,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.red.withValues(alpha: 0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.local_fire_department_rounded,
                            color: Colors.amber, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _urgencyHeadline.text.trim().isNotEmpty
                                ? _urgencyHeadline.text.trim()
                                : 'Special Welcome Offer • 65% OFF',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.timer_outlined,
                                  color: Colors.white, size: 14),
                              const SizedBox(width: 4),
                              Text(
                                '${_urgencyDurationHours.text.trim().isNotEmpty ? _urgencyDurationHours.text.trim() : "24"}:00:00',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 20),

        // VIP Pass Core Features Reference Card
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.stars_rounded, color: Colors.amber, size: 20),
                    SizedBox(width: 8),
                    Text(
                      'Core VIP Benefits Advertised to Players',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildBenefitRow(Icons.palette_rounded, 'Unlimited Access to 5,000+ Exclusive Artworks'),
                _buildBenefitRow(Icons.block_flipped, '100% Ad-Free Experience (No Banners & Interstitials)'),
                _buildBenefitRow(Icons.auto_awesome_rounded, 'Daily Exclusive Masterpieces & Drops'),
                _buildBenefitRow(Icons.auto_fix_high_rounded, 'Unlimited Boosters: Hints, Magic Wands & Color Bombs'),
                _buildBenefitRow(Icons.offline_bolt_rounded, 'Offline Coloring Mode & High-Resolution Save'),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBenefitRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          const Icon(Icons.check_circle_rounded, color: Colors.green, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanSelectorPill({
    required String id,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    final isSelected = _defaultPlan == id;
    final theme = Theme.of(context);
    final isMobile = MediaQuery.of(context).size.width < 768;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _defaultPlan = id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: isMobile ? double.infinity : 180,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: 0.15)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? color : theme.colorScheme.outlineVariant,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(icon, color: isSelected ? color : Colors.grey, size: 20),
                if (isSelected)
                  Icon(Icons.check_circle_rounded, color: color, size: 18),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: isSelected ? color : null,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 10,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewPlanItem {
  final String id;
  final String title;
  final String price;
  final String offer;
  final bool isBestValue;

  _PreviewPlanItem({
    required this.id,
    required this.title,
    required this.price,
    required this.offer,
    required this.isBestValue,
  });
}

/// Realistic simulation of the mobile in-app VIP Pass Paywall
class _VipPaywallLivePreviewSheet extends StatelessWidget {
  final bool isEnabled;
  final String defaultPlan;
  final bool showUrgencyTimer;
  final String urgencyHours;
  final String urgencyHeadline;
  final List<_PreviewPlanItem> plans;

  const _VipPaywallLivePreviewSheet({
    required this.isEnabled,
    required this.defaultPlan,
    required this.showUrgencyTimer,
    required this.urgencyHours,
    required this.urgencyHeadline,
    required this.plans,
  });

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 768;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
        maxWidth: 580,
      ),
      margin: EdgeInsets.all(isMobile ? 0 : 20),
      decoration: BoxDecoration(
        color: const Color(0xFF10131E),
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
        children: [
          // Drag handle
          Container(
            margin: const EdgeInsets.only(top: 12, bottom: 6),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // Top bar with close button
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.phone_iphone_rounded, color: Colors.amber, size: 18),
                    SizedBox(width: 8),
                    Text(
                      'In-App Paywall Simulator',
                      style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          if (!isEnabled)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              color: Colors.red.shade900,
              child: const Text(
                'NOTE: VIP is currently disabled globally. Players will not see this paywall.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          if (showUrgencyTimer)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.deepOrange.shade800, Colors.red.shade700],
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.local_fire_department_rounded, color: Colors.amber, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      urgencyHeadline.isNotEmpty ? urgencyHeadline : 'Special Welcome Offer • 65% OFF',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                  Text(
                    '${urgencyHours.isNotEmpty ? urgencyHours : "24"}:00:00',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
                  ),
                ],
              ),
            ),
          // Scrollable Paywall Body
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // Crown Hero
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          Colors.amber.withValues(alpha: 0.35),
                          Colors.transparent,
                        ],
                      ),
                    ),
                    child: const Icon(
                      Icons.workspace_premium_rounded,
                      color: Colors.amber,
                      size: 54,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Unlock Pixel VIP Pass',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Access 5,000+ master artworks, ad-free coloring, and unlimited powerups',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 20),
                // Features
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1B2032),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Column(
                    children: [
                      _previewPerk('All 5,000+ Artworks Unlocked', Icons.lock_open_rounded),
                      const SizedBox(height: 10),
                      _previewPerk('100% Ad-Free Experience', Icons.block_flipped),
                      const SizedBox(height: 10),
                      _previewPerk('Unlimited Hints & Magic Wands', Icons.auto_fix_high_rounded),
                      const SizedBox(height: 10),
                      _previewPerk('Daily Exclusive VIP Masterpieces', Icons.star_rounded),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                // Plan Options
                for (final p in plans) ...[
                  _buildPreviewPlanCard(p, isSelected: p.id == defaultPlan),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 14),
                // Mock Continue CTA
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFC107), Color(0xFFFF9800)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.amber.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Text(
                    'CONTINUE',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.black87,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Auto-renewable subscription • Cancel anytime in Google Play Store',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white38, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _previewPerk(String text, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: Colors.amber, size: 16),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500)),
        ),
      ],
    );
  }

  static Widget _buildPreviewPlanCard(_PreviewPlanItem plan, {required bool isSelected}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isSelected ? const Color(0xFF2B2516) : const Color(0xFF1B2032),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSelected ? Colors.amber : Colors.white12,
          width: isSelected ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            color: isSelected ? Colors.amber : Colors.white38,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      plan.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    if (plan.offer.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.amber,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          plan.offer,
                          style: const TextStyle(
                            color: Colors.black87,
                            fontWeight: FontWeight.bold,
                            fontSize: 9,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Text(
            plan.price,
            style: TextStyle(
              color: isSelected ? Colors.amber : Colors.white70,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
