import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:pixel_art_admin/core/flavors.dart';
import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/core/schema/remote_artwork.dart';
import 'package:pixel_art_admin/screens/artwork_list_screen.dart';
import 'package:pixel_art_admin/services/catalog_service.dart';
import 'package:pixel_art_admin/state/admin_state.dart';

class _FakeCatalogService implements CatalogService {
  List<CatalogEntry> entries = [];
  Map<String, int> stats = {};
  bool globalPremium = true;

  @override
  Future<List<CatalogEntry>> loadCatalog(String flavorId,
      {bool forceRefresh = false}) async {
    return entries;
  }

  @override
  Future<Map<String, int>> loadStats(String flavorId) async {
    return stats;
  }

  @override
  Future<bool> loadPremiumArtworksEnabled(String flavorId) async {
    return globalPremium;
  }

  @override
  Future<void> setPremiumArtworksEnabled(String flavorId, bool enabled) async {
    globalPremium = enabled;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PixelArt _sampleArt(
  String id,
  String name, {
  String category = 'Animals',
  bool isPremium = false,
  int diamondCost = 100,
}) {
  return PixelArt(
    id: id,
    name: name,
    category: category,
    isPremium: isPremium,
    diamondCost: diamondCost,
    gridWidth: 16,
    gridHeight: 16,
    grid: List.generate(16, (_) => List.generate(16, (_) => 1)),
    colorMap: {1: const Color(0xFFFF5533)},
  );
}

Future<_FakeCatalogService> _pumpArtworkList(
  WidgetTester tester, {
  List<CatalogEntry>? entries,
  Size physicalSize = const Size(1200, 800),
}) async {
  tester.view.physicalSize = physicalSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.resetPhysicalSize());

  final fakeCatalog = _FakeCatalogService();
  fakeCatalog.entries = entries ??
      [
        CatalogEntry(
          art: _sampleArt('art_1', 'Majestic Tiger', category: 'Animals'),
          isBundled: true,
        ),
        CatalogEntry(
          art: _sampleArt(
            'rmt_art_2',
            'Golden Sunset',
            category: 'Nature',
            isPremium: true,
            diamondCost: 250,
          ),
          isBundled: false,
          remote: RemoteArtwork(
            art: _sampleArt(
              'rmt_art_2',
              'Golden Sunset',
              category: 'Nature',
              isPremium: true,
              diamondCost: 250,
            ),
            visible: true,
          ),
        ),
      ];
  fakeCatalog.stats = {'art_1': 42};

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => AdminState()..flavor = kFlavors.first,
        ),
        Provider<CatalogService>.value(value: fakeCatalog),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: ArtworkListScreen(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return fakeCatalog;
}

void main() {
  group('ArtworkListScreen UI & UX Tests', () {
    testWidgets('1. Desktop layout renders header, filters, badges, and list rows',
        (tester) async {
      await _pumpArtworkList(tester, physicalSize: const Size(1200, 850));

      // Header title and count badge
      expect(find.text('2 items'), findsOneWidget);
      expect(find.text('Catalog & Overrides'), findsOneWidget);

      // Header quick actions on desktop
      expect(find.text('Global Premium: ON'), findsOneWidget);
      expect(find.text('Upload JSON'), findsOneWidget);
      expect(find.text('Publish Live'), findsOneWidget);
      expect(find.byIcon(Icons.checklist_rounded), findsOneWidget);

      // Filter chips and category selector
      expect(find.text('Category: All'), findsOneWidget);
      expect(find.text('Bundled'), findsOneWidget);
      expect(find.text('Remote'), findsOneWidget);
      expect(find.text('Premium'), findsWidgets);

      // Artworks rendered in list view
      expect(find.text('Majestic Tiger'), findsOneWidget);
      expect(find.text('BUNDLED'), findsOneWidget);
      expect(find.text('Golden Sunset'), findsOneWidget);
      expect(find.text('REMOTE'), findsOneWidget);
      expect(find.text('42 completed'), findsOneWidget);
      expect(find.text('PREMIUM (250 💎)'), findsOneWidget);
    });

    testWidgets('2. Mobile layout (360x780) renders without RenderFlex overflow',
        (tester) async {
      await _pumpArtworkList(tester, physicalSize: const Size(360, 780));

      // Compact mobile header
      expect(find.text('Publish'), findsOneWidget);
      expect(find.byIcon(Icons.more_vert_rounded), findsWidgets);
      expect(find.text('2 items'), findsOneWidget);

      // Both artworks visible
      expect(find.text('Majestic Tiger'), findsOneWidget);
      expect(find.text('Golden Sunset'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('3. Grid View toggle switches to gallery cards seamlessly',
        (tester) async {
      await _pumpArtworkList(tester, physicalSize: const Size(390, 844));

      // Tap Grid view segment
      await tester.tap(find.byTooltip('Gallery Grid View'));
      await tester.pumpAndSettle();

      // Card titles visible
      expect(find.text('Majestic Tiger'), findsOneWidget);
      expect(find.text('Golden Sunset'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('4. Search bar filters artworks dynamically and shows active pill',
        (tester) async {
      await _pumpArtworkList(tester);

      // Enter search query
      final searchField = find.byType(TextField);
      await tester.enterText(searchField, 'Tiger');
      // Wait for 250ms debounce
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Majestic Tiger is shown, Golden Sunset is filtered out
      expect(find.text('Majestic Tiger'), findsOneWidget);
      expect(find.text('Golden Sunset'), findsNothing);
      expect(find.text('Showing 1 of 2 artworks'), findsOneWidget);

      // Clear search
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Golden Sunset'), findsOneWidget);
    });

    testWidgets('5. Batch selection bar shows count and bulk actions',
        (tester) async {
      await _pumpArtworkList(tester);

      // Tap Batch toggle icon
      await tester.tap(find.byIcon(Icons.checklist_rounded));
      await tester.pumpAndSettle();

      // Batch bar visible
      expect(find.text('Bulk Hide'), findsOneWidget);
      expect(find.text('Bulk Show'), findsOneWidget);
      expect(find.text('Make Premium'), findsOneWidget);
      expect(find.text('Exit Batch'), findsOneWidget);

      // Exit Batch Mode
      await tester.tap(find.text('Exit Batch'));
      await tester.pumpAndSettle();

      expect(find.text('Bulk Hide'), findsNothing);
    });

    testWidgets('6. Empty search view renders styled card with Clear Filters button',
        (tester) async {
      await _pumpArtworkList(tester);

      final searchField = find.byType(TextField);
      await tester.enterText(searchField, 'NonExistentArtwork');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('No Artworks Found'), findsOneWidget);
      expect(find.text('Clear All Filters'), findsOneWidget);

      await tester.tap(find.text('Clear All Filters'));
      await tester.pumpAndSettle();

      expect(find.text('Majestic Tiger'), findsOneWidget);
      expect(find.text('Golden Sunset'), findsOneWidget);
    });

    testWidgets('7. Empty catalog view displays informative illustration card',
        (tester) async {
      await _pumpArtworkList(tester, entries: []);

      expect(find.text('No Artworks in Catalog Yet'), findsOneWidget);
      expect(find.text('Upload JSON Artwork'), findsOneWidget);
      expect(find.text('Reload Catalog'), findsOneWidget);
    });
  });
}
