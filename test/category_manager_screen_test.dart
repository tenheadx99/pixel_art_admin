import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pixel_art_admin/core/models/pixel_art.dart';
import 'package:pixel_art_admin/core/schema/category_item.dart';
import 'package:pixel_art_admin/screens/category_manager_screen.dart';
import 'package:pixel_art_admin/services/catalog_service.dart';
import 'package:pixel_art_admin/services/category_service.dart';
import 'package:pixel_art_admin/state/admin_state.dart';

class _FakeCategoryService implements CategoryService {
  final StreamController<List<CategoryItem>> _ctrl =
      StreamController<List<CategoryItem>>.broadcast();

  List<CategoryItem> items = [];

  void emit(List<CategoryItem> newItems) {
    items = List.from(newItems);
    _ctrl.add(items);
  }

  @override
  Stream<List<CategoryItem>> watchCategories(String flavorId) {
    return _ctrl.stream;
  }

  @override
  Future<List<CategoryItem>> getCategories(String flavorId) async => items;

  @override
  Future<void> saveCategory(String flavorId, CategoryItem category) async {
    final idx = items.indexWhere((c) => c.id == category.id);
    if (idx >= 0) {
      items[idx] = category;
    } else {
      items.add(category);
    }
    _ctrl.add(items);
  }

  @override
  Future<void> reorderCategories(
    String flavorId,
    List<CategoryItem> categories,
  ) async {
    items = List.from(categories);
    _ctrl.add(items);
  }

  @override
  Future<void> deleteCategory(String flavorId, String categoryId) async {
    items.removeWhere((c) => c.id == categoryId);
    _ctrl.add(items);
  }

  @override
  Future<int> renameCategoryInArtworks(
    String flavorId, {
    required String oldName,
    required String newName,
  }) async {
    return 3;
  }

  @override
  Future<int> seedInitialCategoriesFromCatalog(
    String flavorId,
    List<CatalogEntry> entries,
  ) async {
    final distinct = {for (final e in entries) e.category};
    items = [
      for (final name in distinct)
        CategoryItem(
          id: CategoryItem.slugify(name),
          name: name,
          iconEmoji: CategoryItem.suggestEmoji(name),
        )
    ];
    _ctrl.add(items);
    return items.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCatalogService implements CatalogService {
  List<CatalogEntry> entries = [];

  @override
  Future<List<CatalogEntry>> loadCatalog(
    String flavorId, {
    bool forceRefresh = false,
  }) async {
    return entries;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeCategoryService fakeCatService;
  late _FakeCatalogService fakeCatalogService;
  late AdminState adminState;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    adminState = AdminState(prefs: prefs);
    fakeCatService = _FakeCategoryService();
    fakeCatalogService = _FakeCatalogService();
  });

  Widget buildTestWidget() {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AdminState>.value(value: adminState),
        Provider<CategoryService>.value(value: fakeCatService),
        Provider<CatalogService>.value(value: fakeCatalogService),
      ],
      child: const MaterialApp(
        home: CategoryManagerScreen(),
      ),
    );
  }

  group('CategoryManagerScreen Widget Tests', () {
    testWidgets('renders empty state when no categories exist', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      fakeCatService.emit([]);
      await tester.pumpAndSettle();

      expect(find.text('Artwork Categories'), findsOneWidget);
      expect(find.text('No Categories Registered Yet'), findsOneWidget);
      expect(find.text('Auto-Seed From Catalog'), findsOneWidget);
    });

    testWidgets('displays list of categories with artwork counts', (tester) async {
      fakeCatalogService.entries = [
        CatalogEntry(
          art: PixelArt(
            id: '1',
            name: 'Dog',
            category: 'Animals',
            gridWidth: 1,
            gridHeight: 1,
            grid: const [
              [1]
            ],
            colorMap: const {1: Color(0xFF000000)},
          ),
          isBundled: true,
        ),
        CatalogEntry(
          art: PixelArt(
            id: '2',
            name: 'Cat',
            category: 'Animals',
            gridWidth: 1,
            gridHeight: 1,
            grid: const [
              [1]
            ],
            colorMap: const {1: Color(0xFF000000)},
          ),
          isBundled: true,
        ),
        CatalogEntry(
          art: PixelArt(
            id: '3',
            name: 'Pizza',
            category: 'Food',
            gridWidth: 1,
            gridHeight: 1,
            grid: const [
              [1]
            ],
            colorMap: const {1: Color(0xFF000000)},
          ),
          isBundled: true,
        ),
      ];

      await tester.pumpWidget(buildTestWidget());

      fakeCatService.emit([
        const CategoryItem(id: 'animals', name: 'Animals', iconEmoji: '🐾', sortOrder: 0),
        const CategoryItem(id: 'food', name: 'Food', iconEmoji: '🍕', sortOrder: 10),
      ]);

      await tester.pumpAndSettle();

      expect(find.text('Animals'), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('2 arts'), findsOneWidget);
      expect(find.text('1 art'), findsOneWidget);
      expect(find.text('🐾'), findsOneWidget);
      expect(find.text('🍕'), findsOneWidget);
    });

    testWidgets('search filters category list', (tester) async {
      await tester.pumpWidget(buildTestWidget());

      fakeCatService.emit([
        const CategoryItem(id: 'animals', name: 'Animals', iconEmoji: '🐾'),
        const CategoryItem(id: 'food', name: 'Food', iconEmoji: '🍕'),
        const CategoryItem(id: 'nature', name: 'Nature', iconEmoji: '🌿'),
      ]);

      await tester.pumpAndSettle();

      expect(find.text('Animals'), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Nature'), findsOneWidget);

      // Type "nat" in search
      await tester.enterText(find.byType(TextField).first, 'nat');
      await tester.pumpAndSettle();

      expect(find.text('Animals'), findsNothing);
      expect(find.text('Food'), findsNothing);
      expect(find.text('Nature'), findsOneWidget);
    });

    testWidgets('opens Add Category dialog', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      fakeCatService.emit([]);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Category'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Category Name'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
    });
  });
}
