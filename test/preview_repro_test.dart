import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pixel_art_admin/services/converter_service.dart';
import 'package:pixel_art_admin/widgets/art_preview.dart';

Uint8List _redPng() {
  final src = img.Image(width: 16, height: 16);
  img.fill(src, color: img.ColorRgb8(200, 30, 40));
  return Uint8List.fromList(img.encodePng(src));
}

void main() {
  test('converter produces a filled grid and palette', () {
    final art = ConverterService().convert(
      bytes: _redPng(),
      id: 'preview',
      name: 'test',
      gridWidth: 16,
      gridHeight: 16,
      maxColors: 8,
    );
    expect(art.fillableCells, greaterThan(0));
    expect(art.colorMap, isNotEmpty);
  });

  testWidgets('ArtPreview rasterizes non-backdrop pixels', (tester) async {
    final art = ConverterService().convert(
      bytes: _redPng(),
      id: 'preview',
      name: 'test',
      gridWidth: 16,
      gridHeight: 16,
      maxColors: 8,
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: ArtPreview(art: art, size: 96),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = await image.toByteData();
      final bytes = data!.buffer.asUint8List();
      var colored = 0;
      for (var i = 0; i < bytes.length; i += 4) {
        final r = bytes[i], g = bytes[i + 1], b = bytes[i + 2];
        // Anything close to the converted red counts as artwork paint.
        if (r > 150 && g < 100 && b < 100) colored++;
      }
      expect(colored, greaterThan(0),
          reason: 'preview painted no artwork pixels');
    });
  });
}
