import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:pixel_art_admin/core/schema/category_item.dart';
import 'package:pixel_art_admin/services/category_service.dart';
import 'package:pixel_art_admin/widgets/category_dropdown_field.dart';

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeCategoryService fakeCatService;
  late TextEditingController controller;

  setUp(() {
    fakeCatService = _FakeCategoryService();
    controller = TextEditingController(text: 'General');
  });

  tearDown(() {
    controller.dispose();
  });

  Widget buildWidget({String label = 'Category (whole batch)', ValueChanged<String>? onChanged}) {
    return MultiProvider(
      providers: [
        Provider<CategoryService>.value(value: fakeCatService),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: CategoryDropdownField(
            controller: controller,
            labelText: label,
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }

  group('CategoryDropdownField', () {
    testWidgets('renders TextField with labelText and initial emoji', (tester) async {
      await tester.pumpWidget(buildWidget());
      fakeCatService.emit([
        const CategoryItem(id: 'general', name: 'General', iconEmoji: '🎨'),
        const CategoryItem(id: 'animals', name: 'Animals', iconEmoji: '🐾'),
      ]);
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextField, 'Category (whole batch)'), findsOneWidget);
      expect(find.text('🎨'), findsOneWidget);
    });

    testWidgets('typing text updates controller and resolves matching emoji', (tester) async {
      String? changedVal;
      await tester.pumpWidget(buildWidget(onChanged: (v) => changedVal = v));
      fakeCatService.emit([
        const CategoryItem(id: 'animals', name: 'Animals', iconEmoji: '🐾'),
      ]);
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Category (whole batch)'), 'Animals');
      await tester.pumpAndSettle();

      expect(controller.text, 'Animals');
      expect(changedVal, 'Animals');
      expect(find.text('🐾'), findsOneWidget);
    });

    testWidgets('selecting from dropdown updates text and emoji', (tester) async {
      String? changedVal;
      await tester.pumpWidget(buildWidget(onChanged: (v) => changedVal = v));
      fakeCatService.emit([
        const CategoryItem(id: 'general', name: 'General', iconEmoji: '🎨'),
        const CategoryItem(id: 'food', name: 'Food & Sweets', iconEmoji: '🍕'),
      ]);
      await tester.pumpAndSettle();

      // Tap dropdown button
      final dropdownBtn = find.byType(PopupMenuButton<String>);
      expect(dropdownBtn, findsOneWidget);
      await tester.tap(dropdownBtn);
      await tester.pumpAndSettle();

      // Expect to see Food & Sweets in menu
      expect(find.text('Food & Sweets'), findsOneWidget);
      await tester.tap(find.text('Food & Sweets'));
      await tester.pumpAndSettle();

      expect(controller.text, 'Food & Sweets');
      expect(changedVal, 'Food & Sweets');
      expect(find.text('🍕'), findsOneWidget);
    });
  });
}

