import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_admin/core/schema/category_item.dart';

void main() {
  group('CategoryItem', () {
    test('slugify derives clean alphanumeric slugs', () {
      expect(CategoryItem.slugify('Animals'), 'animals');
      expect(CategoryItem.slugify('Food & Drinks'), 'food_and_drinks');
      expect(CategoryItem.slugify('  Pattern / Mandala! '), 'pattern_mandala');
      expect(CategoryItem.slugify(''), 'general');
      expect(CategoryItem.slugify('   '), 'general');
      expect(CategoryItem.slugify('Sci-Fi & Space'), 'sci_fi_and_space');
    });

    test('suggestEmoji provides matching visual heuristics', () {
      expect(CategoryItem.suggestEmoji('Animals'), '🐾');
      expect(CategoryItem.suggestEmoji('My Cute Cat'), '🐾');
      expect(CategoryItem.suggestEmoji('Food'), '🍕');
      expect(CategoryItem.suggestEmoji('Delicious Pizza'), '🍕');
      expect(CategoryItem.suggestEmoji('Nature Flowers'), '🌿');
      expect(CategoryItem.suggestEmoji('Mandala'), '🏵️');
      expect(CategoryItem.suggestEmoji('Magic Fantasy'), '🔮');
      expect(CategoryItem.suggestEmoji('Cars & Vehicles'), '🚗');
      expect(CategoryItem.suggestEmoji('Ocean Creatures'), '🐠');
      expect(CategoryItem.suggestEmoji('Galaxy Stars'), '🚀');
      expect(CategoryItem.suggestEmoji('Christmas Special'), '🎉');
      expect(CategoryItem.suggestEmoji('Abstract Shapes'), '🎨');
    });

    test('serialization roundtrip with fromMap and toMap', () {
      final now = DateTime(2026, 11, 4, 8, 30);
      final item = CategoryItem(
        id: 'food_and_drinks',
        name: 'Food & Drinks',
        iconEmoji: '🍕',
        sortOrder: 20,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );

      final map = item.toMap();
      expect(map['name'], 'Food & Drinks');
      expect(map['iconEmoji'], '🍕');
      expect(map['sortOrder'], 20);
      expect(map['isActive'], true);
      expect(map['createdAt'], now.millisecondsSinceEpoch);
      expect(map['updatedAt'], now.millisecondsSinceEpoch);

      final revived = CategoryItem.fromMap('food_and_drinks', map);
      expect(revived.id, 'food_and_drinks');
      expect(revived.name, 'Food & Drinks');
      expect(revived.iconEmoji, '🍕');
      expect(revived.sortOrder, 20);
      expect(revived.isActive, true);
      expect(revived.createdAt?.millisecondsSinceEpoch, now.millisecondsSinceEpoch);
    });

    test('fromMap provides sensible defaults for missing fields', () {
      final item = CategoryItem.fromMap('ocean', {
        'name': 'Ocean',
      });
      expect(item.id, 'ocean');
      expect(item.name, 'Ocean');
      expect(item.iconEmoji, '🐠'); // heuristic fallback
      expect(item.sortOrder, 0);
      expect(item.isActive, true);
    });

    test('copyWith updates specified fields', () {
      const original = CategoryItem(
        id: 'animals',
        name: 'Animals',
        iconEmoji: '🐾',
        sortOrder: 10,
      );

      final updated = original.copyWith(
        name: 'Fauna & Animals',
        sortOrder: 5,
        isActive: false,
      );

      expect(updated.id, 'animals');
      expect(updated.name, 'Fauna & Animals');
      expect(updated.iconEmoji, '🐾');
      expect(updated.sortOrder, 5);
      expect(updated.isActive, false);
      expect(original.name, 'Animals'); // immutability
    });
  });
}

