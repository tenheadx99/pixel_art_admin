import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pixel_art_admin/core/flavors.dart';
import 'package:pixel_art_admin/core/schema/achievements_config.dart';
import 'package:pixel_art_admin/core/schema/ads_config.dart';
import 'package:pixel_art_admin/core/schema/announcement_config.dart';
import 'package:pixel_art_admin/core/schema/app_version_config.dart';
import 'package:pixel_art_admin/core/schema/economy_config.dart';
import 'package:pixel_art_admin/core/schema/social_links_config.dart';
import 'package:pixel_art_admin/screens/achievements_config_screen.dart';
import 'package:pixel_art_admin/services/config_service.dart';
import 'package:pixel_art_admin/state/admin_state.dart';

class _FakeConfigService implements ConfigService {
  AchievementsConfig currentConfig = AchievementsConfig(
    isEnabled: true,
    achievements: List.from(AchievementsConfig.defaultAchievements),
  );

  bool saveCalled = false;
  bool copyAllCalled = false;

  @override
  Future<AchievementsConfig> loadAchievements(String flavorId) async =>
      currentConfig;

  @override
  Future<void> saveAchievements(
      String flavorId, AchievementsConfig config) async {
    saveCalled = true;
    currentConfig = config;
  }

  @override
  Future<int> copyAchievementsToAllFlavors(
      String sourceFlavorId, AchievementsConfig config) async {
    copyAllCalled = true;
    currentConfig = config;
    return kFlavors.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _buildWrapper({
  required Widget child,
  required AdminState adminState,
  required ConfigService configService,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AdminState>.value(value: adminState),
      Provider<ConfigService>.value(value: configService),
    ],
    child: MaterialApp(
      home: child,
    ),
  );
}

void main() {
  late AdminState adminState;
  late _FakeConfigService fakeConfigService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    adminState = AdminState();
    fakeConfigService = _FakeConfigService();
  });

  group('AchievementsConfigScreen Responsive Tests', () {
    testWidgets('Renders on desktop screen (1200x900) without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(_buildWrapper(
        child: const AchievementsConfigScreen(),
        adminState: adminState,
        configService: fakeConfigService,
      ));

      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Achievements'), findsWidgets);
      expect(find.text('Broadcast All'), findsOneWidget);
      expect(find.text('Save Changes'), findsOneWidget);
      expect(find.text('Add Achievement'), findsOneWidget);
    });

    testWidgets('Renders on compact screen (320x640) without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(_buildWrapper(
        child: const AchievementsConfigScreen(),
        adminState: adminState,
        configService: fakeConfigService,
      ));

      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Achievements'), findsWidgets);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('Filter chips operate without overflow on mobile',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(_buildWrapper(
        child: const AchievementsConfigScreen(),
        adminState: adminState,
        configService: fakeConfigService,
      ));

      await tester.pumpAndSettle();

      // Tap on Milestones filter
      final milestonesFinder = find.widgetWithText(FilterChip, 'Milestones (5)');
      if (milestonesFinder.evaluate().isNotEmpty) {
        await tester.tap(milestonesFinder);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Opens Add Achievement dialog on mobile without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(_buildWrapper(
        child: const AchievementsConfigScreen(),
        adminState: adminState,
        configService: fakeConfigService,
      ));

      await tester.pumpAndSettle();

      final addBtn = find.text('Add Achievement');
      expect(addBtn, findsOneWidget);
      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('New Achievement'), findsOneWidget);
      expect(find.text('Achievement Title'), findsOneWidget);

      // Cancel dialog
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
