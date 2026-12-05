import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pixel_art_admin/core/models/daily_activity_stat.dart';
import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/core/schema/ads_config.dart';
import 'package:pixel_art_admin/core/schema/economy_config.dart';
import 'package:pixel_art_admin/screens/dashboard_screen.dart';
import 'package:pixel_art_admin/screens/economy_screen.dart';
import 'package:pixel_art_admin/screens/vip_subscription_screen.dart';
import 'package:pixel_art_admin/services/catalog_service.dart';
import 'package:pixel_art_admin/services/config_service.dart';
import 'package:pixel_art_admin/state/admin_state.dart';

class _FakeCatalogService implements CatalogService {
  List<CatalogEntry> entries = [];

  @override
  Future<int?> loadCatalogVersion(String flavorId) async => 42;

  @override
  Future<List<CatalogEntry>> loadCatalog(String flavorId,
      {bool forceRefresh = false}) async {
    return entries;
  }

  @override
  Future<Map<String, int>> loadStats(String flavorId) async => {};

  @override
  Future<List<DailyActivityStat>> loadDailyStats(String flavorId,
      {int days = 14}) async =>
      [];

  @override
  Future<void> saveDailyStats(
      String flavorId, List<DailyActivityStat> stats) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConfigService implements ConfigService {
  EconomyConfig economy = EconomyConfig.defaults;
  AdsConfig ads = AdsConfig.defaults;
  bool saveDiamondShopCalled = false;
  bool savePaywallCalled = false;

  @override
  Future<EconomyConfig> loadEconomy(String flavorId) async => economy;

  @override
  Future<void> saveDiamondShop(
    String flavorId, {
    required bool isShopEnabled,
    required Map<String, dynamic> economyFields,
    required List<DiamondPackConfig> diamondPacks,
  }) async {
    saveDiamondShopCalled = true;
    final map = economy.toMap();
    map['isShopEnabled'] = isShopEnabled;
    map.addAll(economyFields);
    map['diamondPacks'] = diamondPacks.map((p) => p.toMap()).toList();
    economy = EconomyConfig.fromMap(map);
  }

  @override
  Future<void> savePaywall(String flavorId, PaywallConfig paywall) async {
    savePaywallCalled = true;
    final map = economy.toMap();
    map['paywall'] = {
      'is_vip_subscription_enabled': paywall.isVipSubscriptionEnabled,
      'default_plan': paywall.defaultPlan,
      'show_urgency_timer': paywall.showUrgencyTimer,
      'urgency_duration_hours': paywall.urgencyDurationHours,
      'urgency_headline': paywall.urgencyHeadline,
    };
    economy = EconomyConfig.fromMap(map);
  }

  @override
  Future<AdsConfig> loadAds(String flavorId) async => ads;

  @override
  Future<Map<String, DateTime?>> lastUpdated(String flavorId) async => {
        'ads': DateTime.now().subtract(const Duration(minutes: 5)),
        'economy': DateTime.now().subtract(const Duration(hours: 1)),
      };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _buildWrapper({
  required Widget child,
  required AdminState adminState,
  required _FakeCatalogService catalogService,
  required _FakeConfigService configService,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AdminState>.value(value: adminState),
      Provider<CatalogService>.value(value: catalogService),
      Provider<ConfigService>.value(value: configService),
    ],
    child: MaterialApp(
      home: Scaffold(body: child),
    ),
  );
}

PixelArt _createMockArt(String id, String name, String category, {bool isPremium = false}) {
  return PixelArt(
    id: id,
    name: name,
    category: category,
    isPremium: isPremium,
    gridWidth: 8,
    gridHeight: 8,
    grid: List.generate(8, (_) => List.generate(8, (_) => 1)),
    colorMap: {1: Colors.red},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AdminState adminState;
  late _FakeCatalogService catalogService;
  late _FakeConfigService configService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    adminState = AdminState(prefs: prefs);
    catalogService = _FakeCatalogService();
    configService = _FakeConfigService();

    catalogService.entries = [
      CatalogEntry(art: _createMockArt('art_1', 'Tiger', 'Animals'), isBundled: true),
      CatalogEntry(art: _createMockArt('art_2', 'Lion', 'Animals'), isBundled: false),
      CatalogEntry(art: _createMockArt('art_3', 'Apple', 'Food', isPremium: true), isBundled: false),
    ];
  });

  group('1. DashboardScreen Modernization & Quick Hub', () {
    testWidgets('Renders Executive Header, catalog telemetry, and quick navigation hub',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int? navigatedIndex;

      await tester.pumpWidget(_buildWrapper(
        child: DashboardScreen(
          onNavigate: (index) => navigatedIndex = index,
        ),
        adminState: adminState,
        catalogService: catalogService,
        configService: configService,
      ));

      await tester.pumpAndSettle();

      // Executive Header & Live Catalog Version
      expect(find.textContaining('Overview'), findsOneWidget);
      expect(find.text('Publish Live'), findsOneWidget);

      // Verify Quick Management Hub is removed
      expect(find.text('Quick Management Hub'), findsNothing);

      // Tapping telemetry card triggers onNavigate callback
      await tester.tap(find.text('Total Artworks'));
      expect(navigatedIndex, equals(1));

      // Telemetry Cards
      expect(find.text('Total Artworks'), findsOneWidget);
      expect(find.text('Bundled Assets'), findsOneWidget);
      expect(find.text('Remote Catalog'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Category Breakdown'),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Category Breakdown'), findsOneWidget);
    });

    testWidgets('Dashboard renders on mobile screen (360x780) without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(_buildWrapper(
        child: const DashboardScreen(),
        adminState: adminState,
        catalogService: catalogService,
        configService: configService,
      ));

      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Overview'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Difficulty & Engagement Curve'),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Difficulty & Engagement Curve'), findsOneWidget);
    });
  });

  group('2. EconomyScreen & Diamond Shop', () {
    testWidgets('Renders Diamond Shop tabs, master status, and opens Live Shop Preview modal',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(_buildWrapper(
        child: const EconomyScreen(),
        adminState: adminState,
        catalogService: catalogService,
        configService: configService,
      ));

      await tester.pumpAndSettle();

      // Header & Master Shop Banner
      expect(find.textContaining('Diamond Shop & Economy'), findsOneWidget);
      expect(find.textContaining('Dynamic Diamond Shop: Active'), findsOneWidget);

      // Live Shop Preview chip
      expect(find.text('Live Shop Preview'), findsOneWidget);

      // Tap Live Shop Preview to open bottom sheet simulator
      await tester.tap(find.text('Live Shop Preview'));
      await tester.pumpAndSettle();

      expect(find.text('Player In-App Diamond Shop Preview'), findsOneWidget);
      expect(find.text('Your Balance:'), findsOneWidget);
      expect(find.text('1,450 💎'), findsOneWidget);

      // Close modal
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Switch to Economy Balancing tab
      await tester.tap(find.text('Economy & Progression Balancing'));
      await tester.pumpAndSettle();

      expect(find.text('Earning diamonds'), findsOneWidget);
      expect(find.text('Shop prices (diamonds)'), findsOneWidget);
    });

    testWidgets('EconomyScreen renders on mobile screen (360x780) without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(_buildWrapper(
        child: const EconomyScreen(),
        adminState: adminState,
        catalogService: catalogService,
        configService: configService,
      ));

      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Diamond Shop & Economy'), findsOneWidget);
    });
  });

  group('3. VipSubscriptionScreen & Paywall', () {
    testWidgets('Renders VIP Plans, metrics, and opens Live Paywall Preview sheet',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(_buildWrapper(
        child: const VipSubscriptionScreen(),
        adminState: adminState,
        catalogService: catalogService,
        configService: configService,
      ));

      await tester.pumpAndSettle();

      // Header & Status chips
      expect(find.textContaining('VIP Pass & Subscription Plans'), findsOneWidget);
      expect(find.textContaining('VIP Status:'), findsOneWidget);
      expect(find.textContaining('Active Plans:'), findsOneWidget);

      // Plans present
      expect(find.text('Yearly VIP Pass'), findsAtLeast(1));
      expect(find.text('Monthly VIP Pass'), findsAtLeast(1));

      // Open Live Paywall Preview
      await tester.tap(find.text('Live Paywall Preview'));
      await tester.pumpAndSettle();

      expect(find.text('In-App Paywall Simulator'), findsOneWidget);
      expect(find.text('Unlock Pixel VIP Pass'), findsOneWidget);
      expect(find.text('100% Ad-Free Experience'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('CONTINUE'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('CONTINUE'), findsOneWidget);

      // Close modal
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Switch to A/B & Urgency Settings tab
      await tester.tap(find.text('Paywall A/B & Urgency Settings'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Default Plan Selection'), findsOneWidget);
      expect(find.textContaining('Urgency Discount Timer'), findsOneWidget);
      expect(find.text('Live In-App Banner Preview:'), findsOneWidget);
    });

    testWidgets('VipSubscriptionScreen renders on mobile (360x780) without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(_buildWrapper(
        child: const VipSubscriptionScreen(),
        adminState: adminState,
        catalogService: catalogService,
        configService: configService,
      ));

      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('VIP Pass & Subscription Plans'), findsOneWidget);
    });
  });
}
