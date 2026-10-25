import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pixel_art_admin/core/flavors.dart';
import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/services/catalog_service.dart';
import 'package:pixel_art_admin/widgets/copy_artwork_dialog.dart';

PixelArt _createSampleArt({String id = 'sample_1', String name = 'Golden Cat'}) {
  return PixelArt(
    id: id,
    name: name,
    gridWidth: 3,
    gridHeight: 3,
    grid: [
      [1, 1, 0],
      [1, 2, 0],
      [0, 0, 0],
    ],
    colorMap: {
      1: const Color(0xFFFFD700),
      2: const Color(0xFFFF8C00),
    },
    category: 'Animals',
    difficulty: 2,
    isPremium: true,
  );
}

void main() {
  testWidgets('CopyArtworkDialog renders title and target apps (excluding current)',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final art = _createSampleArt();
    final entry = CatalogEntry(art: art, isBundled: false);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CopyArtworkDialog(
            currentFlavorId: 'original',
            entries: [entry],
          ),
        ),
      ),
    );

    // Dialog title
    expect(find.text('Copy "Golden Cat"'), findsOneWidget);
    // Source App
    expect(find.text('Pixely'), findsOneWidget);

    // Destination Apps: should list other flavors (devotional, anime, pixelcalm, etc.)
    expect(find.text('Divine Pixels'), findsOneWidget);
    expect(find.text('Anime Pixels'), findsOneWidget);
    expect(find.text('PixelCalm'), findsOneWidget);
    expect(find.text('Gem Art'), findsOneWidget);

    // Initial state: copy button disabled when nothing selected
    final copyButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Copy to 0 Apps'),
    );
    expect(copyButton.onPressed, isNull);

    // Select all button works
    await tester.tap(find.text('Select All'));
    await tester.pump();

    // Now button should be enabled with all target apps count
    final targetCount = kFlavors.length - 1;
    expect(find.text('Copy to $targetCount Apps'), findsOneWidget);

    // Deselect all works
    await tester.tap(find.text('Deselect All'));
    await tester.pump();
    expect(find.text('Copy to 0 Apps'), findsOneWidget);

    // Selecting a single flavor
    await tester.tap(find.text('PixelCalm'));
    await tester.pump();
    expect(find.text('Copy to 1 App'), findsOneWidget);
  });

  testWidgets('Category override toggle switches between original and custom category',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final art = _createSampleArt();
    final entry = CatalogEntry(art: art, isBundled: false);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CopyArtworkDialog(
            currentFlavorId: 'original',
            entries: [entry],
          ),
        ),
      ),
    );

    // Default: keep original category
    expect(find.text('Keep original category ("Animals")'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    // Uncheck keep original category
    await tester.tap(find.text('Keep original category ("Animals")'));
    await tester.pump();

    // Custom Category text field appears
    expect(find.text('Custom Target Category'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });
}
