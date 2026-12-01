import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final themeModeProvider =
    NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

class ThemeModeController extends Notifier<ThemeMode> {
  int _revision = 0;
  Future<void> _writes = Future.value();
  @override
  ThemeMode build() {
    unawaited(_restore());
    return ThemeMode.system;
  }

  Future<void> _restore() async {
    final revision = _revision;
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString('appearance.mode');
      if (ref.mounted && revision == _revision) {
        state = value == 'dark'
            ? ThemeMode.dark
            : value == 'light'
                ? ThemeMode.light
                : ThemeMode.system;
      }
    } catch (_) {
      /* La apariencia sigue funcionando si el navegador no permite guardar. */
    }
  }

  Future<void> select(ThemeMode mode) {
    if (state == mode) return _writes;
    _revision++;
    state = mode;
    _writes = _writes.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('appearance.mode', mode.name);
      } catch (_) {/* No se guardan datos de la cuenta en esta preferencia. */}
    });
    return _writes;
  }
}
