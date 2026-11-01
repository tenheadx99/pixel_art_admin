import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:pixel_art_admin/screens/manual_background_remover_screen.dart';

Uint8List _makeTestImageWithBackground() {
  // 32x32 image with white border and blue subject in center
  final image = img.Image(width: 32, height: 32);
  img.fill(image, color: img.ColorRgb8(255, 255, 255)); // white background

  // Draw blue box in middle (8..24)
  for (var y = 8; y < 24; y++) {
    for (var x = 8; x < 24; x++) {
      image.setPixelRgba(x, y, 30, 100, 200, 255);
    }
  }

  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  group('Manual Background Remover Tests', () {
    testWidgets('1. Screen renders canvas, suggested swatches, tolerance slider and modes',
        (tester) async {
      final testBytes = _makeTestImageWithBackground();

      await tester.pumpWidget(
        MaterialApp(
          home: ManualBackgroundRemoverScreen(
            imageBytes: testBytes,
            imageName: 'test_sprite.png',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Check header and image name
      expect(find.text('Manual Background Remover'), findsOneWidget);
      expect(find.text('test_sprite.png'), findsOneWidget);

      // Check modes
      expect(find.text('Edge Inward (Flood Fill)'), findsOneWidget);
      expect(find.text('Entire Image (Global)'), findsOneWidget);
      expect(find.text('Eraser Brush'), findsOneWidget);

      // Check tolerance
      expect(find.text('Tolerance'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);

      // Check buttons
      expect(find.widgetWithText(FilledButton, 'Apply'), findsOneWidget);
      expect(find.byTooltip('Undo'), findsOneWidget);
      expect(find.byTooltip('Reset to Original'), findsOneWidget);
    });

    testWidgets('2. Switching to Eraser Brush mode updates controls to brush radius',
        (tester) async {
      final testBytes = _makeTestImageWithBackground();

      await tester.pumpWidget(
        MaterialApp(
          home: ManualBackgroundRemoverScreen(
            imageBytes: testBytes,
            imageName: 'test_sprite.png',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch mode to Eraser Brush
      await tester.tap(find.text('Eraser Brush'));
      await tester.pumpAndSettle();

      // Eraser Brush Radius slider should now be visible
      expect(find.text('Eraser Brush Radius'), findsOneWidget);
      expect(find.text('Drag finger to erase background'), findsOneWidget);
    });

    testWidgets('3. Tapping Apply returns processed image bytes with transparency',
        (tester) async {
      final testBytes = _makeTestImageWithBackground();
      Uint8List? returnedBytes;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                returnedBytes = await Navigator.of(context).push<Uint8List>(
                  MaterialPageRoute(
                    builder: (_) => ManualBackgroundRemoverScreen(
                      imageBytes: testBytes,
                      imageName: 'test_sprite.png',
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      // Open screen
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Tap Apply
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await tester.pumpAndSettle();

      // Verify result was returned
      expect(returnedBytes, isNotNull);
      final decodedResult = img.decodeImage(returnedBytes!);
      expect(decodedResult, isNotNull);

      // Corner pixel (0, 0) was white background, so it should now be stripped/transparent
      final cornerPixel = decodedResult!.getPixel(0, 0);
      expect(cornerPixel.a, lessThan(128));

      // Center pixel (16, 16) was blue subject, so it should remain opaque
      final centerPixel = decodedResult.getPixel(16, 16);
      expect(centerPixel.a, greaterThanOrEqualTo(128));
      expect(centerPixel.b, greaterThan(150));
    });
  });
}

