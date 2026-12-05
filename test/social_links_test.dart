import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pixel_art_admin/core/flavors.dart';
import 'package:pixel_art_admin/core/schema/ads_config.dart';
import 'package:pixel_art_admin/core/schema/achievements_config.dart';
import 'package:pixel_art_admin/core/schema/announcement_config.dart';
import 'package:pixel_art_admin/core/schema/app_version_config.dart';
import 'package:pixel_art_admin/core/schema/economy_config.dart';
import 'package:pixel_art_admin/core/schema/social_links_config.dart';
import 'package:pixel_art_admin/screens/social_links_screen.dart';
import 'package:pixel_art_admin/services/config_service.dart';
import 'package:pixel_art_admin/state/admin_state.dart';

class _FakeConfigService implements ConfigService {
  SocialLinksConfig currentSocialConfig = const SocialLinksConfig(
    isEnabled: true,
    sectionTitle: 'COMMUNITY & SOCIAL',
    links: [
      SocialLinkConfig(
        id: 'ig_test',
        platform: 'instagram',
        title: 'Instagram Art Page',
        subtitle: '@pixelyart',
        url: 'https://instagram.com/pixelyart',
        colorHex: '#E1306C',
        isEnabled: true,
        order: 0,
      ),
      SocialLinkConfig(
        id: 'fb_test',
        platform: 'facebook',
        title: 'Facebook Group',
        subtitle: 'Coloring fans',
        url: 'https://facebook.com/groups/pixelyart',
        colorHex: '#1877F2',
        isEnabled: true,
        order: 1,
      ),
    ],
  );

  bool saveCalled = false;
  bool copyAllCalled = false;

  @override
  Future<SocialLinksConfig> loadSocialLinks(String flavorId) async =>
      currentSocialConfig;

  @override
  Future<void> saveSocialLinks(
      String flavorId, SocialLinksConfig config) async {
    saveCalled = true;
    currentSocialConfig = config;
  }

  @override
  Future<int> copySocialLinksToAllFlavors(
      String sourceFlavorId, SocialLinksConfig config) async {
    copyAllCalled = true;
    currentSocialConfig = config;
    return kFlavors.length;
  }

  @override
  Future<AdsConfig> loadAds(String flavorId) async => AdsConfig.defaults;
  @override
  Future<void> saveAds(String flavorId, AdsConfig config) async {}
  @override
  Future<AppVersionConfig> loadApp(String flavorId) async =>
      const AppVersionConfig();
  @override
  Future<void> saveApp(String flavorId, AppVersionConfig config) async {}
  @override
  Future<EconomyConfig> loadEconomy(String flavorId) async =>
      EconomyConfig.defaults;
  @override
  Future<void> saveEconomy(String flavorId, EconomyConfig config) async {}
  @override
  Future<void> saveDiamondShop(String flavorId,
      {required bool isShopEnabled,
      required Map<String, dynamic> economyFields,
      required List<DiamondPackConfig> diamondPacks}) async {}
  @override
  Future<void> savePaywall(String flavorId, PaywallConfig paywall) async {}
  @override
  Future<AnnouncementConfig> loadAnnouncement(String flavorId) async =>
      const AnnouncementConfig();
  @override
  Future<void> saveAnnouncement(
      String flavorId, AnnouncementConfig config) async {}
  @override
  Future<AchievementsConfig> loadAchievements(String flavorId) async =>
      const AchievementsConfig();
  @override
  Future<void> saveAchievements(
      String flavorId, AchievementsConfig config) async {}
  @override
  Future<int> copyAchievementsToAllFlavors(
      String sourceFlavorId, AchievementsConfig config) async => 0;
  @override
  Future<Map<String, DateTime?>> lastUpdated(String flavorId) async => {};
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Social Platform Presets & Schema', () {
    test('SocialPlatformPreset parses strings correctly', () {
      expect(SocialPlatformPreset.fromString('instagram'),
          SocialPlatformPreset.instagram);
      expect(SocialPlatformPreset.fromString('facebook'),
          SocialPlatformPreset.facebook);
      expect(SocialPlatformPreset.fromString('youtube'),
          SocialPlatformPreset.youtube);
      expect(SocialPlatformPreset.fromString('discord'),
          SocialPlatformPreset.discord);
      expect(SocialPlatformPreset.fromString('x'), SocialPlatformPreset.x);
      expect(SocialPlatformPreset.fromString('twitter'), SocialPlatformPreset.x);
      expect(SocialPlatformPreset.fromString('tiktok'),
          SocialPlatformPreset.tiktok);
      expect(SocialPlatformPreset.fromString('telegram'),
          SocialPlatformPreset.telegram);
      expect(SocialPlatformPreset.fromString('reddit'),
          SocialPlatformPreset.reddit);
      expect(SocialPlatformPreset.fromString('pinterest'),
          SocialPlatformPreset.pinterest);
      expect(SocialPlatformPreset.fromString('website'),
          SocialPlatformPreset.website);
      expect(SocialPlatformPreset.fromString('web'),
          SocialPlatformPreset.website);
      expect(SocialPlatformPreset.fromString('unknown_xyz'),
          SocialPlatformPreset.custom);
    });

    test('SocialLinkConfig toMap and fromMap serialization', () {
      const config = SocialLinkConfig(
        id: 'yt_1',
        platform: 'youtube',
        title: 'Official YouTube',
        subtitle: 'Watch timelapses',
        url: 'https://youtube.com/@pixely',
        iconKey: 'youtube',
        colorHex: '#FF0000',
        isEnabled: true,
        order: 2,
      );

      final map = config.toMap();
      expect(map['id'], 'yt_1');
      expect(map['platform'], 'youtube');
      expect(map['title'], 'Official YouTube');
      expect(map['subtitle'], 'Watch timelapses');
      expect(map['url'], 'https://youtube.com/@pixely');
      expect(map['colorHex'], '#FF0000');
      expect(map['isEnabled'], true);
      expect(map['order'], 2);

      final restored = SocialLinkConfig.fromMap(map);
      expect(restored.id, 'yt_1');
      expect(restored.title, 'Official YouTube');
      expect(restored.resolvedIcon, Icons.smart_display_rounded);
      expect(restored.resolvedColor, const Color(0xFFFF0000));
    });

    test('SocialLinksConfig serialization and defaults', () {
      const config = SocialLinksConfig(
        isEnabled: true,
        sectionTitle: 'CONNECT WITH US',
        links: [
          SocialLinkConfig(
            id: 'discord_link',
            platform: 'discord',
            title: 'Discord Community',
            url: 'https://discord.gg/pixely',
            isEnabled: true,
            order: 0,
          ),
        ],
      );

      final map = config.toMap();
      final restored = SocialLinksConfig.fromMap(map);
      expect(restored.isEnabled, isTrue);
      expect(restored.sectionTitle, 'CONNECT WITH US');
      expect(restored.links.length, 1);
      expect(restored.links.first.id, 'discord_link');
      expect(restored.links.first.platform, 'discord');
      expect(restored.links.first.resolvedIcon, Icons.discord);
    });
  });

  group('SocialLinksScreen Widget Tests', () {
    late _FakeConfigService fakeConfigService;
    late AdminState adminState;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      adminState = AdminState(prefs: prefs);
      fakeConfigService = _FakeConfigService();
    });

    Widget createWidgetUnderTest() {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<AdminState>.value(value: adminState),
          Provider<ConfigService>.value(value: fakeConfigService),
        ],
        child: const MaterialApp(
          home: SocialLinksScreen(),
        ),
      );
    }

    testWidgets('Renders header, controls, configured links, and preview',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // Check Header & Controls
      expect(find.textContaining('Social & Web Links'), findsOneWidget);
      expect(find.text('Unlock to Edit'), findsOneWidget);
      expect(find.text('Show Community & Social Links in Settings'),
          findsOneWidget);
      expect(find.text('CONFIGURED LINKS'), findsOneWidget);
      expect(find.text('LIVE SETTINGS PREVIEW'), findsOneWidget);

      // Check Configured Links
      expect(find.text('Instagram Art Page'), findsAtLeastNWidgets(1));
      expect(find.text('@pixelyart'), findsAtLeastNWidgets(1));
      expect(find.text('Facebook Group'), findsAtLeastNWidgets(1));

      // Toggle Dark Mode in Preview
      await tester.tap(find.byTooltip('Dark Mode Preview'));
      await tester.pumpAndSettle();
      expect(find.text('LIVE SETTINGS PREVIEW'), findsOneWidget);

      // Toggle Edit Mode ON
      await tester.tap(find.text('Unlock to Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Mode ON'), findsOneWidget);
    });

    testWidgets('Opens Add Link modal and allows selecting platform presets',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // Unlock edit mode
      await tester.tap(find.text('Unlock to Edit'));
      await tester.pumpAndSettle();

      // Tap "Add Link" button
      await tester.tap(find.text('Add Link'));
      await tester.pumpAndSettle();

      expect(find.text('Add Social or Web Link'), findsOneWidget);
      expect(find.text('SELECT PLATFORM PRESET'), findsOneWidget);

      // Tap on YouTube preset chip
      await tester.tap(find.text('YouTube'));
      await tester.pumpAndSettle();

      // Verify title field auto-updated to YouTube Channel
      expect(find.text('YouTube Channel'), findsOneWidget);

      // Cancel dialog
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Add Social or Web Link'), findsNothing);
    });
  });
}
