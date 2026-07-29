import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';

import 'package:flutter/rendering.dart';
import 'package:pixel_art_admin/core/flavors.dart';
import 'package:pixel_art_admin/screens/artwork_creator_screen.dart';
import 'package:pixel_art_admin/state/admin_state.dart';
import 'package:pixel_art_admin/widgets/art_preview.dart';

class _FakeFilePicker extends FilePickerPlatform
    with MockPlatformInterfaceMixin {
  _FakeFilePicker(this.bytes);

  final Uint8List bytes;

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
      PlatformFile(name: 'red.png', size: bytes.length, bytes: bytes),
    ]);
  }
}

Future<void> _pumpCreatorAndPick(WidgetTester tester, Flavor flavor) async {
  tester.view.physicalSize = const Size(1600, 1100);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final src = img.Image(width: 20, height: 20);
  img.fill(src, color: img.ColorRgb8(200, 30, 40));
  FilePickerPlatform.instance =
      _FakeFilePicker(Uint8List.fromList(img.encodePng(src)));

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AdminState()..flavor = flavor),
      ],
      child: const MaterialApp(
        home: Scaffold(body: ArtworkCreatorScreen()),
      ),
    ),
  );

  expect(find.text('Preview appears here'), findsOneWidget);

  await tester.tap(find.textContaining('Choose images'));
  await tester.pump(); // picker future resolves, queue populated
  await tester.pump(Duration.zero); // immediate debounce timer fires
  await tester.pump(const Duration(milliseconds: 30)); // pre-convert delay
  await tester.pump(); // preview setState

  expect(find.text('Preview appears here'), findsNothing);
  expect(find.byType(ArtPreview), findsOneWidget);
}

/// Rasterizes the preview area and counts pixels close to the converted red.
Future<int> _countArtworkPixels(WidgetTester tester) async {
  var colored = 0;
  await tester.runAsync(() async {
    final boundary = tester.renderObject(find.descendant(
      of: find.byType(ArtPreview),
      matching: find.byType(RepaintBoundary),
    )) as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final data = await image.toByteData();
    final bytes = data!.buffer.asUint8List();
    for (var i = 0; i < bytes.length; i += 4) {
      if (bytes[i] > 130 && bytes[i + 1] < 110 && bytes[i + 2] < 110) {
        colored++;
      }
    }
  });
  return colored;
}

void main() {
  testWidgets('flat flavor: picked image shows painted preview',
      (tester) async {
    await _pumpCreatorAndPick(tester, kFlavors.first);
    final colored = await _countArtworkPixels(tester);
    expect(colored, greaterThan(0), reason: 'flat preview painted no pixels');
  });

  testWidgets('gem flavor: picked image shows painted preview',
      (tester) async {
    await _pumpCreatorAndPick(tester, flavorById('diamond'));
    final colored = await _countArtworkPixels(tester);
    expect(colored, greaterThan(0), reason: 'gem preview painted no pixels');
  });
}
