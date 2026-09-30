import 'package:flutter/material.dart';

import '../core/flavors.dart';

/// Session-wide UI state: which flavor every screen is editing and theme mode.
class AdminState extends ChangeNotifier {
  Flavor _flavor = kFlavors.first;
  ThemeMode _themeMode = ThemeMode.system;

  Flavor get flavor => _flavor;

  set flavor(Flavor value) {
    if (value.id == _flavor.id) return;
    _flavor = value;
    notifyListeners();
  }

  ThemeMode get themeMode => _themeMode;

  set themeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
  }
}
