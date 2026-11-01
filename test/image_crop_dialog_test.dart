import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_admin/widgets/image_crop_dialog.dart';

void main() {
  final testPngBytes = Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]);

  testWidgets('ImageCropDialog renders without overflow on narrow mobile screen (360x640)',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                ImageCropDialog.show(
                  context,
                  bytes: testPngBytes,
                );
              },
              child: const Text('Open Crop Dialog'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Crop Dialog'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Crop Source Image'), findsOneWidget);
    expect(find.text('Aspect:'), findsOneWidget);
    expect(find.text('1:1'), findsOneWidget);
    expect(find.text('Free'), findsOneWidget);
    expect(find.text('Use Full'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('ImageCropDialog renders without overflow on short landscape screen (640x360)',
      (tester) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                ImageCropDialog.show(
                  context,
                  bytes: testPngBytes,
                );
              },
              child: const Text('Open Landscape Dialog'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Landscape Dialog'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Crop Source Image'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ImageCropDialog with initial crop renders and shows Apply Crop button',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    Rect? resultCrop;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                resultCrop = await ImageCropDialog.show(
                  context,
                  bytes: testPngBytes,
                  initialCrop: const Rect.fromLTWH(0.1, 0.1, 0.8, 0.8),
                );
              },
              child: const Text('Open Precropped'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Precropped'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Apply Crop'), findsOneWidget);

    // Tap Apply Crop
    await tester.tap(find.text('Apply Crop'));
    await tester.pumpAndSettle();

    expect(resultCrop, isNotNull);
    expect(resultCrop!.left, closeTo(0.1, 0.01));
    expect(resultCrop!.width, closeTo(0.8, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ImageCropDialog aspect ratio switching and reset work seamlessly',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                ImageCropDialog.show(
                  context,
                  bytes: testPngBytes,
                  initialAspect: '1:1',
                );
              },
              child: const Text('Open Dialog'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Dialog'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Tap '3:4' aspect chip
    await tester.tap(find.text('3:4'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Tap 'Reset' button
    await tester.tap(find.text('Reset'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Use Full'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
