import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/core/schema/remote_artwork.dart';
import 'package:pixel_art_admin/screens/artwork_editor_screen.dart';
import 'package:pixel_art_admin/services/catalog_service.dart';
import 'package:pixel_art_admin/widgets/color_picker_dialog.dart';

PixelArt _art() => PixelArt(
      id: 'rmt_test_1',
      name: 'Rocket',
      gridWidth: 4,
      gridHeight: 4,
      grid: [
        [1, 1, 2, 0],
        [1, 2, 2, 0],
        [3, 3, 2, 0],
        [3, 1, 1, 0],
      ],
      colorMap: {
        1: const Color(0xFFFF0000),
        2: const Color(0xFF00FF00),
        3: const Color(0xFF0000FF),
      },
    );

Future<void> _pumpEditor(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1600, 1100);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  // Push the editor as a route (like the artwork list does) so the AppBar
  // gets a real back button and PopScope is exercised.
  final navKey = GlobalKey<NavigatorState>();
  final art = _art();
  await tester.pumpWidget(
    MaterialApp(navigatorKey: navKey, home: const Scaffold()),
  );
  navKey.currentState!.push(
    MaterialPageRoute<bool>(
      builder: (_) => ArtworkEditorScreen(
        entry: CatalogEntry(
          art: art,
          isBundled: false,
          remote: RemoteArtwork(art: art),
        ),
        flavorId: 'pixely',
        gemStyle: false,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

FilledButton _saveButton(WidgetTester tester) => tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Save changes'),
        matching: find.byType(FilledButton),
      ),
    );

void main() {
  testWidgets('palette renders swatches with usage counts; save starts '
      'disabled', (tester) async {
    await _pumpEditor(tester);

    expect(find.text('Palette (3 colors)'), findsOneWidget);
    expect(find.byTooltip('Color 1 — 5 cells'), findsOneWidget);
    expect(find.byTooltip('Color 2 — 4 cells'), findsOneWidget);
    expect(find.byTooltip('Color 3 — 3 cells'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets('replace via color picker marks the editor dirty',
      (tester) async {
    await _pumpEditor(tester);

    await tester.tap(find.byTooltip('Color 1 — 5 cells'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace…'));
    await tester.pumpAndSettle();

    expect(find.text('Pick a color'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(find.text('Pick a color'), findsNothing);
    expect(_saveButton(tester).onPressed, isNotNull);
  });

  testWidgets('merge flow folds one color into another', (tester) async {
    await _pumpEditor(tester);

    await tester.tap(find.byTooltip('Color 3 — 3 cells'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge into…'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Color 1 — 5 cells'));
    await tester.pumpAndSettle();

    expect(find.text('Palette (2 colors)'), findsOneWidget);
    expect(find.byTooltip('Color 1 — 8 cells'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNotNull);
  });

  testWidgets('remove, undo and redo round-trip', (tester) async {
    await _pumpEditor(tester);

    await tester.tap(find.byTooltip('Color 2 — 4 cells'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Palette (2 colors)'), findsOneWidget);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Palette (3 colors)'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull); // back to original

    await tester.tap(find.byTooltip('Redo'));
    await tester.pumpAndSettle();
    expect(find.text('Palette (2 colors)'), findsOneWidget);
  });

  testWidgets('compact renumbers a sparse palette', (tester) async {
    await _pumpEditor(tester);

    // Remove color 2 → numbers {1, 3} are sparse.
    await tester.tap(find.byTooltip('Color 2 — 4 cells'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Compact numbering'));
    await tester.pumpAndSettle();

    expect(find.text('Palette renumbered 1–2'), findsOneWidget);
    expect(find.byTooltip('Color 2 — 3 cells'), findsOneWidget); // was 3
  });

  testWidgets('auto-merge dialog previews the resulting color count',
      (tester) async {
    await _pumpEditor(tester);

    await tester.tap(find.text('Auto-merge similar…'));
    await tester.pumpAndSettle();

    // Pure red/green/blue are far apart — nothing merges at threshold 24.
    expect(find.text('3 colors → 3 colors'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets('back with unsaved edits shows the discard prompt',
      (tester) async {
    await _pumpEditor(tester);

    await tester.tap(find.byTooltip('Color 2 — 4 cells'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);

    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Palette (2 colors)'), findsOneWidget);
  });

  testWidgets('editing the name enables save', (tester) async {
    await _pumpEditor(tester);

    await tester.enterText(
        find.widgetWithText(TextField, 'Rocket'), 'Rocket v2');
    await tester.pumpAndSettle();
    expect(_saveButton(tester).onPressed, isNotNull);
  });

  testWidgets('help dialog lists the editor features', (tester) async {
    await _pumpEditor(tester);

    await tester.tap(find.byTooltip('How editing works'));
    await tester.pumpAndSettle();

    expect(find.text('How editing works'), findsOneWidget);
    expect(find.text('Merge into…'), findsWidgets); // help row + button
    expect(find.text('Auto-merge similar'), findsOneWidget);
    expect(find.text('Saving'), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('How editing works'), findsNothing);
  });

  testWidgets('color picker returns the hex-entered color', (tester) async {
    Color? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () async {
                picked = await ColorPickerDialog.show(
                  context,
                  initial: const Color(0xFF112233),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'FF8800');
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(picked, const Color(0xFFFF8800));
  });

  testWidgets('mobile layout anchors sticky canvas and toggles collapse/expand cleanly', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final navKey = GlobalKey<NavigatorState>();
    final art = _art();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navKey, home: const Scaffold()),
    );
    navKey.currentState!.push(
      MaterialPageRoute<bool>(
        builder: (_) => ArtworkEditorScreen(
          entry: CatalogEntry(
            art: art,
            isBundled: false,
            remote: RemoteArtwork(art: art),
          ),
          flavorId: 'pixely',
          gemStyle: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify sticky canvas appears
    expect(find.text('Canvas (4×4)'), findsOneWidget);
    expect(find.byTooltip('Collapse Canvas'), findsOneWidget);

    // Tap collapse canvas
    await tester.tap(find.byTooltip('Collapse Canvas'));
    await tester.pumpAndSettle();

    // Collapsed header appears
    expect(find.byTooltip('Expand Canvas'), findsOneWidget);
    expect(find.text('4×4 • 3 colors'), findsOneWidget);

    // Tap expand canvas
    await tester.tap(find.byTooltip('Expand Canvas'));
    await tester.pumpAndSettle();

    expect(find.text('Canvas (4×4)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow mobile screen (360x780) renders editor without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final navKey = GlobalKey<NavigatorState>();
    final art = _art();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navKey, home: const Scaffold()),
    );
    navKey.currentState!.push(
      MaterialPageRoute<bool>(
        builder: (_) => ArtworkEditorScreen(
          entry: CatalogEntry(
            art: art,
            isBundled: false,
            remote: RemoteArtwork(art: art),
          ),
          flavorId: 'pixely',
          gemStyle: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Canvas (4×4)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile layout dock displays status pill and updates on dirty edit', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final navKey = GlobalKey<NavigatorState>();
    final art = _art();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navKey, home: const Scaffold()),
    );
    navKey.currentState!.push(
      MaterialPageRoute<bool>(
        builder: (_) => ArtworkEditorScreen(
          entry: CatalogEntry(
            art: art,
            isBundled: false,
            remote: RemoteArtwork(art: art),
          ),
          flavorId: 'pixely',
          gemStyle: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Bottom dock displays 'No changes' initially
    expect(find.text('No changes'), findsOneWidget);
    expect(find.text('3 colors'), findsOneWidget);

    // Tap color swatch to select, then remove it
    await tester.tap(find.byTooltip('Color 2 — 4 cells'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    // Bottom dock now displays 'Unsaved edits' and updated palette count
    expect(find.text('Unsaved edits'), findsOneWidget);
    expect(find.text('2 colors'), findsOneWidget);

    // Double tap canvas triggers zoom
    await tester.tap(find.byType(InteractiveViewer));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(InteractiveViewer));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

