import 'package:flutter/material.dart';

/// Colores semánticos; cada vista depende del Theme de su propio contexto.
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette(bool dark) : progress = dark ? 1 : 0;
  const AppPalette._(this.progress);
  final double progress;
  bool get dark => progress >= 0.5;
  Color _color(int light, int dark) =>
      Color.lerp(Color(light), Color(dark), progress)!;
  @override
  AppPalette copyWith({double? progress}) =>
      AppPalette._(progress ?? this.progress);
  @override
  AppPalette lerp(covariant AppPalette? other, double t) => other == null
      ? this
      : AppPalette._(progress + (other.progress - progress) * t);

  Color get background => _color(0xFFEDF1F7, 0xFF0F172A);
  Color get surface => _color(0xFFFFFFFF, 0xFF1A263B);
  Color get card => surface;
  Color get textPrimary => _color(0xFF1A1F36, 0xFFEDF2FA);
  Color get textSecondary => _color(0xFF5A6478, 0xFFBDCADC);

  /// Relleno de campos y bloques hundidos dentro de tarjetas.
  Color get inset => _color(0xFFF1F4FA, 0xFF16223A);

  /// Sombra suave de tarjetas (azulada en claro, negra en oscuro).
  Color get shadow => _color(0x388FA3C8, 0x66000000);
  Color get textHint => _color(0xFF68758A, 0xFFA7B7CF);
  Color get border => _color(0xFFE2E8F0, 0xFF3A4961);
  Color get primary50 => _color(0xFFEBF0FE, 0xFF233858);
  Color get primary100 => _color(0xFFBDD0FA, 0xFF435F8F);
  Color get primaryInk => _color(0xFF2A55C4, 0xFFA8C3FF);
  Color get secondary50 => _color(0xFFEEF4FD, 0xFF21334B);
  Color get sidebarBg => surface;
  Color get sidebarActiveBg => primary50;
  Color get sidebarText => textSecondary;
  Color get sidebarActiveText => primaryInk;
}

extension AppPaletteContext on BuildContext {
  AppPalette get colors =>
      Theme.of(this).extension<AppPalette>() ??
      AppPalette(Theme.of(this).brightness == Brightness.dark);
}
