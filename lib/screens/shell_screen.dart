import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/flavors.dart';
import '../services/admin_auth_service.dart';
import '../state/admin_state.dart';
import '../widgets/flavor_icon.dart';
import 'achievements_config_screen.dart';
import 'ads_config_screen.dart';
import 'announcement_screen.dart';
import 'app_config_screen.dart';
import 'artwork_creator_screen.dart';
import 'artwork_list_screen.dart';
import 'category_manager_screen.dart';
import 'chroma_artworks_screen.dart';
import 'chroma_vector_upload_screen.dart';
import 'daily_schedule_screen.dart';
import 'dashboard_screen.dart';
import 'economy_screen.dart';
import 'home_layout_preview_screen.dart';
import 'notifications_screen.dart';
import 'promoted_apps_screen.dart';
import 'social_links_screen.dart';
import 'vip_subscription_screen.dart';

class _NavSection {
  final String? header;
  final List<({int index, IconData icon, String label, String badge})> items;

  const _NavSection({this.header, required this.items});
}

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _index = 0;
  bool _isSidebarCollapsed = false;

  static const List<_NavSection> _navGroups = [
    _NavSection(
      header: 'OVERVIEW',
      items: [
        (index: 0, icon: Icons.dashboard_rounded, label: 'Dashboard', badge: ''),
      ],
    ),
    _NavSection(
      header: 'CATALOG & ART',
      items: [
        (index: 12, icon: Icons.preview_rounded, label: 'Home & Shelves Layout', badge: 'NEW'),
        (index: 1, icon: Icons.photo_library_rounded, label: 'Artworks', badge: ''),
        (index: 2, icon: Icons.auto_awesome_rounded, label: 'Creator Studio', badge: ''),
        (index: 11, icon: Icons.category_rounded, label: 'Categories', badge: ''),
        (index: 14, icon: Icons.military_tech_rounded, label: 'Achievements', badge: 'NEW'),
        (index: 3, icon: Icons.today_rounded, label: 'Daily Schedule', badge: ''),
      ],
    ),
    _NavSection(
      header: 'MONETIZATION',
      items: [
        (index: 4, icon: Icons.ads_click_rounded, label: 'Ads Config', badge: ''),
        (index: 5, icon: Icons.diamond_rounded, label: 'Diamond Shop', badge: ''),
        (index: 6, icon: Icons.workspace_premium_rounded, label: 'VIP Pass & Subscription', badge: ''),
      ],
    ),
    _NavSection(
      header: 'COMMUNICATION',
      items: [
        (index: 7, icon: Icons.campaign_rounded, label: 'Announcements', badge: ''),
        (index: 8, icon: Icons.notifications_active_rounded, label: 'Push Alerts', badge: ''),
        (index: 9, icon: Icons.grid_view_rounded, label: 'More Apps Promo', badge: ''),
        (index: 13, icon: Icons.share_rounded, label: 'Social & Web Links', badge: 'NEW'),
      ],
    ),
    _NavSection(
      header: 'SYSTEM',
      items: [
        (index: 10, icon: Icons.tune_rounded, label: 'App Config', badge: ''),
      ],
    ),
  ];

  bool _isChroma(String flavorId) => flavorId == 'chroma_number';

  String _sectionTitle(int index, String flavorId) {
    if (_isChroma(flavorId) && index == 2) return 'Upload Vector JSON';
    for (final group in _navGroups) {
      for (final item in group.items) {
        if (item.index == index) return item.label;
      }
    }
    return 'Admin';
  }

  ({IconData icon, String label}) _navDisplayFor(
    ({int index, IconData icon, String label, String badge}) item,
    String flavorId,
  ) {
    if (_isChroma(flavorId) && item.index == 2) {
      return (icon: Icons.upload_file_rounded, label: 'Upload Vector JSON');
    }
    return (icon: item.icon, label: item.label);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AdminState>();
    final flavor = state.flavor;
    final isMobile = MediaQuery.of(context).size.width < 800;
    final isCollapsed = _isSidebarCollapsed;
    final theme = Theme.of(context);
    final userEmail = context.read<AdminAuthService>().user?.email ?? '';

    final activeChild = KeyedSubtree(
      key: ValueKey('${flavor.id}-$_index'),
      child: switch (_index) {
        0 => DashboardScreen(onNavigate: (i) => setState(() => _index = i)),
        1 => _isChroma(flavor.id)
            ? ChromaArtworksScreen(
                onOpenUpload: () => setState(() => _index = 2),
              )
            : const ArtworkListScreen(),
        2 => _isChroma(flavor.id)
            ? const ChromaVectorUploadScreen()
            : const ArtworkCreatorScreen(),
        3 => const DailyScheduleScreen(),
        4 => const AdsConfigScreen(),
        5 => const EconomyScreen(),
        6 => const VipSubscriptionScreen(),
        7 => const AnnouncementScreen(),
        8 => const NotificationsScreen(),
        9 => const PromotedAppsScreen(),
        11 => const CategoryManagerScreen(),
        12 => const HomeLayoutPreviewScreen(),
        13 => const SocialLinksScreen(),
        14 => const AchievementsConfigScreen(),
        _ => const AppConfigScreen(),
      },
    );

    return Scaffold(
      appBar: AppBar(
        leadingWidth: isMobile ? 48 : null,
        titleSpacing: isMobile ? 8 : 16,
        title: isMobile
            ? Text(
                _sectionTitle(_index, flavor.id),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              )
            : Row(
                children: [
                  FlavorIcon(flavor: flavor, size: 28, borderRadius: 8),
                  const SizedBox(width: 12),
                  // Breadcrumbs
                  Text(
                    flavor.displayName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '/',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _sectionTitle(_index, flavor.id),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
        actions: [
          // Flavor selector button
          _buildFlavorSelector(context, state, flavor, isMobile),
          SizedBox(width: isMobile ? 4 : 8),

          // Theme toggle
          _buildThemeModeButton(context, state),
          SizedBox(width: isMobile ? 2 : 4),

          // User & Sign out
          PopupMenuButton<String>(
            tooltip: 'Admin profile',
            icon: CircleAvatar(
              radius: isMobile ? 13 : 15,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Text(
                userEmail.isNotEmpty ? userEmail[0].toUpperCase() : 'A',
                style: TextStyle(
                  fontSize: isMobile ? 11 : 12,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
            ),
            offset: const Offset(0, 42),
            itemBuilder: (context) => [
              if (userEmail.isNotEmpty)
                PopupMenuItem(
                  enabled: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Signed in as',
                        style: TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                      Text(
                        userEmail,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Divider(),
                    ],
                  ),
                ),
              const PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('Sign out'),
                  ],
                ),
              ),
            ],
            onSelected: (val) {
              if (val == 'logout') {
                context.read<AdminAuthService>().signOut();
              }
            },
          ),
          SizedBox(width: isMobile ? 8 : 12),
        ],
      ),
      drawer: isMobile ? _buildMobileDrawer(context, state, flavor) : null,
      body: Row(
        children: [
          if (!isMobile)
            _buildSidebar(context, state, isCollapsed, flavor),
          if (!isMobile)
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
          Expanded(child: activeChild),
        ],
      ),
    );
  }

  Widget _buildFlavorSelector(
      BuildContext context, AdminState state, Flavor flavor, bool isMobile) {
    final theme = Theme.of(context);

    return PopupMenuButton<String>(
      tooltip: 'Switch App Flavor (${flavor.displayName})',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: isMobile
          ? Tooltip(
              message: 'Switch App (${flavor.displayName})',
              child: FlavorIcon(flavor: flavor, size: 28, borderRadius: 8),
            )
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: flavor.brandColor.withValues(alpha: 0.4),
                  width: 1.2,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FlavorIcon(flavor: flavor, size: 20, borderRadius: 5, showBorder: false),
                  const SizedBox(width: 8),
                  Text(
                    flavor.displayName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.unfold_more_rounded,
                      size: 16, color: theme.colorScheme.onSurfaceVariant),
                ],
              ),
            ),
      itemBuilder: (context) => [
        for (final f in kFlavors)
          PopupMenuItem<String>(
            value: f.id,
            child: Row(
              children: [
                FlavorIcon(flavor: f, size: 26, borderRadius: 7),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        f.displayName,
                        style: TextStyle(
                          fontWeight: f.id == flavor.id
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: f.id == flavor.id ? f.brandColor : null,
                        ),
                      ),
                      Text(
                        f.androidAppId,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 10,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
                if (f.id == flavor.id)
                  Icon(Icons.check_rounded, size: 18, color: f.brandColor),
              ],
            ),
          ),
      ],
      onSelected: (id) => state.flavor = flavorById(id),
    );
  }

  Widget _buildThemeModeButton(BuildContext context, AdminState state) {
    final themeMode = state.themeMode;
    final (icon, tooltip) = switch (themeMode) {
      ThemeMode.light => (Icons.light_mode_rounded, 'Theme: Light (Click to change)'),
      ThemeMode.dark => (Icons.dark_mode_rounded, 'Theme: Dark (Click to change)'),
      ThemeMode.system => (Icons.brightness_auto_rounded, 'Theme: System (Click to change)'),
    };

    return PopupMenuButton<ThemeMode>(
      tooltip: tooltip,
      icon: Icon(icon, size: 20),
      offset: const Offset(0, 42),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: ThemeMode.system,
          child: Row(
            children: [
              Icon(Icons.brightness_auto_rounded, size: 18),
              SizedBox(width: 10),
              Text('System Default'),
            ],
          ),
        ),
        PopupMenuItem(
          value: ThemeMode.light,
          child: Row(
            children: [
              Icon(Icons.light_mode_rounded, size: 18),
              SizedBox(width: 10),
              Text('Light Theme'),
            ],
          ),
        ),
        PopupMenuItem(
          value: ThemeMode.dark,
          child: Row(
            children: [
              Icon(Icons.dark_mode_rounded, size: 18),
              SizedBox(width: 10),
              Text('Dark Theme'),
            ],
          ),
        ),
      ],
      onSelected: (mode) => state.themeMode = mode,
    );
  }

  Widget _buildSidebar(
      BuildContext context, AdminState state, bool collapsed, Flavor flavor) {
    final theme = Theme.of(context);
    final width = collapsed ? 68.0 : 220.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: width,
      color: theme.scaffoldBackgroundColor,
      child: Column(
        children: [
          // Sidebar Nav Items
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              children: [
                for (final group in _navGroups) ...[
                  if (!collapsed && group.header != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 12, top: 16, bottom: 6),
                      child: Text(
                        group.header!,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ),
                  if (collapsed && group.header != null)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Divider(height: 1, indent: 8, endIndent: 8),
                    ),
                  for (final item in group.items) ...[
                    Builder(
                      builder: (context) {
                        final display = _navDisplayFor(item, flavor.id);
                        return _buildNavItem(
                          context: context,
                          icon: display.icon,
                          label: display.label,
                          isSelected: _index == item.index,
                          collapsed: collapsed,
                          brandColor: flavor.brandColor,
                          onTap: () => setState(() => _index = item.index),
                        );
                      },
                    ),
                    const SizedBox(height: 2),
                  ],
                ],
              ],
            ),
          ),
          // Collapse / Expand toggle at bottom
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _isSidebarCollapsed = !_isSidebarCollapsed),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                ),
                child: Row(
                  mainAxisAlignment: collapsed
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    Icon(
                      collapsed
                          ? Icons.chevron_right_rounded
                          : Icons.chevron_left_rounded,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    if (!collapsed) ...[
                      const SizedBox(width: 8),
                      Text(
                        'Collapse sidebar',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem({
    required BuildContext context,
    required IconData icon,
    required String label,
    required bool isSelected,
    required bool collapsed,
    required Color brandColor,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);

    final itemWidget = Container(
      padding: EdgeInsets.symmetric(
        horizontal: collapsed ? 0 : 12,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: isSelected
            ? brandColor.withValues(alpha: 0.14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: isSelected
            ? Border.all(color: brandColor.withValues(alpha: 0.4), width: 1)
            : null,
      ),
      child: Row(
        mainAxisAlignment:
            collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 20,
            color: isSelected ? brandColor : theme.colorScheme.onSurfaceVariant,
          ),
          if (!collapsed) ...[
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected
                      ? brandColor
                      : theme.colorScheme.onSurface,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: collapsed ? Tooltip(message: label, child: itemWidget) : itemWidget,
    );
  }

  Widget _buildMobileDrawer(
      BuildContext context, AdminState state, Flavor flavor) {
    final theme = Theme.of(context);

    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            margin: EdgeInsets.zero,
            padding: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Flavor icon as dull mode header background
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.16,
                    child: Image.asset(
                      flavor.iconAssetPath,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          const SizedBox.shrink(),
                    ),
                  ),
                ),
                // Soft gradient overlay for premium depth and text contrast
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          theme.colorScheme.surface.withValues(alpha: 0.88),
                          flavor.brandColor.withValues(alpha: 0.18),
                        ],
                        begin: Alignment.bottomLeft,
                        end: Alignment.topRight,
                      ),
                    ),
                  ),
                ),
                // Header content
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          FlavorIcon(flavor: flavor, size: 38, borderRadius: 10),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              flavor.displayName,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        flavor.androidAppId,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final group in _navGroups) ...[
            if (group.header != null)
              Padding(
                padding: const EdgeInsets.only(left: 16, top: 12, bottom: 4),
                child: Text(
                  group.header!,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
            for (final item in group.items)
              Builder(
                builder: (context) {
                  final display = _navDisplayFor(item, flavor.id);
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      display.icon,
                      color: _index == item.index ? flavor.brandColor : null,
                    ),
                    title: Text(
                      display.label,
                      style: TextStyle(
                        fontWeight: _index == item.index
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: _index == item.index ? flavor.brandColor : null,
                      ),
                    ),
                    selected: _index == item.index,
                    selectedTileColor: flavor.brandColor.withValues(alpha: 0.1),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    onTap: () {
                      setState(() => _index = item.index);
                      Navigator.pop(context);
                    },
                  );
                },
              ),
          ],
        ],
      ),
    );
  }
}
