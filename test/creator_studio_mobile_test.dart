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

class _FakeFilePicker extends FilePickerPlatform
    with MockPlatformInterfaceMixin {
  final List<PlatformFile> files;

  _FakeFilePicker(Uint8List bytes, {String name = 'mobile_test_image.png'})
      : files = [
          PlatformFile(name: name, size: bytes.length, bytes: bytes),
        ];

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

class _FakeCatalogService implements CatalogService {
  final List<RemoteArtwork> published = [];

  @override
  Future<void> publishArtworks(
      String flavorId, List<RemoteArtwork> artworks) async {
    published.addAll(artworks);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Uint8List _makeTestImage() {
  final src = img.Image(width: 32, height: 32);
  img.fill(src, color: img.ColorRgb8(50, 150, 220));
  return Uint8List.fromList(img.encodePng(src));
}

Future<_FakeCatalogService> _pumpMobileCreator(
  WidgetTester tester, {
  bool pickImage = true,
  Size physicalSize = const Size(390, 844),
}) async {
  tester.view.physicalSize = physicalSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.resetPhysicalSize());

  final fakeCatalog = _FakeCatalogService();
  FilePickerPlatform.instance = _FakeFilePicker(_makeTestImage());

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => AdminState()..flavor = kFlavors.first,
        ),
        Provider<CatalogService>.value(value: fakeCatalog),
      ],
      child: const MaterialApp(
        home: Scaffold(body: ArtworkCreatorScreen()),
      ),
    ),
  );

  if (pickImage) {
    await tester.tap(find.textContaining('Choose images').first);
    await tester.pump();
    await tester.pump(Duration.zero);
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pumpAndSettle();
  } else {
    await tester.pumpAndSettle();
  }

  return fakeCatalog;
}

void main() {
  group('Creator Studio Mobile UI & UX Tests', () {
    testWidgets('1. Mobile empty state displays clean feature onboarding card',
        (tester) async {
      await _pumpMobileCreator(tester, pickImage: false);

      // Verify clean empty state
      expect(find.text('No images yet'), findsOneWidget);
      expect(find.text('Creator Studio Features'), findsOneWidget);
      expect(find.textContaining('Choose images'), findsOneWidget);

      // Verify that full conversion sliders are hidden in empty state on mobile
      expect(find.text('Conversion settings'), findsNothing);
      expect(find.text('Catalog details & publish'), findsNothing);
    });

    testWidgets('2. Mobile layout presents 3-tab workflow when images loaded',
        (tester) async {
      await _pumpMobileCreator(tester, pickImage: true);

      // 3 tab segments visible
      expect(find.text('Art'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Publish'), findsOneWidget);

      // Tab 0 (Art & Palette) active by default:
      // Shows preview, playability audit, and palette studio
      expect(find.text('Live preview'), findsOneWidget);
      expect(find.text('Playability & Quality Audit'), findsOneWidget);
      expect(find.textContaining('Palette ('), findsOneWidget);

      // Sticky mobile publish bar at bottom
      expect(find.textContaining('Publish to Pixely'), findsOneWidget);
    });

    testWidgets('3. Mobile tab switching: Settings tab reveals mini-preview and conversion controls',
        (tester) async {
      await _pumpMobileCreator(tester, pickImage: true);

      // Tap Settings tab
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      // Mini live result preview appears
      expect(find.text('Live Result'), findsOneWidget);
      expect(find.text('View Art & Palette'), findsOneWidget);

      // Full conversion settings available
      expect(find.text('Conversion settings'), findsOneWidget);
      expect(find.text('Remove background'), findsOneWidget);
      expect(find.text('Color grading preset'), findsOneWidget);

      // Tapping "View Art & Palette" in mini-preview jumps back to tab 0
      await tester.tap(find.text('View Art & Palette'));
      await tester.pumpAndSettle();

      expect(find.text('Playability & Quality Audit'), findsOneWidget);
    });

    testWidgets('4. Mobile tab switching: Publish tab reveals metadata and export options',
        (tester) async {
      await _pumpMobileCreator(tester, pickImage: true);

      // Tap Publish tab
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();

      // Catalog details visible
      expect(find.text('Catalog details & publish'), findsOneWidget);
      expect(find.text('Premium artwork'), findsOneWidget);
      expect(find.text('Seasonal / Limited-time artwork'), findsOneWidget);
    });

    testWidgets('5. Narrow screen (360x780) renders without overflow errors',
        (tester) async {
      await _pumpMobileCreator(
        tester,
        pickImage: true,
        physicalSize: const Size(360, 780),
      );

      // Palette toolbar and audit card should render with zero overflow
      expect(tester.takeException(), isNull);

      // Tap Settings
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Tap Publish
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
