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
import 'package:pixel_art_admin/services/converter_service.dart';
import 'package:pixel_art_admin/state/admin_state.dart';

class _FakeFilePicker extends FilePickerPlatform
    with MockPlatformInterfaceMixin {
  final Uint8List bytes;

  _FakeFilePicker(this.bytes);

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
    return FilePickerResult([
      PlatformFile(name: 'vibrant_sample.png', size: bytes.length, bytes: bytes),
    ]);
  }
}

class _TestCatalogService implements CatalogService {
  final List<RemoteArtwork> published = [];

  @override
  Future<void> publishArtworks(String flavorId, List<RemoteArtwork> artworks) async {
    published.addAll(artworks);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Uint8List _makeColorfulBytes() {
  final src = img.Image(width: 32, height: 32);
  for (var y = 0; y < 32; y++) {
    for (var x = 0; x < 32; x++) {
      src.setPixelRgb(x, y, (x * 8) % 255, (y * 8) % 255, 120);
    }
  }
  return Uint8List.fromList(img.encodePng(src));
}

void main() {
  group('Color Grading Presets & Saturation Tests', () {
    test('ConverterService applies saturation adjustment cleanly', () {
      final converter = ConverterService();
      final bytes = _makeColorfulBytes();

      final normalArt = converter.convert(
        bytes: bytes,
        id: 'norm',
        name: 'Normal',
        gridWidth: 16,
        gridHeight: 16,
        maxColors: 8,
        saturation: 0.0,
      );

      final saturatedArt = converter.convert(
        bytes: bytes,
        id: 'sat',
        name: 'Saturated',
        gridWidth: 16,
        gridHeight: 16,
        maxColors: 8,
        saturation: 0.4,
      );

      expect(normalArt.colorMap.isNotEmpty, isTrue);
      expect(saturatedArt.colorMap.isNotEmpty, isTrue);
    });

    testWidgets('Tapping color grading preset chips updates sliders and converts',
        (tester) async {
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final bytes = _makeColorfulBytes();
      FilePickerPlatform.instance = _FakeFilePicker(bytes);
      final fakeCatalog = _TestCatalogService();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AdminState()..flavor = kFlavors.first),
            Provider<CatalogService>.value(value: fakeCatalog),
          ],
          child: const MaterialApp(
            home: Scaffold(body: ArtworkCreatorScreen(initialStep: 3)),
          ),
        ),
      );

      await tester.tap(find.textContaining('Choose images').first);
      await tester.pump();
      await tester.pump(Duration.zero);
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pumpAndSettle();

      // Check preset chips exist (expandable section, default hidden)
      expect(find.text('Color grading preset'), findsOneWidget);
      await tester.tap(find.text('Color grading preset'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ChoiceChip, 'Original'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Vibrant'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Pastel'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Retro 8-Bit'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Warm Glow'), findsOneWidget);

      // Tap Vibrant preset
      await tester.tap(find.widgetWithText(ChoiceChip, 'Vibrant'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Verify Saturation slider is rendered and shows 35%
      expect(find.text('Saturation'), findsOneWidget);
      expect(find.text('35%'), findsOneWidget); // Vibrant saturation is 0.35

      // Tap Pastel preset
      await tester.tap(find.widgetWithText(ChoiceChip, 'Pastel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('-25%'), findsOneWidget); // Pastel saturation is -0.25

      // Tap Reset button on Saturation slider
      final resetButtons = find.byTooltip('Reset');
      expect(resetButtons, findsWidgets);
      await tester.tap(resetButtons.last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Saturation resets back to 0%
      expect(find.text('0%'), findsWidgets);
    });

    testWidgets('Seasonal / Limited-time artwork toggle enables date window',
        (tester) async {
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final bytes = _makeColorfulBytes();
      FilePickerPlatform.instance = _FakeFilePicker(bytes);
      final fakeCatalog = _TestCatalogService();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AdminState()..flavor = kFlavors.first),
            Provider<CatalogService>.value(value: fakeCatalog),
          ],
          child: const MaterialApp(
            home: Scaffold(body: ArtworkCreatorScreen(initialStep: 3)),
          ),
        ),
      );

      await tester.tap(find.textContaining('Choose images').first);
      await tester.pump();
      await tester.pump(Duration.zero);
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pumpAndSettle();

      final seasonalSwitch =
          find.widgetWithText(SwitchListTile, 'Seasonal / Limited-time artwork');
      expect(seasonalSwitch, findsOneWidget);

      // Tap switch to open date range picker
      await tester.tap(seasonalSwitch);
      await tester.pumpAndSettle();

      // Date range picker dialog is displayed
      expect(find.byType(DateRangePickerDialog), findsOneWidget);

      // Tap Save button in DateRangePicker
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Active:'), findsOneWidget);

      // Publish and verify dates propagate
      final publishBtn = find.widgetWithText(FilledButton, 'Publish to Pixely');
      await tester.tap(publishBtn);
      await tester.pumpAndSettle();

      expect(fakeCatalog.published.length, equals(1));
      expect(fakeCatalog.published.first.art.availableFrom, isNotNull);
      expect(fakeCatalog.published.first.art.availableUntil, isNotNull);
    });
  });
}
