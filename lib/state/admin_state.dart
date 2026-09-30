import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/flavors.dart';

/// Session-wide UI state: which flavor every screen is editing and theme mode.
class AdminState extends ChangeNotifier {
  static const String _flavorKey = 'selected_flavor_id';
  static const String _themeModeKey = 'selected_theme_mode';

  SharedPreferences? _prefs;
  Flavor _flavor = kFlavors.first;
  ThemeMode _themeMode = ThemeMode.system;

  AdminState({SharedPreferences? prefs}) : _prefs = prefs {
    if (_prefs != null) {
      _initFromPrefs();
    } else {
      _loadPrefs();
    }
  }

  void _initFromPrefs() {
    final savedFlavorId = _prefs?.getString(_flavorKey);
    if (savedFlavorId != null) {
      _flavor = flavorById(savedFlavorId);
    }
    final savedTheme = _prefs?.getString(_themeModeKey);
    if (savedTheme != null) {
      _themeMode = ThemeMode.values.firstWhere(
        (m) => m.name == savedTheme,
        orElse: () => ThemeMode.system,
      );
    }
  }

  Future<void> _loadPrefs() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _initFromPrefs();
      notifyListeners();
    } catch (_) {
      // SharedPreferences unavailable or error; retain defaults.
    }
  }

  Flavor get flavor => _flavor;

  set flavor(Flavor value) {
    if (value.id == _flavor.id) return;
    _flavor = value;
    _saveFlavor(value.id);
    notifyListeners();
  }

  void _saveFlavor(String flavorId) {
    if (_prefs != null) {
      _prefs!.setString(_flavorKey, flavorId);
    } else {
      SharedPreferences.getInstance().then((p) {
        _prefs = p;
        p.setString(_flavorKey, flavorId);
      }).catchError((_) {});
    }
  }

  ThemeMode get themeMode => _themeMode;

  set themeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _saveThemeMode(mode.name);
    notifyListeners();
  }

  void _saveThemeMode(String modeName) {
    if (_prefs != null) {
      _prefs!.setString(_themeModeKey, modeName);
    } else {
      SharedPreferences.getInstance().then((p) {
        _prefs = p;
        p.setString(_themeModeKey, modeName);
      }).catchError((_) {});
    }
  }
}
