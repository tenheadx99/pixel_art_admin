import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models/pixel_art.dart';
import '../core/schema/festive_campaign.dart';
import '../core/schema/home_engagement_config.dart';
import '../core/schema/shelf_config.dart';
import '../services/catalog_service.dart';
import '../services/category_service.dart';
import '../services/home_layout_service.dart';
import '../state/admin_state.dart';
import '../widgets/art_preview.dart';

/// Screen for managing Home Layout & Shelves:
/// - Reordering, toggling, and curating shelves (Top 10, Seasonal, Categories, Custom)
/// - Managing artwork order within shelves and collections
/// - Configuring dynamic festive / seasonal celebration popup dialogs
/// - Growth & Engagement features (Hero Banner, Daily Spotlight, Mystery Gift Box)
/// - Live interactive mobile phone simulator for instant real-time preview
class HomeLayoutPreviewScreen extends StatefulWidget {
  const HomeLayoutPreviewScreen({super.key});

  @override
  State<HomeLayoutPreviewScreen> createState() => _HomeLayoutPreviewScreenState();
}

class _HomeLayoutPreviewScreenState extends State<HomeLayoutPreviewScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;

  List<ShelfConfig> _shelves = [];
  FestiveCampaign _festive = const FestiveCampaign();
  HomeEngagementConfig _engagement = const HomeEngagementConfig();

  List<CatalogEntry> _catalog = [];
  List<String> _categories = [];

  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasUnsavedChanges = false;
  bool _showFestivePreviewInPhone = false;

  String? _selectedShelfIdForArtworks;

  String get _flavorId => context.read<AdminState>().flavor.id;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _loadAll();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _isLoading = true);
    try {
      final homeService = context.read<HomeLayoutService>();
      final catService = context.read<CatalogService>();
      final categoryServ = context.read<CategoryService>();

      final results = await Future.wait([
        homeService.loadShelves(_flavorId),
        homeService.loadFestiveCampaign(_flavorId),
        homeService.loadHomeEngagement(_flavorId),
        catService.loadCatalog(_flavorId),
        categoryServ.getCategories(_flavorId),
      ]);

      if (!mounted) return;

      final loadedShelves = results[0] as List<ShelfConfig>;
      final loadedFestive = results[1] as FestiveCampaign;
      final loadedEngagement = results[2] as HomeEngagementConfig;
      final loadedCatalog = results[3] as List<CatalogEntry>;
      final loadedCategories = (results[4] as List)
          .map((c) => (c as dynamic).name.toString())
          .toList();

      final allCategories = <String>{
        ...loadedCategories,
        for (final e in loadedCatalog)
          if (e.category.trim().isNotEmpty) e.category.trim(),
      }.toList()..sort();

      setState(() {
        _shelves = loadedShelves;
        _festive = loadedFestive;
        _engagement = loadedEngagement;
        _catalog = loadedCatalog;
        _categories = allCategories;
        _isLoading = false;
        _hasUnsavedChanges = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to load layout: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _saveChanges() async {
    setState(() => _isSaving = true);
    try {
      final homeService = context.read<HomeLayoutService>();
      await homeService.saveFullHomeLayout(
        flavorId: _flavorId,
        shelves: _shelves,
        festiveCampaign: _festive,
        engagement: _engagement,
      );

      if (mounted) {
        setState(() {
          _isSaving = false;
          _hasUnsavedChanges = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.check_circle_rounded, color: Colors.white),
                SizedBox(width: 8),
                Text('Home layout published successfully to live apps!'),
              ],
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save layout: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _markChanged() {
    if (!_hasUnsavedChanges) {
      setState(() => _hasUnsavedChanges = true);
    }
  }

  List<PixelArt> _getArtworksForShelf(ShelfConfig shelf) {
    final activeEntries = _catalog.where((e) => !e.hidden).toList();

    PixelArt effectiveArt(CatalogEntry e) {
      if (e.isBundled && e.override != null) {
        return e.art.copyWith(
          category: e.override!.category,
          isPremium: e.override!.isPremium,
          diamondCost: e.override!.diamondCost,
          tag: e.override!.tag,
          tagExpiresAt: e.override!.tagExpiresAt,
          clearTagExpiresAt:
              e.override!.tag != null && e.override!.tagExpiresAt == null,
        );
      }
      return e.art;
    }

    switch (shelf.type) {
      case 'top10':
        final list = List<CatalogEntry>.from(activeEntries);
        list.sort((a, b) {
          int score(CatalogEntry e) {
            final t = e.activeTag?.toUpperCase() ?? '';
            if (t == 'POPULAR' || t == 'HOT' || t == 'TRENDING') return 3;
            if (t == 'NEW' || !e.isBundled || e.art.id.startsWith('rmt_')) return 2;
            if (e.isPremium) return 1;
            return 0;
          }

          final aScore = score(a);
          final bScore = score(b);
          if (aScore != bScore) return bScore.compareTo(aScore);
          return (b.art.gridWidth * b.art.gridHeight).compareTo(a.art.gridWidth * a.art.gridHeight);
        });
        return list.take(10).map(effectiveArt).toList();

      case 'seasonal':
        final seasonal = activeEntries.where((e) {
          final t = e.activeTag?.toLowerCase() ?? '';
          final n = e.art.name.toLowerCase();
          return t.contains('season') ||
              t.contains('fest') ||
              t.contains('holiday') ||
              t.contains('diwali') ||
              n.contains('diya') ||
              n.contains('festival');
        }).toList();
        return seasonal.isNotEmpty
            ? seasonal.take(10).map(effectiveArt).toList()
            : activeEntries.take(8).map(effectiveArt).toList();

      case 'new':
        final list = <PixelArt>[];
        final seen = <String>{};
        for (final e in activeEntries) {
          if (!e.isBundled || e.art.id.startsWith('rmt_') || (e.activeTag?.toUpperCase() == 'NEW')) {
            if (seen.add(e.art.id)) list.add(effectiveArt(e));
          }
        }
        for (final e in activeEntries.reversed) {
          if (seen.add(e.art.id)) {
            list.add(effectiveArt(e));
            if (list.length >= 10) break;
          }
        }
        return list.take(10).toList();

      case 'quick':
        return activeEntries
            .where((e) =>
                e.art.difficulty <= 1 ||
                (e.art.gridWidth <= 24 && e.art.gridHeight <= 24) ||
                e.art.colorCount <= 8)
            .take(10)
            .map(effectiveArt)
            .toList();

      case 'category':
        final targetCat = (shelf.category ?? shelf.title).trim().toLowerCase();
        return activeEntries
            .where((e) => e.category.trim().toLowerCase() == targetCat)
            .map(effectiveArt)
            .toList();

      case 'custom':
        if (shelf.artworkIds == null || shelf.artworkIds!.isEmpty) {
          return activeEntries.take(6).map(effectiveArt).toList();
        }
        final map = {for (final e in activeEntries) e.art.id: effectiveArt(e)};
        final ordered = <PixelArt>[];
        for (final id in shelf.artworkIds!) {
          if (map.containsKey(id)) {
            ordered.add(map[id]!);
          } else {
            final match = activeEntries.cast<CatalogEntry?>().firstWhere(
              (e) =>
                  e!.art.id == id ||
                  e.art.id.startsWith('rmt_${id}_') ||
                  (id.startsWith('rmt_') &&
                      e.art.id == id.replaceAll(RegExp(r'^rmt_|_.*$'), '')),
              orElse: () => null,
            );
            if (match != null && !ordered.contains(effectiveArt(match))) {
              ordered.add(effectiveArt(match));
            }
          }
        }
        return ordered;

      default:
        return activeEntries.take(10).map(effectiveArt).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = MediaQuery.of(context).size.width >= 1050;
    final isMobile = MediaQuery.of(context).size.width < 750;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isMobile ? 'Home Layout' : (isDesktop ? 'Home Preview & Shelves Layout' : 'Home & Shelves'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          if (_hasUnsavedChanges)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Chip(
                avatar: const Icon(Icons.warning_amber_rounded, size: 14, color: Colors.amber),
                label: Text(
                  isMobile ? 'Unsaved' : 'Unsaved Changes',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                ),
                backgroundColor: Colors.amber.withAlpha(40),
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              ),
            ),
          IconButton(
            tooltip: 'Reload from server',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _isLoading ? null : _loadAll,
          ),
          const SizedBox(width: 4),
          FilledButton.icon(
            icon: _isSaving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.cloud_upload_rounded, size: 16),
            label: Text(_isSaving ? 'Publishing...' : (isMobile ? 'Publish' : 'Publish to Live App')),
            onPressed: (_isLoading || _isSaving) ? null : _saveChanges,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : isDesktop
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Column: Interactive Phone Simulator
                    SizedBox(
                      width: 395,
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
                          child: _buildPhoneSimulator(theme),
                        ),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    // Right Column: Controls & Configuration
                    Expanded(
                      child: _buildControlPanel(theme),
                    ),
                  ],
                )
              : DefaultTabController(
                  length: 2,
                  child: Column(
                    children: [
                      TabBar(
                        tabs: const [
                          Tab(icon: Icon(Icons.tune_rounded), text: 'Layout & Campaigns'),
                          Tab(icon: Icon(Icons.phone_iphone_rounded), text: 'Live Phone Preview'),
                        ],
                      ),
                      Expanded(
                        child: TabBarView(
                          children: [
                            _buildControlPanel(theme),
                            SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: Center(child: _buildPhoneSimulator(theme)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  // ---------------------------------------------------------------------------
  // INTERACTIVE PHONE SIMULATOR
  // ---------------------------------------------------------------------------

  Widget _buildPhoneSimulator(ThemeData theme) {
    return Container(
      width: 375,
      height: 750,
      decoration: BoxDecoration(
        color: const Color(0xFF0F1117),
        borderRadius: BorderRadius.circular(42),
        border: Border.all(color: const Color(0xFF2E3344), width: 8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(90),
            blurRadius: 32,
            spreadRadius: 4,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(34),
        child: Stack(
          children: [
            // Internal Screen
            Container(
              color: Colors.white,
              child: Column(
                children: [
                  // Status bar & Dynamic Island / Camera Notch
                  Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          '9:41',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                        ),
                        // Notch
                        Container(
                          width: 80,
                          height: 16,
                          decoration: BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        const Row(
                          children: [
                            Icon(Icons.wifi, size: 13, color: Colors.black87),
                            SizedBox(width: 4),
                            Icon(Icons.battery_full, size: 14, color: Colors.black87),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Simulated Mobile App Header
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF5252).withAlpha(30),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            children: [
                              Text('🔥', style: TextStyle(fontSize: 14)),
                              SizedBox(width: 4),
                              Text(
                                '5',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFFF5252),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFD24C).withAlpha(40),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            children: [
                              Text('💎', style: TextStyle(fontSize: 14)),
                              SizedBox(width: 4),
                              Text(
                                '250',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFB78103),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        const CircleAvatar(
                          radius: 15,
                          backgroundColor: Color(0xFFF0F0F0),
                          child: Icon(Icons.settings_outlined, size: 17, color: Colors.black87),
                        ),
                      ],
                    ),
                  ),

                  // Scrollable Content
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 80),
                      children: [
                        // Jump Back In row
                        _buildPhoneJumpBackIn(),

                        // Shelves Top Bar
                        _buildPhoneShelvesTopBar(),

                        // Growth Features (if enabled)
                        if (_engagement.heroBannerEnabled) _buildPhoneHeroBanner(),
                        if (_engagement.dailySpotlightEnabled) _buildPhoneDailySpotlight(),
                        if (_engagement.mysteryGiftBoxEnabled) _buildPhoneMysteryGift(),

                        // Dynamic Shelves
                        for (final shelf in _shelves.where((s) => s.isEnabled))
                          _buildPhoneShelfItem(shelf),

                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Floating "Preview Festive Popup" button at bottom of phone
            Positioned(
              bottom: 12,
              left: 20,
              right: 20,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _festive.isEnabled ? const Color(0xFF6750A4) : Colors.grey.shade700,
                  foregroundColor: Colors.white,
                  elevation: 6,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: Text(_festive.emoji, style: const TextStyle(fontSize: 16)),
                label: Text(
                  _showFestivePreviewInPhone ? 'Close Festive Dialog' : 'Preview Festive Dialog',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
                onPressed: () {
                  setState(() => _showFestivePreviewInPhone = !_showFestivePreviewInPhone);
                },
              ),
            ),

            // Festive Popup Overlay inside Phone Simulator
            if (_showFestivePreviewInPhone) _buildPhoneFestivePopupOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildPhoneJumpBackIn() {
    final arts = _catalog.where((e) => !e.hidden).take(2).toList();
    if (arts.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Jump back in',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: arts.map((entry) {
              return Expanded(
                child: Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFD),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.black.withAlpha(15)),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: ArtPreview(art: entry.art, size: 36),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.art.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 3),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: const LinearProgressIndicator(
                                value: 0.35,
                                minHeight: 4,
                                backgroundColor: Color(0xFFE2E4EB),
                                valueColor: AlwaysStoppedAnimation(Color(0xFF6750A4)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneShelvesTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Row(
            children: [
              Text('🎨', style: TextStyle(fontSize: 16)),
              SizedBox(width: 6),
              Text(
                'Shelves',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xFFF2F4F7),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.search, size: 16, color: Colors.black54),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xFF6750A4).withAlpha(30),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.view_agenda_rounded, size: 16, color: Color(0xFF6750A4)),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneHeroBanner() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: _gradientColorsFor(_engagement.heroBannerGradient),
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(30),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(60),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _engagement.heroBannerBadge,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _engagement.heroBannerTitle,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  _engagement.heroBannerSubtitle,
                  style: TextStyle(
                    color: Colors.white.withAlpha(220),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.white),
        ],
      ),
    );
  }

  Widget _buildPhoneDailySpotlight() {
    final art = _catalog.where((e) => !e.hidden).firstOrNull?.art;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF9E6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFFD24C).withAlpha(120)),
      ),
      child: Row(
        children: [
          if (art != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ArtPreview(art: art, size: 36),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('⭐', style: TextStyle(fontSize: 11)),
                    const SizedBox(width: 4),
                    Text(
                      _engagement.dailySpotlightTitle,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF856404),
                      ),
                    ),
                  ],
                ),
                Text(
                  art?.name ?? 'Daily Pick',
                  style: const TextStyle(fontSize: 11, color: Colors.black87),
                ),
              ],
            ),
          ),
          const Icon(Icons.play_circle_fill_rounded, size: 22, color: Color(0xFFFF9D2E)),
        ],
      ),
    );
  }

  Widget _buildPhoneMysteryGift() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF3E8FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD8B4FE)),
      ),
      child: Row(
        children: [
          const Text('🎁', style: TextStyle(fontSize: 18)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Mystery Diamond Box · +${_engagement.mysteryGiftDiamonds} 💎',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFF6B21A8),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFF7E22CE),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'Claim',
              style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneShelfItem(ShelfConfig shelf) {
    final arts = _getArtworksForShelf(shelf);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Shelf Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text(shelf.emoji, style: const TextStyle(fontSize: 15)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    shelf.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF2F4F7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${arts.length}',
                    style: const TextStyle(fontSize: 10, color: Colors.black54),
                  ),
                ),
                const SizedBox(width: 6),
                const Text(
                  'See all >',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF6750A4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Horizontal scrolling artwork cards
          SizedBox(
            height: 124,
            child: arts.isEmpty
                ? const Center(
                    child: Text(
                      'No artworks in this slice',
                      style: TextStyle(fontSize: 11, color: Colors.black38),
                    ),
                  )
                : ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: arts.length,
                    itemBuilder: (context, i) {
                      final art = arts[i];
                      return Container(
                        width: 90,
                        margin: const EdgeInsets.only(right: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFD),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.black.withAlpha(12)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: ClipRRect(
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(12),
                                      ),
                                      child: ArtPreview(art: art, size: 84),
                                    ),
                                  ),
                                  if (i < 2)
                                    Positioned(
                                      top: 4,
                                      left: 4,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF4CAF50),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: const Text(
                                          'NEW',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 7,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(5),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    art.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      const Icon(Icons.star, size: 9, color: Color(0xFFFFB703)),
                                      const SizedBox(width: 2),
                                      Text(
                                        '${art.difficulty}',
                                        style: const TextStyle(fontSize: 9, color: Colors.black54),
                                      ),
                                      const Spacer(),
                                      if (art.isPremium)
                                        const Text('💎', style: TextStyle(fontSize: 8)),
                                    ],
                                  ),
                                ],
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

  Widget _buildPhoneFestivePopupOverlay() {
    final gradient = _gradientColorsFor(_festive.themeGradient);

    return Container(
      color: Colors.black.withAlpha(170),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: gradient.first.withAlpha(120),
              blurRadius: 28,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Gradient Header
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: gradient,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(60),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(_festive.emoji, style: const TextStyle(fontSize: 32)),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      _festive.title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Body
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (_festive.message.isNotEmpty)
                    Text(
                      _festive.message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, color: Color(0xFF4A4E69), height: 1.4),
                    ),
                  const SizedBox(height: 12),
                  if (_festive.rewardDiamonds > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF3CD),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFFD24C)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('💎', style: TextStyle(fontSize: 16)),
                          const SizedBox(width: 6),
                          Text(
                            '+${_festive.rewardDiamonds} Free Diamonds!',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: Color(0xFF856404),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 40,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: gradient.first,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () {
                        setState(() => _showFestivePreviewInPhone = false);
                      },
                      child: Text(
                        _festive.buttonLabel,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => setState(() => _showFestivePreviewInPhone = false),
                    child: const Text('Dismiss Preview', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // CONTROL PANEL TABS
  // ---------------------------------------------------------------------------

  Widget _buildControlPanel(ThemeData theme) {
    return Column(
      children: [
        Container(
          color: theme.colorScheme.surface,
          child: TabBar(
            controller: _tabCtrl,
            tabs: const [
              Tab(
                icon: Icon(Icons.reorder_rounded),
                text: 'Shelves & Catalog Order',
              ),
              Tab(
                icon: Icon(Icons.celebration_rounded),
                text: 'Festive & Seasonal Campaign',
              ),
              Tab(
                icon: Icon(Icons.auto_awesome_rounded),
                text: 'Growth & Engagement',
              ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildShelvesTab(theme),
              _buildFestiveTab(theme),
              _buildEngagementTab(theme),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: SHELVES & CATALOG ORDER
  // ---------------------------------------------------------------------------

  Widget _buildShelvesTab(ThemeData theme) {
    final isMobile = MediaQuery.of(context).size.width < 750;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isMobile) ...[
            Text(
              'Horizontal Shelves Layout',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'Drag handles to reorder shelves. Toggle visibility or add presets.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.restore_rounded, size: 16),
                    label: const Text('Reset'),
                    onPressed: () {
                      setState(() {
                        _shelves = ShelfConfig.defaultShelves();
                        _markChanged();
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add Shelf'),
                    onPressed: () => _showAddShelfDialog(context),
                  ),
                ),
              ],
            ),
          ] else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Horizontal Shelves Layout',
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Drag handles to reorder shelves. Toggle visibility, edit presets or add custom curated collections.',
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.restore_rounded),
                      label: const Text('Reset Defaults'),
                      onPressed: () {
                        setState(() {
                          _shelves = ShelfConfig.defaultShelves();
                          _markChanged();
                        });
                      },
                    ),
                    FilledButton.icon(
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add Shelf'),
                      onPressed: () => _showAddShelfDialog(context),
                    ),
                  ],
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),

          // Reorderable Shelves List
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: _shelves.length,
            onReorder: (oldIndex, newIndex) {
              setState(() {
                if (newIndex > oldIndex) newIndex -= 1;
                final item = _shelves.removeAt(oldIndex);
                _shelves.insert(newIndex, item);
                _markChanged();
              });
            },
            itemBuilder: (context, i) {
              final shelf = _shelves[i];
              return _buildShelfCard(shelf, i, theme);
            },
          ),

          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 16),

          // Sub-editor: If a custom shelf is selected, show its artworks ordering
          _buildShelfArtworkOrderingSection(theme),
        ],
      ),
    );
  }

  Widget _buildShelfCard(ShelfConfig shelf, int index, ThemeData theme) {
    final count = _getArtworksForShelf(shelf).length;
    final isMobile = MediaQuery.of(context).size.width < 750;

    return Card(
      key: ValueKey(shelf.id),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 10 : 16,
          vertical: isMobile ? 8 : 12,
        ),
        child: isMobile
            ? Row(
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.drag_indicator_rounded, color: Colors.grey, size: 20),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer.withAlpha(80),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Text(shelf.emoji, style: const TextStyle(fontSize: 18)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                shelf.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                              ),
                            ),
                            const SizedBox(width: 6),
                            _buildShelfTypeBadge(shelf.type),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              '$count arts',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.outline,
                              ),
                            ),
                            if (shelf.subtitle != null && shelf.subtitle!.isNotEmpty) ...[
                              Text(' · ', style: TextStyle(color: theme.colorScheme.outline)),
                              Expanded(
                                child: Text(
                                  shelf.subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11, color: theme.colorScheme.outline),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: shelf.isEnabled,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (val) {
                      setState(() {
                        _shelves[index] = shelf.copyWith(isEnabled: val);
                        _markChanged();
                      });
                    },
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded, size: 20),
                    padding: EdgeInsets.zero,
                    onSelected: (val) {
                      if (val == 'up' && index > 0) {
                        setState(() {
                          final item = _shelves.removeAt(index);
                          _shelves.insert(index - 1, item);
                          _markChanged();
                        });
                      } else if (val == 'down' && index < _shelves.length - 1) {
                        setState(() {
                          final item = _shelves.removeAt(index);
                          _shelves.insert(index + 1, item);
                          _markChanged();
                        });
                      } else if (val == 'edit') {
                        _showEditShelfDialog(context, shelf, index);
                      } else if (val == 'delete') {
                        setState(() {
                          _shelves.removeAt(index);
                          _markChanged();
                        });
                      }
                    },
                    itemBuilder: (ctx) => [
                      if (index > 0)
                        const PopupMenuItem(
                          value: 'up',
                          child: Row(
                            children: [
                              Icon(Icons.arrow_upward_rounded, size: 18),
                              SizedBox(width: 8),
                              Text('Move Up'),
                            ],
                          ),
                        ),
                      if (index < _shelves.length - 1)
                        const PopupMenuItem(
                          value: 'down',
                          child: Row(
                            children: [
                              Icon(Icons.arrow_downward_rounded, size: 18),
                              SizedBox(width: 8),
                              Text('Move Down'),
                            ],
                          ),
                        ),
                      const PopupMenuItem(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit_rounded, size: 18),
                            SizedBox(width: 8),
                            Text('Edit Shelf'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                            SizedBox(width: 8),
                            Text('Delete', style: TextStyle(color: Colors.red)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: const MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(Icons.drag_indicator_rounded, color: Colors.grey),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Switch(
                    value: shelf.isEnabled,
                    onChanged: (val) {
                      setState(() {
                        _shelves[index] = shelf.copyWith(isEnabled: val);
                        _markChanged();
                      });
                    },
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer.withAlpha(80),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(shelf.emoji, style: const TextStyle(fontSize: 20)),
                  ),
                  const SizedBox(width: 14),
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
                              shelf.title,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            _buildShelfTypeBadge(shelf.type),
                            Chip(
                              label: Text('$count arts', style: const TextStyle(fontSize: 10)),
                              padding: EdgeInsets.zero,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        if (shelf.subtitle != null && shelf.subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            shelf.subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
                          ),
                        ],
                      ],
                    ),
                  ),
                  // Quick Up / Down buttons
                  IconButton(
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                    tooltip: 'Move Up',
                    onPressed: index > 0
                        ? () {
                            setState(() {
                              final item = _shelves.removeAt(index);
                              _shelves.insert(index - 1, item);
                              _markChanged();
                            });
                          }
                        : null,
                  ),
                  IconButton(
                    icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                    tooltip: 'Move Down',
                    onPressed: index < _shelves.length - 1
                        ? () {
                            setState(() {
                              final item = _shelves.removeAt(index);
                              _shelves.insert(index + 1, item);
                              _markChanged();
                            });
                          }
                        : null,
                  ),
                  // Edit Shelf
                  IconButton(
                    icon: const Icon(Icons.edit_rounded, size: 18),
                    tooltip: 'Edit Shelf',
                    onPressed: () => _showEditShelfDialog(context, shelf, index),
                  ),
                  // Delete Shelf
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                    tooltip: 'Remove Shelf',
                    onPressed: () {
                      setState(() {
                        _shelves.removeAt(index);
                        _markChanged();
                      });
                    },
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildShelfTypeBadge(String type) {
    Color bg;
    Color fg;
    String label;

    switch (type) {
      case 'top10':
        bg = const Color(0xFFFFECE0);
        fg = const Color(0xFFD35400);
        label = 'Top 10';
        break;
      case 'seasonal':
        bg = const Color(0xFFE8F8F5);
        fg = const Color(0xFF16A085);
        label = 'Seasonal';
        break;
      case 'new':
        bg = const Color(0xFFEAF2F8);
        fg = const Color(0xFF2980B9);
        label = 'New';
        break;
      case 'quick':
        bg = const Color(0xFFFEF9E7);
        fg = const Color(0xFFB7950B);
        label = 'Quick Art';
        break;
      case 'category':
        bg = const Color(0xFFF4ECF7);
        fg = const Color(0xFF884EA0);
        label = 'Category';
        break;
      case 'custom':
        bg = const Color(0xFFE8F6F3);
        fg = const Color(0xFF1ABC9C);
        label = 'Custom Curated';
        break;
      default:
        bg = Colors.grey.shade200;
        fg = Colors.black87;
        label = type;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildShelfArtworkOrderingSection(ThemeData theme) {
    // Dropdown to pick which shelf to manage artworks for
    final customShelves = _shelves.where((s) => s.type == 'custom').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Curated Shelf Artwork Order',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Select a custom curated shelf to arrange its exact artwork sequence.',
                    style: TextStyle(color: theme.colorScheme.outline, fontSize: 13),
                  ),
                ],
              ),
            ),
            if (customShelves.isNotEmpty) ...[
              const SizedBox(width: 12),
              DropdownButton<String>(
                value: _selectedShelfIdForArtworks ?? customShelves.first.id,
                hint: const Text('Select Custom Shelf'),
                items: customShelves.map((s) {
                  return DropdownMenuItem(
                    value: s.id,
                    child: Text('${s.emoji} ${s.title}'),
                  );
                }).toList(),
                onChanged: (id) {
                  setState(() => _selectedShelfIdForArtworks = id);
                },
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (customShelves.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withAlpha(40),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded, color: Colors.blueAccent),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'No "Custom Curated" shelf exists yet. Add one using the "+ Add Shelf" button above to hand-pick and order specific artworks.',
                    style: TextStyle(color: theme.colorScheme.outline),
                  ),
                ),
              ],
            ),
          )
        else ...[
          Builder(
            builder: (context) {
              final activeShelfId = _selectedShelfIdForArtworks ?? customShelves.first.id;
              final shelfIndex = _shelves.indexWhere((s) => s.id == activeShelfId);
              if (shelfIndex == -1) return const SizedBox.shrink();

              final shelf = _shelves[shelfIndex];
              final arts = _getArtworksForShelf(shelf);

              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Artworks in "${shelf.title}" (${arts.length}):',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.add_photo_alternate_rounded, size: 16),
                        label: const Text('Add Artworks'),
                        onPressed: () => _showAddArtworkToCustomShelfDialog(context, shelf, shelfIndex),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 140,
                    child: arts.isEmpty
                        ? const Center(child: Text('No artworks in this custom shelf yet.'))
                        : ReorderableListView.builder(
                            scrollDirection: Axis.horizontal,
                            itemCount: arts.length,
                            onReorder: (oldIndex, newIndex) {
                              setState(() {
                                if (newIndex > oldIndex) newIndex -= 1;
                                final currentIds = List<String>.from(shelf.artworkIds ?? []);
                                final id = currentIds.removeAt(oldIndex);
                                currentIds.insert(newIndex, id);
                                _shelves[shelfIndex] = shelf.copyWith(artworkIds: currentIds);
                                _markChanged();
                              });
                            },
                            itemBuilder: (context, i) {
                              final art = arts[i];
                              return Container(
                                key: ValueKey(art.id),
                                width: 100,
                                margin: const EdgeInsets.only(right: 12),
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: theme.colorScheme.outlineVariant),
                                ),
                                child: Stack(
                                  children: [
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Center(
                                            child: ClipRRect(
                                              borderRadius: BorderRadius.circular(8),
                                              child: ArtPreview(art: art, size: 70),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '#${i + 1} ${art.name}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                    Positioned(
                                      top: -4,
                                      right: -4,
                                      child: IconButton(
                                        icon: const Icon(Icons.close_rounded, size: 14, color: Colors.red),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        onPressed: () {
                                          setState(() {
                                            final currentIds = List<String>.from(shelf.artworkIds ?? []);
                                            currentIds.remove(art.id);
                                            _shelves[shelfIndex] = shelf.copyWith(artworkIds: currentIds);
                                            _markChanged();
                                          });
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 2: FESTIVE & SEASONAL CAMPAIGN
  // ---------------------------------------------------------------------------

  Widget _buildFestiveTab(ThemeData theme) {
    final isMobile = MediaQuery.of(context).size.width < 750;

    final leftColumnWidgets = [
      // Campaign ID
      TextFormField(
        initialValue: _festive.campaignId,
        decoration: InputDecoration(
          labelText: 'Campaign Identifier',
          helperText: 'Unique ID for this campaign. Change this to re-show the popup to all players.',
          suffixIcon: IconButton(
            icon: const Icon(Icons.autorenew_rounded),
            tooltip: 'Generate new ID',
            onPressed: () {
              setState(() {
                _festive = _festive.copyWith(
                  campaignId: 'festive_${DateTime.now().millisecondsSinceEpoch}',
                );
                _markChanged();
              });
            },
          ),
        ),
        onChanged: (val) {
          _festive = _festive.copyWith(campaignId: val.trim());
          _markChanged();
        },
      ),
      const SizedBox(height: 16),

      // Title
      TextFormField(
        initialValue: _festive.title,
        decoration: const InputDecoration(
          labelText: 'Festive Greeting Title',
          hintText: 'e.g. Happy Diwali! 🪔 or Merry Christmas! 🎄',
        ),
        onChanged: (val) {
          setState(() {
            _festive = _festive.copyWith(title: val);
            _markChanged();
          });
        },
      ),
      const SizedBox(height: 16),

      // Emoji with Quick Chips
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Festival Icon / Emoji:', style: theme.textTheme.labelMedium),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              '🪔', '🎄', '🎃', '🎆', '🌸', '🏮', '🥚', '🦃', '🎊', '❤️', '🎨'
            ].map((emoji) {
              final isSel = _festive.emoji == emoji;
              return ChoiceChip(
                label: Text(emoji, style: const TextStyle(fontSize: 18)),
                selected: isSel,
                onSelected: (_) {
                  setState(() {
                    _festive = _festive.copyWith(emoji: emoji);
                    _markChanged();
                  });
                },
              );
            }).toList(),
          ),
        ],
      ),
      const SizedBox(height: 16),

      // Greeting Message
      TextFormField(
        initialValue: _festive.message,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Celebration Wishes & Message',
          hintText: 'Join the festival of colors with exclusive new artworks and claim free diamonds!',
        ),
        onChanged: (val) {
          setState(() {
            _festive = _festive.copyWith(message: val);
            _markChanged();
          });
        },
      ),
    ];

    final rightColumnWidgets = [
      // Theme Gradient Selector
      Text('Theme Gradient Card:', style: theme.textTheme.labelMedium),
      const SizedBox(height: 8),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          ('gold', 'Gold Celebration', const [Color(0xFFFFB703), Color(0xFFFB8500)]),
          ('crimson', 'Crimson Festival', const [Color(0xFFE63946), Color(0xFF9D0208)]),
          ('purple', 'Royal Purple', const [Color(0xFF7209B7), Color(0xFF3A0CA3)]),
          ('spring', 'Spring Blossom', const [Color(0xFF06D6A0), Color(0xFF118AB2)]),
          ('cyber', 'Cyber Neon', const [Color(0xFF4CC9F0), Color(0xFF4361EE)]),
          ('sunset', 'Sunset Glow', const [Color(0xFFFF5964), Color(0xFFFA9500)]),
        ].map((t) {
          final isSel = _festive.themeGradient == t.$1;
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              setState(() {
                _festive = _festive.copyWith(themeGradient: t.$1);
                _markChanged();
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: t.$3),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSel ? Colors.white : Colors.transparent,
                  width: 2.5,
                ),
                boxShadow: isSel
                    ? [
                        BoxShadow(
                          color: t.$3.first.withAlpha(120),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isSel) const Icon(Icons.check_circle_rounded, color: Colors.white, size: 16),
                  if (isSel) const SizedBox(width: 6),
                  Text(
                    t.$2,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
      const SizedBox(height: 20),

      // Diamond Bonus
      TextFormField(
        initialValue: '${_festive.rewardDiamonds}',
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          labelText: 'Bonus Gift Diamonds',
          helperText: 'Free diamonds awarded directly on claim (e.g. 50)',
          prefixIcon: Icon(Icons.diamond_rounded, color: Colors.amber),
        ),
        onChanged: (val) {
          final count = int.tryParse(val) ?? 0;
          setState(() {
            _festive = _festive.copyWith(rewardDiamonds: count);
            _markChanged();
          });
        },
      ),
      const SizedBox(height: 16),

      // Button Label
      TextFormField(
        initialValue: _festive.buttonLabel,
        decoration: const InputDecoration(
          labelText: 'Action Button Label',
          hintText: 'e.g. Claim & Explore! or Celebrate Now',
        ),
        onChanged: (val) {
          setState(() {
            _festive = _festive.copyWith(buttonLabel: val);
            _markChanged();
          });
        },
      ),
      const SizedBox(height: 16),

      // Target Type & Target Id
      Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _festive.targetType,
              decoration: const InputDecoration(labelText: 'Action Target'),
              items: const [
                DropdownMenuItem(value: 'none', child: Text('Close Only (Stay on Home)')),
                DropdownMenuItem(value: 'category', child: Text('Open Specific Category')),
              ],
              onChanged: (val) {
                setState(() {
                  _festive = _festive.copyWith(targetType: val ?? 'none');
                  _markChanged();
                });
              },
            ),
          ),
          if (_festive.targetType == 'category') ...[
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _categories.contains(_festive.targetId) ? _festive.targetId : null,
                decoration: const InputDecoration(labelText: 'Target Category'),
                items: _categories.map((c) {
                  return DropdownMenuItem(value: c, child: Text(c));
                }).toList(),
                onChanged: (val) {
                  setState(() {
                    _festive = _festive.copyWith(targetId: val);
                    _markChanged();
                  });
                },
              ),
            ),
          ],
        ],
      ),
    ];

    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 12 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Festive & Seasonal Celebration Popup',
                      style: (isMobile ? theme.textTheme.titleMedium : theme.textTheme.titleLarge)
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Trigger dynamic festive celebration popups directly from the cloud.',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                    ),
                  ],
                ),
              ),
              if (!isMobile) ...[
                const SizedBox(width: 16),
                FilledButton.icon(
                  icon: const Icon(Icons.visibility_rounded),
                  label: const Text('Test in Phone Simulator'),
                  onPressed: () {
                    setState(() => _showFestivePreviewInPhone = true);
                  },
                ),
              ],
            ],
          ),
          if (isMobile) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.visibility_rounded),
                label: const Text('Test in Phone Simulator'),
                onPressed: () {
                  setState(() => _showFestivePreviewInPhone = true);
                },
              ),
            ),
          ],
          const SizedBox(height: 20),

          // Master Switch Card
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.celebration_rounded, color: Colors.amber, size: 28),
              title: const Text('Enable Festive Campaign Popup in App', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: const Text('When enabled, players opening the app will receive this festive celebration greeting and bonus.'),
              value: _festive.isEnabled,
              onChanged: (val) {
                setState(() {
                  _festive = _festive.copyWith(isEnabled: val);
                  _markChanged();
                });
              },
            ),
          ),
          const SizedBox(height: 20),

          // Configuration Form
          if (isMobile) ...[
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: leftColumnWidgets),
            const SizedBox(height: 20),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: rightColumnWidgets),
          ] else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: leftColumnWidgets,
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: rightColumnWidgets,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 3: GROWTH & ENGAGEMENT
  // ---------------------------------------------------------------------------

  Widget _buildEngagementTab(ThemeData theme) {
    final isMobile = MediaQuery.of(context).size.width < 750;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 12 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Home Screen Engagement & Retention',
            style: (isMobile ? theme.textTheme.titleMedium : theme.textTheme.titleLarge)
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Configure top hero banners, daily spotlight recommendations, and surprise diamond reward gift boxes.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 20),

          // 1. Hero Carousel Banner
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.view_carousel_rounded, color: Colors.blueAccent),
                    title: const Text('Top Hero Carousel Banner', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('Prominently displays a gradient event banner at the top of the mobile home screen.'),
                    value: _engagement.heroBannerEnabled,
                    onChanged: (val) {
                      setState(() {
                        _engagement = _engagement.copyWith(heroBannerEnabled: val);
                        _markChanged();
                      });
                    },
                  ),
                  if (_engagement.heroBannerEnabled) ...[
                    const Divider(),
                    const SizedBox(height: 12),
                    if (isMobile) ...[
                      TextFormField(
                        initialValue: _engagement.heroBannerTitle,
                        decoration: const InputDecoration(labelText: 'Banner Headline'),
                        onChanged: (val) {
                          setState(() {
                            _engagement = _engagement.copyWith(heroBannerTitle: val);
                            _markChanged();
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        initialValue: _engagement.heroBannerBadge,
                        decoration: const InputDecoration(labelText: 'Tag Badge'),
                        onChanged: (val) {
                          setState(() {
                            _engagement = _engagement.copyWith(heroBannerBadge: val);
                            _markChanged();
                          });
                        },
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              initialValue: _engagement.heroBannerTitle,
                              decoration: const InputDecoration(labelText: 'Banner Headline'),
                              onChanged: (val) {
                                setState(() {
                                  _engagement = _engagement.copyWith(heroBannerTitle: val);
                                  _markChanged();
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 140,
                            child: TextFormField(
                              initialValue: _engagement.heroBannerBadge,
                              decoration: const InputDecoration(labelText: 'Tag Badge'),
                              onChanged: (val) {
                                setState(() {
                                  _engagement = _engagement.copyWith(heroBannerBadge: val);
                                  _markChanged();
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: _engagement.heroBannerSubtitle,
                      decoration: const InputDecoration(labelText: 'Banner Subtitle / Description'),
                      onChanged: (val) {
                        setState(() {
                          _engagement = _engagement.copyWith(heroBannerSubtitle: val);
                          _markChanged();
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _engagement.heroBannerGradient,
                            decoration: const InputDecoration(labelText: 'Theme Gradient'),
                            items: const [
                              DropdownMenuItem(value: 'sunset', child: Text('Sunset (Red/Orange)')),
                              DropdownMenuItem(value: 'ocean', child: Text('Ocean (Blue/Cyan)')),
                              DropdownMenuItem(value: 'cyber', child: Text('Cyber (Purple/Neon)')),
                              DropdownMenuItem(value: 'aurora', child: Text('Aurora (Green/Teal)')),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setState(() {
                                  _engagement = _engagement.copyWith(heroBannerGradient: val);
                                  _markChanged();
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _engagement.heroBannerTargetType,
                            decoration: const InputDecoration(labelText: 'Tap Action Target'),
                            items: const [
                              DropdownMenuItem(value: 'category', child: Text('Open Category')),
                              DropdownMenuItem(value: 'artwork', child: Text('Open Artwork')),
                              DropdownMenuItem(value: 'shelf', child: Text('Open Shelf')),
                              DropdownMenuItem(value: 'shop', child: Text('Open Diamond Shop')),
                              DropdownMenuItem(value: 'all', child: Text('Browse All Artworks')),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setState(() {
                                  _engagement = _engagement.copyWith(
                                    heroBannerTargetType: val,
                                    heroBannerTargetId: val == 'category'
                                        ? (_categories.isNotEmpty ? _categories.first : null)
                                        : val == 'shelf'
                                            ? (_shelves.isNotEmpty ? _shelves.first.id : null)
                                            : null,
                                  );
                                  _markChanged();
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    if (_engagement.heroBannerTargetType == 'category') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _categories.contains(_engagement.heroBannerTargetId)
                            ? _engagement.heroBannerTargetId
                            : (_categories.isNotEmpty ? _categories.first : null),
                        decoration: const InputDecoration(labelText: 'Target Category'),
                        items: [
                          for (final cat in _categories)
                            DropdownMenuItem(value: cat, child: Text(cat)),
                        ],
                        onChanged: (val) {
                          setState(() {
                            _engagement = _engagement.copyWith(heroBannerTargetId: val);
                            _markChanged();
                          });
                        },
                      ),
                    ] else if (_engagement.heroBannerTargetType == 'shelf') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _shelves.any((s) => s.id == _engagement.heroBannerTargetId)
                            ? _engagement.heroBannerTargetId
                            : (_shelves.isNotEmpty ? _shelves.first.id : null),
                        decoration: const InputDecoration(labelText: 'Target Shelf'),
                        items: [
                          for (final shelf in _shelves)
                            DropdownMenuItem(value: shelf.id, child: Text('${shelf.emoji} ${shelf.title}')),
                        ],
                        onChanged: (val) {
                          setState(() {
                            _engagement = _engagement.copyWith(heroBannerTargetId: val);
                            _markChanged();
                          });
                        },
                      ),
                    ] else if (_engagement.heroBannerTargetType == 'artwork') ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        initialValue: _engagement.heroBannerTargetId ?? '',
                        decoration: const InputDecoration(
                          labelText: 'Target Artwork ID',
                          hintText: 'e.g. art_001 or cat_mandala_05',
                        ),
                        onChanged: (val) {
                          setState(() {
                            _engagement = _engagement.copyWith(heroBannerTargetId: val.trim());
                            _markChanged();
                          });
                        },
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 2. Daily Spotlight Artwork
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.star_rounded, color: Colors.orangeAccent),
                    title: const Text('Daily Spotlight Recommendation', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('Feature a hand-picked "Artist of the Day" artwork right below the top bar.'),
                    value: _engagement.dailySpotlightEnabled,
                    onChanged: (val) {
                      setState(() {
                        _engagement = _engagement.copyWith(dailySpotlightEnabled: val);
                        _markChanged();
                      });
                    },
                  ),
                  if (_engagement.dailySpotlightEnabled) ...[
                    const Divider(),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: _engagement.dailySpotlightTitle,
                      decoration: const InputDecoration(labelText: 'Spotlight Title'),
                      onChanged: (val) {
                        setState(() {
                          _engagement = _engagement.copyWith(dailySpotlightTitle: val);
                          _markChanged();
                        });
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 3. Mystery Diamond Gift Box
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.card_giftcard_rounded, color: Colors.purpleAccent),
                    title: const Text('Mystery Diamond Gift Box', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('Show a tap-to-claim gift box for quick surprise diamonds.'),
                    value: _engagement.mysteryGiftBoxEnabled,
                    onChanged: (val) {
                      setState(() {
                        _engagement = _engagement.copyWith(mysteryGiftBoxEnabled: val);
                        _markChanged();
                      });
                    },
                  ),
                  if (_engagement.mysteryGiftBoxEnabled) ...[
                    const Divider(),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: '${_engagement.mysteryGiftDiamonds}',
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Diamonds in Mystery Box',
                        prefixIcon: Icon(Icons.diamond_rounded, color: Colors.purple),
                      ),
                      onChanged: (val) {
                        final d = int.tryParse(val) ?? 20;
                        setState(() {
                          _engagement = _engagement.copyWith(mysteryGiftDiamonds: d);
                          _markChanged();
                        });
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // DIALOGS: ADD / EDIT SHELF & ARTWORKS
  // ---------------------------------------------------------------------------

  void _showAddShelfDialog(BuildContext context) {
    String title = 'New Collection';
    String emoji = '✨';
    String type = 'category';
    String? category = _categories.isNotEmpty ? _categories.first : null;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Add Home Shelf'),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      initialValue: title,
                      decoration: const InputDecoration(labelText: 'Shelf Title'),
                      onChanged: (v) => title = v,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: emoji,
                      decoration: const InputDecoration(labelText: 'Emoji Icon'),
                      onChanged: (v) => emoji = v,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      decoration: const InputDecoration(labelText: 'Shelf Type / Filter'),
                      items: const [
                        DropdownMenuItem(value: 'top10', child: Text('Top 10 Must-Plays (Auto)')),
                        DropdownMenuItem(value: 'seasonal', child: Text('Seasonal Highlights (Auto)')),
                        DropdownMenuItem(value: 'new', child: Text('New & Trending (Auto)')),
                        DropdownMenuItem(value: 'quick', child: Text('Quick & Easy (Auto)')),
                        DropdownMenuItem(value: 'category', child: Text('Category Collection')),
                        DropdownMenuItem(value: 'custom', child: Text('Custom Hand-Picked Curated')),
                      ],
                      onChanged: (val) {
                        setDialogState(() => type = val ?? 'category');
                      },
                    ),
                    if (type == 'category') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: category,
                        decoration: const InputDecoration(labelText: 'Filter Category'),
                        items: _categories.map((c) {
                          return DropdownMenuItem(value: c, child: Text(c));
                        }).toList(),
                        onChanged: (val) => category = val,
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
                FilledButton(
                  onPressed: () {
                    final newShelf = ShelfConfig(
                      id: 'shelf_${DateTime.now().millisecondsSinceEpoch}',
                      title: title,
                      emoji: emoji,
                      type: type,
                      category: type == 'category' ? category : null,
                      artworkIds: type == 'custom' ? [] : null,
                      sortOrder: _shelves.length * 10,
                    );
                    setState(() {
                      _shelves.add(newShelf);
                      _markChanged();
                    });
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Add Shelf'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showEditShelfDialog(BuildContext context, ShelfConfig shelf, int index) {
    String title = shelf.title;
    String emoji = shelf.emoji;
    String? subtitle = shelf.subtitle;
    String type = shelf.type;
    String? category = shelf.category;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text('Edit "${shelf.title}"'),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      initialValue: title,
                      decoration: const InputDecoration(labelText: 'Shelf Title'),
                      onChanged: (v) => title = v,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: emoji,
                      decoration: const InputDecoration(labelText: 'Emoji Icon'),
                      onChanged: (v) => emoji = v,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: subtitle,
                      decoration: const InputDecoration(labelText: 'Subtitle / Description'),
                      onChanged: (v) => subtitle = v,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      decoration: const InputDecoration(labelText: 'Shelf Type / Filter'),
                      items: const [
                        DropdownMenuItem(value: 'top10', child: Text('Top 10 Must-Plays (Auto)')),
                        DropdownMenuItem(value: 'seasonal', child: Text('Seasonal Highlights (Auto)')),
                        DropdownMenuItem(value: 'new', child: Text('New & Trending (Auto)')),
                        DropdownMenuItem(value: 'quick', child: Text('Quick & Easy (Auto)')),
                        DropdownMenuItem(value: 'category', child: Text('Category Collection')),
                        DropdownMenuItem(value: 'custom', child: Text('Custom Hand-Picked Curated')),
                      ],
                      onChanged: (val) {
                        setDialogState(() => type = val ?? 'category');
                      },
                    ),
                    if (type == 'category') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _categories.contains(category) ? category : null,
                        decoration: const InputDecoration(labelText: 'Filter Category'),
                        items: _categories.map((c) {
                          return DropdownMenuItem(value: c, child: Text(c));
                        }).toList(),
                        onChanged: (val) => category = val,
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
                FilledButton(
                  onPressed: () {
                    setState(() {
                      _shelves[index] = shelf.copyWith(
                        title: title,
                        emoji: emoji,
                        subtitle: subtitle,
                        type: type,
                        category: type == 'category' ? category : null,
                      );
                      _markChanged();
                    });
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAddArtworkToCustomShelfDialog(BuildContext context, ShelfConfig shelf, int shelfIndex) {
    String search = '';
    final activeIds = (shelf.artworkIds ?? []).toSet();

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final candidates = _catalog.where((e) {
              if (e.hidden) return false;
              if (activeIds.contains(e.art.id)) return false;
              if (search.isEmpty) return true;
              return e.art.name.toLowerCase().contains(search.toLowerCase()) ||
                  e.art.id.toLowerCase().contains(search.toLowerCase()) ||
                  e.category.toLowerCase().contains(search.toLowerCase());
            }).toList();

            return AlertDialog(
              title: Text('Add Artworks to "${shelf.title}"'),
              content: SizedBox(
                width: 500,
                height: 480,
                child: Column(
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search by artwork name, ID or category...',
                      ),
                      onChanged: (val) {
                        setDialogState(() => search = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: candidates.isEmpty
                          ? const Center(child: Text('No matching artworks found.'))
                          : ListView.builder(
                              itemCount: candidates.length,
                              itemBuilder: (context, i) {
                                final entry = candidates[i];
                                return ListTile(
                                  leading: ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: ArtPreview(art: entry.art, size: 40),
                                  ),
                                  title: Text(entry.art.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                  subtitle: Text('${entry.category} · Diff: ${entry.art.difficulty}'),
                                  trailing: FilledButton.tonal(
                                    child: const Text('Add'),
                                    onPressed: () {
                                      setDialogState(() {
                                        activeIds.add(entry.art.id);
                                      });
                                      setState(() {
                                        final list = List<String>.from(shelf.artworkIds ?? []);
                                        list.add(entry.art.id);
                                        _shelves[shelfIndex] = shelf.copyWith(artworkIds: list);
                                        _markChanged();
                                      });
                                    },
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Done'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  List<Color> _gradientColorsFor(String theme) {
    switch (theme.toLowerCase()) {
      case 'crimson':
        return const [Color(0xFFE63946), Color(0xFF9D0208)];
      case 'purple':
        return const [Color(0xFF7209B7), Color(0xFF3A0CA3)];
      case 'spring':
        return const [Color(0xFF06D6A0), Color(0xFF118AB2)];
      case 'cyber':
        return const [Color(0xFF4CC9F0), Color(0xFF4361EE)];
      case 'sunset':
        return const [Color(0xFFFF5964), Color(0xFFFA9500)];
      case 'ocean':
        return const [Color(0xFF0077B6), Color(0xFF00B4D8)];
      case 'aurora':
        return const [Color(0xFF70E000), Color(0xFF007200)];
      case 'gold':
      default:
        return const [Color(0xFFFFB703), Color(0xFFFB8500)];
    }
  }
}
