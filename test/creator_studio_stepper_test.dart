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

class _MockFilePicker extends FilePickerPlatform with MockPlatformInterfaceMixin {
  final List<PlatformFile> files;

  _MockFilePicker(this.files);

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

class _MockCatalogService implements CatalogService {
  final List<RemoteArtwork> published = [];

  @override
  Future<void> publishArtworks(String flavorId, List<RemoteArtwork> artworks) async {
    published.addAll(artworks);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Uint8List _makeTestBytes() {
  final src = img.Image(width: 32, height: 32);
  img.fill(src, color: img.ColorRgb8(60, 120, 200));
  return Uint8List.fromList(img.encodePng(src));
}

void main() {
  group('Artwork Creator Guided Stepper Workflow Tests', () {
    testWidgets('Desktop stepper guides user sequentially through Step 1 -> 2 -> 3',
        (tester) async {
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final files = [
        PlatformFile(name: 'step_flow.png', size: 100, bytes: _makeTestBytes()),
      ];
      FilePickerPlatform.instance = _MockFilePicker(files);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AdminState()..flavor = kFlavors.first),
            Provider<CatalogService>.value(value: _MockCatalogService()),
          ],
          child: const MaterialApp(
            home: Scaffold(body: ArtworkCreatorScreen()),
          ),
        ),
      );

      // Verify Stepper Header is rendered
      expect(find.text('Source'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Publish'), findsOneWidget);
      expect(find.text('View All'), findsOneWidget);

      // Step 1: Initially on Source & Crop
      expect(find.text('No images yet'), findsOneWidget);
      expect(find.text('Conversion settings'), findsNothing);
      expect(find.text('Catalog details & publish'), findsNothing);

      // Pick an image
      await tester.tap(find.textContaining('Choose images').first);
      await tester.pump();
      await tester.pump(Duration.zero);
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pumpAndSettle();

      // Next button in Step 1 footer is active
      final nextToStep2 = find.text('Next: Tune Settings ➔');
      await tester.ensureVisible(nextToStep2);
      await tester.tap(nextToStep2);
      await tester.pumpAndSettle();

      // Step 2: Now on Conversion Tuning
      expect(find.text('Conversion settings'), findsOneWidget);
      expect(find.text('Catalog details & publish'), findsNothing);
      expect(find.text('⬅ Back to Source'), findsOneWidget);
      final nextToStep3 = find.text('Next: Catalog & Publish ➔');
      expect(nextToStep3, findsOneWidget);

      // Advance to Step 3
      await tester.scrollUntilVisible(nextToStep3, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(nextToStep3);
      await tester.pumpAndSettle();

      // Step 3: Now on Catalog Details & Publish
      expect(find.text('Catalog details & publish'), findsOneWidget);
      expect(find.text('Conversion settings'), findsNothing);
      expect(find.text('⬅ Back to Settings'), findsOneWidget);

      // Step jump: Tap 'Settings' pill in top stepper directly
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Conversion settings'), findsOneWidget);

      // Mode switch: Tap 'View All'
      await tester.tap(find.text('View All'));
      await tester.pumpAndSettle();
      expect(find.text('Guided Mode'), findsOneWidget);
      expect(find.text('Conversion settings'), findsOneWidget);
      expect(find.text('Catalog details & publish'), findsOneWidget);

      // Switch back to 'Guided Mode'
      await tester.tap(find.text('Guided Mode'));
      await tester.pumpAndSettle();
      expect(find.text('View All'), findsOneWidget);
    });

    testWidgets('Mobile workflow provides step advance buttons in each tab',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final files = [
        PlatformFile(name: 'mobile_flow.png', size: 100, bytes: _makeTestBytes()),
      ];
      FilePickerPlatform.instance = _MockFilePicker(files);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AdminState()..flavor = kFlavors.first),
            Provider<CatalogService>.value(value: _MockCatalogService()),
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

      // In Tab 0: Next button is visible after scrolling down
      final nextBtn = find.text('Next: Tune Settings ➔');
      await tester.scrollUntilVisible(nextBtn, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();

      // Now on Settings Tab
      expect(find.text('Conversion settings'), findsOneWidget);
      expect(find.text('⬅ Back to Art'), findsOneWidget);
      final nextPubBtn = find.text('Next: Catalog & Publish ➔');
      await tester.scrollUntilVisible(nextPubBtn, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(nextPubBtn);
      await tester.pumpAndSettle();

      // Now on Publish Tab
      expect(find.text('Catalog details & publish'), findsOneWidget);
      expect(find.text('⬅ Back to Settings'), findsOneWidget);

      // Verify navigating back to Settings tab via in-page back button
      final backToSettingsBtn = find.text('⬅ Back to Settings');
      await tester.scrollUntilVisible(backToSettingsBtn, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(backToSettingsBtn);
      await tester.pumpAndSettle();
      expect(find.text('Conversion settings'), findsOneWidget);

      // Verify navigating forward using sticky bottom bar without scrolling
      final bottomBarNextToPublish = find.widgetWithText(FilledButton, 'Next: Publish ➔');
      expect(bottomBarNextToPublish, findsOneWidget);
      await tester.tap(bottomBarNextToPublish);
      await tester.pumpAndSettle();
      expect(find.text('Catalog details & publish'), findsOneWidget);

      // Verify navigating back using sticky bottom bar Back button
      final bottomBarBack = find.widgetWithText(OutlinedButton, 'Back');
      expect(bottomBarBack, findsOneWidget);
      await tester.tap(bottomBarBack);
      await tester.pumpAndSettle();
      expect(find.text('Conversion settings'), findsOneWidget);
    });
  });
}
