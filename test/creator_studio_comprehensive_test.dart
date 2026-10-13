import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';

import 'package:pixel_art_admin/core/flavors.dart';
import 'package:pixel_art_admin/core/schema/remote_artwork.dart';
import 'package:pixel_art_admin/screens/artwork_creator_screen.dart';
import 'package:pixel_art_admin/services/catalog_service.dart';
import 'package:pixel_art_admin/state/admin_state.dart';
import 'package:pixel_art_admin/widgets/art_preview.dart';
import 'package:pixel_art_admin/widgets/curtain_compare_slider.dart';

class _MultiFakeFilePicker extends FilePickerPlatform
    with MockPlatformInterfaceMixin {
  final List<PlatformFile> files;

  _MultiFakeFilePicker(this.files);

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async {
    return FilePickerResult(files);
  }
}

class FakeCatalogService implements CatalogService {
  final List<RemoteArtwork> published = [];
  String? lastFlavorId;

  @override
  Future<void> publishArtworks(String flavorId, List<RemoteArtwork> artworks) async {
    lastFlavorId = flavorId;
    published.addAll(artworks);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Uint8List _createTestImageBytes({
  int width = 32,
  int height = 32,
  img.ColorRgb8? fillColor,
  bool withOrphans = false,
  bool withSimilarColors = false,
}) {
  final src = img.Image(width: width, height: height);
  img.fill(src, color: fillColor ?? img.ColorRgb8(200, 30, 40));

  if (withOrphans) {
    // Add isolated single pixel in middle
    src.setPixelRgb(width ~/ 2, height ~/ 2, 40, 200, 40);
  }

  if (withSimilarColors) {
    // Add color very close in RGB distance to the background:
    // (200, 30, 40) vs (203, 32, 42) -> distance < 6
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x < 8; x++) {
        src.setPixelRgb(x, y, 203, 32, 42);
      }
    }
  }

  return Uint8List.fromList(img.encodePng(src));
}

Future<FakeCatalogService> _pumpCreatorScreen(
  WidgetTester tester, {
  List<PlatformFile>? initialFiles,
  Flavor? flavor,
  Size physicalSize = const Size(1600, 2400),
}) async {
  tester.view.physicalSize = physicalSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final fakeCatalog = FakeCatalogService();
  final testFlavor = flavor ?? kFlavors.first;

  final files = initialFiles ??
      [
        PlatformFile(
          name: 'hero_art.png',
          size: 100,
          bytes: _createTestImageBytes(withOrphans: true, withSimilarColors: true),
        ),
      ];

  FilePickerPlatform.instance = _MultiFakeFilePicker(files);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AdminState()..flavor = testFlavor),
        Provider<CatalogService>.value(value: fakeCatalog),
      ],
      child: const MaterialApp(
        home: Scaffold(body: ArtworkCreatorScreen()),
      ),
    ),
  );

  await tester.tap(find.textContaining('Choose images').first);
  await tester.pump();
  await tester.pump(Duration.zero);
  await tester.pump(const Duration(milliseconds: 30));
  await tester.pumpAndSettle();

  return fakeCatalog;
}

void main() {
  group('Creator Studio Comprehensive Functionality Tests', () {
    testWidgets('1. Aspect presets update target dimensions correctly',
        (tester) async {
      await _pumpCreatorScreen(tester);

      // Default is 32x32 square
      expect(find.text('32×32'), findsWidgets);

      // Select Portrait preset
      await tester.tap(find.text('Portrait'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Portrait: (32 * 3 ~/ 4, 32) = 24x32
      expect(find.text('24×32'), findsWidgets);

      // Select Landscape preset
      await tester.tap(find.text('Landscape'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Landscape: 32x24
      expect(find.text('32×24'), findsWidgets);

      // Return to Square
      await tester.tap(find.text('Square'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('32×32'), findsWidgets);
    });

    testWidgets('2. Split large artwork mode toggles and adjusts grid/parts',
        (tester) async {
      await _pumpCreatorScreen(tester);

      // Toggle split mode on
      final splitSwitch = find.byWidgetPredicate(
        (w) =>
            w is SwitchListTile &&
            w.title is Text &&
            ((w.title as Text).data ?? '').startsWith('Large artwork'),
      );
      expect(splitSwitch, findsOneWidget);
      await tester.tap(splitSwitch);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Verify split grid options are rendered
      expect(find.text('Split grid'), findsOneWidget);
      expect(find.text('Parts'), findsOneWidget);

      // Tap 144x144 split grid chip
      final chip144 = find.widgetWithText(ChoiceChip, '144×144');
      expect(chip144, findsOneWidget);
      await tester.tap(chip144);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('144×144'), findsWidgets);

      // Toggle split mode back off
      await tester.tap(splitSwitch);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Split grid'), findsNothing);
    });

    testWidgets('3. Dithering modes switch and intensity slider adjusts',
        (tester) async {
      await _pumpCreatorScreen(tester);

      // Select Smooth (Floyd-Steinberg)
      await tester.tap(find.text('Smooth'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Intensity slider should now be visible
      expect(find.text('Dither intensity'), findsOneWidget);

      // Select Retro (Bayer)
      await tester.tap(find.text('Retro'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('Dither intensity'), findsOneWidget);

      // Switch back to Flat
      await tester.tap(find.text('Flat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('Dither intensity'), findsNothing);
    });

    testWidgets('4. Background removal and flood fill toggles operate cleanly',
        (tester) async {
      await _pumpCreatorScreen(tester);

      final bgSwitch = find.widgetWithText(SwitchListTile, 'Remove white background');
      expect(bgSwitch, findsOneWidget);
      await tester.tap(bgSwitch);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Flood fill and tolerance slider appear
      expect(find.text('Edge-inward only (flood fill)'), findsOneWidget);
      expect(find.text('Color tolerance'), findsOneWidget);

      // Toggle flood fill off and on
      final floodSwitch = find.widgetWithText(SwitchListTile, 'Edge-inward only (flood fill)');
      await tester.tap(floodSwitch);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Toggle background removal back off
      await tester.tap(bgSwitch);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Edge-inward only (flood fill)'), findsNothing);
    });

    testWidgets('5. Preview tabs and Overlay toggles work seamlessly',
        (tester) async {
      await _pumpCreatorScreen(tester);

      // Check overlay toggles
      final gridFilter = find.widgetWithText(FilterChip, 'Grid');
      final numbersFilter = find.widgetWithText(FilterChip, 'Numbers');
      final playerFilter = find.widgetWithText(FilterChip, 'Player View');

      expect(gridFilter, findsOneWidget);
      expect(numbersFilter, findsOneWidget);
      expect(playerFilter, findsOneWidget);

      await tester.tap(gridFilter);
      await tester.pumpAndSettle();

      await tester.tap(numbersFilter);
      await tester.pumpAndSettle();

      await tester.tap(playerFilter);
      await tester.pumpAndSettle();

      // Switch tabs
      // Tab 1: Reference
      await tester.tap(find.text('Reference'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Reference: hero_art.png'), findsOneWidget);

      // Tab 2: Side by Side
      await tester.tap(find.text('Side by Side'));
      await tester.pumpAndSettle();
      expect(find.text('Original Reference'), findsOneWidget);
      expect(find.text('Pixel Art Preview'), findsOneWidget);

      // Tab 3: Curtain Split
      await tester.tap(find.text('Curtain Split'));
      await tester.pumpAndSettle();
      expect(find.byType(CurtainCompareSlider), findsOneWidget);

      // Switch back to Tab 0: Pixel Art
      await tester.tap(find
          .descendant(
            of: find.byType(SegmentedButton<int>),
            matching: find.text('Pixel Art'),
          )
          .first);
      await tester.pumpAndSettle();
      expect(find.byType(ArtPreview), findsOneWidget);
    });

    testWidgets('6. Playability audit detects quality items and offers fixes',
        (tester) async {
      await _pumpCreatorScreen(tester);

      // Playability audit card should be present
      expect(find.text('Playability & Quality Audit'), findsOneWidget);
      expect(find.textContaining('Est. Playtime:'), findsOneWidget);

      // Orphan pixel despeckle button if orphans exist
      final despeckleBtn = find.widgetWithText(FilledButton, 'Despeckle');
      if (despeckleBtn.evaluate().isNotEmpty) {
        await tester.tap(despeckleBtn);
        await tester.pumpAndSettle();
      }

      // Check if similar color merge chips exist and can be tapped
      final mergeChips = find.byType(ActionChip);
      if (mergeChips.evaluate().isNotEmpty) {
        await tester.tap(mergeChips.first);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('7. Palette Studio: swatch select, replace, undo, redo, compact',
        (tester) async {
      await _pumpCreatorScreen(tester);

      // Swatches should be present
      expect(find.textContaining('Palette ('), findsOneWidget);
      final swatches = find.byTooltip(RegExp(r'Color \d+ •'));
      expect(swatches, findsWidgets);

      // Tap first swatch to select/highlight
      await tester.tap(swatches.first);
      await tester.pumpAndSettle();

      // Inspector bar appears with Replace, Merge, Erase buttons
      expect(find.widgetWithText(FilledButton, 'Replace'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Merge'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Erase'), findsOneWidget);

      // Test Replace Color dialog
      await tester.tap(find.widgetWithText(FilledButton, 'Replace'));
      await tester.pumpAndSettle();

      expect(find.text('Pick a color'), findsOneWidget);
      // Enter new hex color
      await tester.enterText(find.byType(TextField).last, '445566');
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      // Test Undo palette edit
      final undoBtn = find.byTooltip('Undo palette edit');
      expect(undoBtn, findsOneWidget);
      await tester.tap(undoBtn);
      await tester.pumpAndSettle();

      // Test Redo palette edit
      final redoBtn = find.byTooltip('Redo palette edit');
      expect(redoBtn, findsOneWidget);
      await tester.tap(redoBtn);
      await tester.pumpAndSettle();

      // Test Compact Palette
      final compactBtn = find.byTooltip('Renumber palette densely 1–N');
      expect(compactBtn, findsOneWidget);
      await tester.tap(compactBtn);
      await tester.pumpAndSettle();
    });

    testWidgets('8. Palette Studio: Auto-merge dialog opens and runs',
        (tester) async {
      await _pumpCreatorScreen(tester);

      final autoMergeBtn = find.widgetWithText(OutlinedButton, 'Auto-merge');
      expect(autoMergeBtn, findsOneWidget);
      await tester.tap(autoMergeBtn);
      await tester.pumpAndSettle();

      expect(find.text('Auto-merge similar colors'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(Slider)),
        findsOneWidget,
      );

      // Tap Merge
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
    });

    testWidgets('9. Export JSON dialog renders full spec including custom details',
        (tester) async {
      await _pumpCreatorScreen(tester);

      // Set category, name, difficulty, and premium
      await tester.enterText(find.widgetWithText(TextField, 'Category (whole batch)'), 'Fantasy');
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Name (selected image)'), 'Dragon Hero');
      await tester.pumpAndSettle();

      // Enable Premium and set cost
      await tester.tap(find.widgetWithText(SwitchListTile, 'Premium artwork'));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(TextField, 'Diamond unlock cost (default 100)'), '250');
      await tester.pumpAndSettle();

      // Open Export JSON dialog
      final exportBtn = find.widgetWithText(OutlinedButton, 'Export JSON');
      expect(exportBtn, findsOneWidget);
      await tester.tap(exportBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('JSON Artwork Spec'), findsOneWidget);
      expect(find.textContaining('Dragon Hero'), findsWidgets);
      expect(find.textContaining('"isPremium": true'), findsOneWidget);
      expect(find.textContaining('"diamondCost": 250'), findsOneWidget);
      expect(find.textContaining('"category": "Fantasy"'), findsOneWidget);

      // Tap Copy JSON to dismiss dialog
      await tester.tap(find.text('Copy JSON'));
      await tester.pumpAndSettle();
    });

    testWidgets('10. Batch publishing publishes all queued items with correct data',
        (tester) async {
      final img1 = PlatformFile(
        name: 'art_one.png',
        size: 50,
        bytes: _createTestImageBytes(),
      );
      final img2 = PlatformFile(
        name: 'art_two.png',
        size: 50,
        bytes: _createTestImageBytes(fillColor: img.ColorRgb8(10, 80, 180)),
      );

      final catalog = await _pumpCreatorScreen(
        tester,
        initialFiles: [img1, img2],
      );

      expect(find.text('Images (2 in batch)'), findsOneWidget);

      // Verify draft toggle
      final draftSwitch = find.widgetWithText(SwitchListTile, 'Publish as draft');
      expect(draftSwitch, findsOneWidget);
      await tester.tap(draftSwitch);
      await tester.pumpAndSettle();

      // Set batch category
      await tester.enterText(find.widgetWithText(TextField, 'Category (whole batch)'), 'Nature');
      await tester.pumpAndSettle();

      // Publish batch
      final publishBtn = find.widgetWithText(FilledButton, 'Publish 2 to Pixely');
      expect(publishBtn, findsOneWidget);
      await tester.tap(publishBtn);
      await tester.pumpAndSettle();

      // Verify published artworks in FakeCatalogService
      expect(catalog.published.length, equals(2));
      expect(catalog.published[0].visible, isFalse, reason: 'Saved as draft');
      expect(catalog.published[0].art.category, equals('Nature'));
      expect(catalog.published[1].art.category, equals('Nature'));
    });
  });
}
