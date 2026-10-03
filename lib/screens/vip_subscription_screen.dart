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
      _loading = false;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);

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

    try {
      await context.read<ConfigService>().savePaywall(_flavorId, paywall);
      if (mounted) {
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
        title: const Text('Reset to Defaults?'),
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
              });
            },
            child: const Text('Reset to Defaults'),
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
      body: ListView(
        padding: EdgeInsets.all(isMobile ? 16 : 24),
        children: [
          // Header Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  flavor.brandColor.withValues(alpha: 0.12),
                  Colors.amber.withValues(alpha: 0.08),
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
                        border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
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
                              Text(
                                'VIP Pass & Subscription Plans',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: isMobile ? 18 : 22,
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
                  spacing: 12,
                  runSpacing: 8,
                  children: [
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
                onChanged: (val) {
                  setState(() {
                    _isVipSubscriptionEnabled = val;
                  });
                },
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
                  text: isMobile ? 'Plans & Tiers' : 'Subscription Plans & Tiers',
                ),
                Tab(
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  text: isMobile ? 'A/B & Urgency' : 'Paywall A/B & Urgency Settings',
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Tab Contents inside a responsive height container or direct view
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
    );
  }

  Widget _buildMetricChip({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Text(
            '$label: ',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: color,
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
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (isRecommended)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: Colors.amber.withValues(alpha: 0.4)),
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
                          if (isDefault)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary
                                    .withValues(alpha: 0.15),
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
                          if (!isDefault && isEnabled)
                            ActionChip(
                              avatar: const Icon(Icons.radio_button_unchecked,
                                  size: 13),
                              label: const Text('Set as Default',
                                  style: TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              onPressed: onSetDefault,
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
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
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.amber.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                          color: Colors.amber
                                              .withValues(alpha: 0.4)),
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
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary
                                          .withValues(alpha: 0.15),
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
                            ),
                          ],
                        ),
                      ),
                      if (!isDefault && isEnabled)
                        TextButton.icon(
                          onPressed: onSetDefault,
                          icon: const Icon(Icons.radio_button_unchecked,
                              size: 16),
                          label: const Text('Set as Default',
                              style: TextStyle(fontSize: 12)),
                        ),
                      const SizedBox(width: 8),
                      Switch(
                        value: isEnabled,
                        onChanged: onToggleEnabled,
                        activeThumbColor: accentColor,
                      ),
                    ],
                  ),
          ),
          const Divider(height: 1),
          // Form inputs
          AnimatedOpacity(
            opacity: isEnabled ? 1.0 : 0.45,
            duration: const Duration(milliseconds: 200),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 16,
                runSpacing: 14,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: isMobile ? double.infinity : 280,
                    child: TextField(
                      controller: productIdController,
                      enabled: isEnabled,
                      decoration: InputDecoration(
                        labelText: 'Product ID (Google Play / App Store)',
                        hintText: productIdPlaceholder,
                        prefixIcon: const Icon(Icons.tag_rounded, size: 18),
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
                      decoration: InputDecoration(
                        labelText: 'Fallback Display Price',
                        hintText: pricePlaceholder,
                        prefixIcon: const Icon(Icons.attach_money_rounded, size: 18),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  if (offerController != null)
                    SizedBox(
                      width: isMobile ? double.infinity : 240,
                      child: TextField(
                        controller: offerController,
                        enabled: isEnabled,
                        decoration: InputDecoration(
                          labelText: 'Offer Badge / Ribbon Text',
                          hintText: offerPlaceholder ?? '',
                          prefixIcon: const Icon(Icons.bookmark_border_rounded, size: 18),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  // Live Mini-Preview of Card
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: accentColor.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.preview_rounded, size: 14, color: Colors.grey),
                        const SizedBox(width: 6),
                        Text(
                          'Preview: ',
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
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
                          const SizedBox(width: 8),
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
                    Column(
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
                    Row(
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
                        Column(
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
                      ],
                    ),
                    Switch(
                      value: _showUrgencyTimer,
                      onChanged: (val) => setState(() => _showUrgencyTimer = val),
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
                        width: isMobile ? double.infinity : 160,
                        child: TextField(
                          controller: _urgencyDurationHours,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
                        width: isMobile ? double.infinity : 360,
                        child: TextField(
                          controller: _urgencyHeadline,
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
      ],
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
