import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/core/schema/artwork_override.dart';
import 'package:pixel_art_admin/services/catalog_service.dart';

void main() {
  PixelArt makeArt({String? tag, int? tagExpiresAt}) {
    return PixelArt(
      id: 'rmt_test_1',
      name: 'Test Art',
      gridWidth: 2,
      gridHeight: 2,
      grid: const [
        [1, 1],
        [1, 1],
      ],
      colorMap: const {1: Color(0xFFFF0000)},
      tag: tag,
      tagExpiresAt: tagExpiresAt,
    );
  }

  group('PixelArt tagExpiresAt', () {
    test('toJson and fromJson round-trip tagExpiresAt', () {
      final futureMs =
          DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch;
      final art = makeArt(tag: 'NEW', tagExpiresAt: futureMs);
      final json = art.toJson();

      expect(json['tag'], 'NEW');
      expect(json['tagExpiresAt'], futureMs);

      final parsed = PixelArt.fromJson(json);
      expect(parsed.tag, 'NEW');
      expect(parsed.tagExpiresAt, futureMs);
      expect(parsed.activeTag, 'NEW');
    });

    test('activeTag returns null when expired and returns tag when null or future', () {
      final pastMs =
          DateTime.now().subtract(const Duration(minutes: 1)).millisecondsSinceEpoch;
      final futureMs =
          DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch;

      expect(makeArt(tag: 'NEW', tagExpiresAt: pastMs).activeTag, isNull);
      expect(makeArt(tag: 'NEW', tagExpiresAt: futureMs).activeTag, 'NEW');
      expect(makeArt(tag: 'HOT', tagExpiresAt: null).activeTag, 'HOT');
      expect(makeArt(tag: null, tagExpiresAt: futureMs).activeTag, isNull);
    });
  });

  group('ArtworkOverride tagExpiresAt', () {
    test('toMap and fromMap round-trip tagExpiresAt', () {
      final futureMs =
          DateTime.now().add(const Duration(days: 14)).millisecondsSinceEpoch;
      final o = ArtworkOverride(
        artId: 'art_1',
        tag: 'NEW',
        tagExpiresAt: futureMs,
      );
      expect(o.isEmpty, isFalse);

      final map = o.toMap();
      expect(map['tag'], 'NEW');
      expect(map['tagExpiresAt'], futureMs);

      final parsed = ArtworkOverride.fromMap('art_1', map);
      expect(parsed.tag, 'NEW');
      expect(parsed.tagExpiresAt, futureMs);
    });

    test('CatalogEntry activeTag respects override expiration', () {
      final pastMs =
          DateTime.now().subtract(const Duration(hours: 1)).millisecondsSinceEpoch;
      final bundled = CatalogEntry(
        art: makeArt(),
        isBundled: true,
        override: ArtworkOverride(
          artId: 'rmt_test_1',
          tag: 'NEW',
          tagExpiresAt: pastMs,
        ),
      );
      expect(bundled.tag, 'NEW');
      expect(bundled.activeTag, isNull);
    });
  });
}
