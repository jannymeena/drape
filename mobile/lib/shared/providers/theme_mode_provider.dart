import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light / dark / follow the phone — the account's Profile → Theme setting
/// (`settings.theme`: `light` | `dark` | `auto`), applied app-wide.
///
/// Kept on the phone too, so the app opens in the right theme before the
/// network answers: [ThemeModeController.load] reads it at startup (call it
/// before `runApp`); the account's saved value then wins when the profile
/// loads ([ThemeModeController.apply]).
final themeModeProvider = StateNotifierProvider<ThemeModeController, ThemeMode>(
  (ref) => ThemeModeController(ThemeModeController._initial),
);

class ThemeModeController extends StateNotifier<ThemeMode> {
  ThemeModeController(super.mode);

  static const _key = 'app_theme_mode_v1';
  static ThemeMode _initial = ThemeMode.light;

  /// The last choice on this phone, for the first frame.
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _initial = fromWire(prefs.getString(_key));
  }

  /// `light` | `dark` | `auto` (anything else: light, the design default).
  static ThemeMode fromWire(String? value) => switch (value) {
    'dark' => ThemeMode.dark,
    'auto' => ThemeMode.system,
    _ => ThemeMode.light,
  };

  /// Applies [wire] (the setting's value) and keeps it for the next launch.
  void apply(String wire) {
    final mode = fromWire(wire);
    if (mode == state) return;
    state = mode;
    SharedPreferences.getInstance().then((p) => p.setString(_key, wire));
  }
}
