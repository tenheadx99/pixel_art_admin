import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_admin/core/flavors.dart';
import 'package:pixel_art_admin/core/models/daily_activity_stat.dart';
import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/screens/daily_completed_artworks_screen.dart';
import 'package:pixel_art_admin/services/catalog_service.dart';
import 'package:pixel_art_admin/widgets/art_preview.dart';
import 'package:pixel_art_admin/widgets/artwork_preview_dialog.dart';

PixelArt _createMockArt({
  required String id,
  required String name,
  String category = 'Animals',
  int difficulty = 2,
  bool isPremium = false,
}) {
  return PixelArt(
    id: id,
    name: name,
    category: category,
    difficulty: difficulty,
    isPremium: isPremium,
    gridWidth: 8,
    gridHeight: 8,
    grid: List.generate(8, (_) => List.generate(8, (_) => 1)),
    colorMap: {1: const Color(0xFF4CAF50)},
  );
}

CatalogEntry _createMockEntry({
  required String id,
  required String name,
  String category = 'Animals',
  int difficulty = 2,
  bool isPremium = false,
  int sortOrder = 0,
}) {
  final art = _createMockArt(
    id: id,
    name: name,
    category: category,
    difficulty: difficulty,
    isPremium: isPremium,
  );
  return CatalogEntry(
    art: art,
    isBundled: true,
    manifestIndex: sortOrder,
  );
}

void main() {
  final flavor = kFlavors.first;
  final sampleEntries = [
    _createMockEntry(id: 'cat_1', name: 'Fluffy Cat', category: 'Animals', difficulty: 1),
    _createMockEntry(id: 'dog_1', name: 'Golden Retriever', category: 'Animals', difficulty: 3),
    _createMockEntry(id: 'pizza_1', name: 'Pepperoni Pizza', category: 'Food', difficulty: 2),
    _createMockEntry(id: 'dragon_1', name: 'Ruby Dragon', category: 'Fantasy', difficulty: 5, isPremium: true),
  ];

  final allTimeStats = {
    'cat_1': 120,
    'dog_1': 85,
    'pizza_1': 60,
    'dragon_1': 45,
  };

  testWidgets('DailyCompletedArtworksScreen renders header, KPIs, and artwork preview images', (tester) async {
    final stat = DailyActivityStat(
      dateKey: '2026-11-20',
      date: DateTime(2026, 11, 20),
      completions: 25,
      dailyPixelCompletions: 7,
      uniqueArtworks: 3,
      artworkCompletions: {
        'cat_1': 15,
        'dog_1': 10,
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: DailyCompletedArtworksScreen(
          stat: stat,
          flavor: flavor,
          catalog: sampleEntries,
          allTimeStats: allTimeStats,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Check title and date
    expect(find.textContaining('Nov 20, 2026'), findsWidgets);
    expect(find.textContaining('25 completions'), findsWidgets);

    // Check KPI breakdown
    expect(find.text('Total Completions'), findsOneWidget);
    expect(find.text('25'), findsWidgets);
    expect(find.text('Daily Challenge'), findsOneWidget);
    expect(find.text('7'), findsWidgets);

    // Check artworks rendered
    expect(find.text('Fluffy Cat'), findsOneWidget);
    expect(find.text('Golden Retriever'), findsOneWidget);

    // Check that ArtPreview custom painter widgets are rendered for images
    expect(find.byType(ArtPreview), findsWidgets);

    // Check daily completions pill
    expect(find.text('15 today'), findsOneWidget);
    expect(find.text('10 today'), findsOneWidget);
  });

  testWidgets('DailyCompletedArtworksScreen is responsive on mobile (360x780) with zero overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final stat = DailyActivityStat(
      dateKey: '2026-11-20',
      date: DateTime(2026, 11, 20),
      completions: 18,
      dailyPixelCompletions: 4,
      uniqueArtworks: 3,
      artworkCompletions: {
        'cat_1': 8,
        'dog_1': 6,
        'pizza_1': 4,
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: DailyCompletedArtworksScreen(
          stat: stat,
          flavor: flavor,
          catalog: sampleEntries,
          allTimeStats: allTimeStats,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify elements on mobile
    expect(find.text('Fluffy Cat'), findsOneWidget);
    expect(find.text('Pepperoni Pizza'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DailyCompletedArtworksScreen search filter works', (tester) async {
    final stat = DailyActivityStat(
      dateKey: '2026-11-20',
      date: DateTime(2026, 11, 20),
      completions: 20,
      uniqueArtworks: 3,
      artworkCompletions: {
        'cat_1': 10,
        'pizza_1': 10,
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: DailyCompletedArtworksScreen(
          stat: stat,
          flavor: flavor,
          catalog: sampleEntries,
          allTimeStats: allTimeStats,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fluffy Cat'), findsOneWidget);
    expect(find.text('Pepperoni Pizza'), findsOneWidget);

    // Type "Pizza" in search box
    await tester.enterText(find.byType(TextField), 'Pizza');
    await tester.pumpAndSettle();

    expect(find.text('Fluffy Cat'), findsNothing);
    expect(find.text('Pepperoni Pizza'), findsOneWidget);

    // Clear search
    await tester.tap(find.byIcon(Icons.clear_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Fluffy Cat'), findsOneWidget);
  });

  testWidgets('DailyCompletedArtworksScreen shows zero completions empty state when 0 completions', (tester) async {
    final stat = DailyActivityStat(
      dateKey: '2026-11-20',
      date: DateTime(2026, 11, 20),
      completions: 0,
      dailyPixelCompletions: 0,
      uniqueArtworks: 0,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: DailyCompletedArtworksScreen(
          stat: stat,
          flavor: flavor,
          catalog: sampleEntries,
          allTimeStats: allTimeStats,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No Artworks Completed on this Day'), findsOneWidget);
    expect(find.byType(ArtPreview), findsNothing);
  });

  testWidgets('Tapping artwork card opens ArtworkPreviewDialog', (tester) async {
    final stat = DailyActivityStat(
      dateKey: '2026-11-20',
      date: DateTime(2026, 11, 20),
      completions: 5,
      uniqueArtworks: 1,
      artworkCompletions: {'cat_1': 5},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: DailyCompletedArtworksScreen(
          stat: stat,
          flavor: flavor,
          catalog: sampleEntries,
          allTimeStats: allTimeStats,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap on Fluffy Cat
    await tester.tap(find.text('Fluffy Cat'));
    await tester.pumpAndSettle();

    // ArtworkPreviewDialog should be open
    expect(find.byType(ArtworkPreviewDialog), findsOneWidget);
  });
}
