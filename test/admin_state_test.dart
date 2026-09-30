import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixel_art_admin/core/flavors.dart';
import 'package:pixel_art_admin/state/admin_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AdminState persistence', () {
    test('initializes with default flavor when no prefs exist', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = AdminState(prefs: prefs);

      expect(state.flavor.id, equals(kFlavors.first.id));
      expect(state.themeMode, equals(ThemeMode.system));
    });

    test('initializes with saved flavor and themeMode from SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({
        'selected_flavor_id': 'anime',
        'selected_theme_mode': 'dark',
      });
      final prefs = await SharedPreferences.getInstance();
      final state = AdminState(prefs: prefs);

      expect(state.flavor.id, equals('anime'));
      expect(state.themeMode, equals(ThemeMode.dark));
    });

    test('saving flavor persists to SharedPreferences and notifies listeners', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = AdminState(prefs: prefs);

      var notified = false;
      state.addListener(() => notified = true);

      state.flavor = flavorById('stitch');

      expect(state.flavor.id, equals('stitch'));
      expect(prefs.getString('selected_flavor_id'), equals('stitch'));
      expect(notified, isTrue);
    });

    test('saving themeMode persists to SharedPreferences and notifies listeners', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = AdminState(prefs: prefs);

      var notified = false;
      state.addListener(() => notified = true);

      state.themeMode = ThemeMode.light;

      expect(state.themeMode, equals(ThemeMode.light));
      expect(prefs.getString('selected_theme_mode'), equals('light'));
      expect(notified, isTrue);
    });
  });
}
