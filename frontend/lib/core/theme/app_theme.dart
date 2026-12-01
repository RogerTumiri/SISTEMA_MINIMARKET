import 'package:flutter/material.dart';
import 'app_palette.dart';
export 'app_palette.dart';

/// Paleta de colores oficial del sistema PredictStock
/// Diseño basado en imagen de referencia (estilo neumórfico claro)
class AppColors {
  AppColors._();

  // Primario (azul vibrante)
  static const Color primary = Color(0xFF3B6FF0);
  static const Color primary50 = Color(0xFFEBF0FE);
  static const Color primary100 = Color(0xFFBDD0FA);
  static const Color primary200 = Color(0xFF90AFF7);
  static const Color primary300 = Color(0xFF638DF4);
  static const Color primary700 = Color(0xFF2A55C4);
  static const Color primary900 = Color(0xFF1A3A8F);

  // Secundario
  static const Color secondary = Color(0xFF7AA3F0);
  static const Color secondary50 = Color(0xFFEEF4FD);

  // Acentos de íconos (dashboard KPIs)
  static const Color accent = Color(0xFF3B6FF0);
  static const Color accentDark = Color(0xFF2A55C4);
  static const Color accentOrange = Color(0xFFFF9A3C);
  static const Color accentPink = Color(0xFFFF5C8E);
  static const Color accentGreen = Color(0xFF2ED573);
  static const Color accentPurple = Color(0xFF9B59F5);

  // Fondo general (azul gris suave)
  static const Color background = Color(0xFFF5F7FB);

  // Sidebar (blanco como en la imagen de referencia)
  static const Color sidebarBg = Color(0xFFFFFFFF);
  static const Color sidebarActiveBg = Color(0xFFEEF1F8);
  static const Color sidebarText = Color(0xFF5A6478);
  static const Color sidebarActiveText = Color(0xFF3B6FF0);

  // Superficie / tarjetas
  static const Color surface = Color(0xFFFFFFFF);
  static const Color card = Color(0xFFFFFFFF);

  // Estado
  static const Color success = Color(0xFF2ED573);
  static const Color warning = Color(0xFFFF9A3C);
  static const Color error = Color(0xFFFF4757);
  static const Color info = Color(0xFF3B6FF0);

  // Neutrales
  static const Color textPrimary = Color(0xFF1A1F36);
  static const Color textSecondary = Color(0xFF5A6478);
  static const Color textHint = Color(0xFF68758A);
  static const Color border = Color(0xFFE2E8F0);

  // Stock states
  static const Color stockNormal = Color(0xFF2ED573);
  static const Color stockBajo = Color(0xFFFF9A3C);
  static const Color stockCritico = Color(0xFFFF4757);
  static const Color stockSinStock = Color(0xFFA0ADB8);
}

class AppTheme {
  AppTheme._();

  static final ThemeData theme = _build(Brightness.light);
  static final ThemeData darkTheme = _build(Brightness.dark);

  /// Ancho por debajo del cual se usa la variante compacta (celulares).
  static const double compactBreakpoint = 600;

  /// Variante para celular: botones de 40 px, campos y chips más bajos y
  /// títulos algo menores, iguales en todos los módulos. Conserva colores y
  /// formas del tema base.
  static ThemeData compact(ThemeData base) {
    const label = TextStyle(
        fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600);
    ButtonStyle tighten(ButtonStyle? style) =>
        (style ?? const ButtonStyle()).copyWith(
          minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
          padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 14, vertical: 9)),
          textStyle: const WidgetStatePropertyAll(label),
          iconSize: const WidgetStatePropertyAll(18),
          shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
    final text = base.textTheme;
    TextStyle? size(TextStyle? style, double value) =>
        style?.copyWith(fontSize: value);
    return base.copyWith(
      visualDensity: VisualDensity.compact,
      textTheme: text.copyWith(
        displayLarge: size(text.displayLarge, 26),
        displayMedium: size(text.displayMedium, 23),
        headlineLarge: size(text.headlineLarge, 20),
        headlineMedium: size(text.headlineMedium, 18),
        headlineSmall: size(text.headlineSmall, 16),
        titleLarge: size(text.titleLarge, 15),
        titleMedium: size(text.titleMedium, 13.5),
        bodyLarge: size(text.bodyLarge, 14.5),
        bodyMedium: size(text.bodyMedium, 13),
        labelLarge: size(text.labelLarge, 13),
      ),
      filledButtonTheme:
          FilledButtonThemeData(style: tighten(base.filledButtonTheme.style)),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: tighten(base.elevatedButtonTheme.style)),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: tighten(base.outlinedButtonTheme.style)),
      textButtonTheme: TextButtonThemeData(
          style: tighten(base.textButtonTheme.style).copyWith(
              padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 10, vertical: 8)))),
      iconButtonTheme: IconButtonThemeData(
          style: (base.iconButtonTheme.style ?? const ButtonStyle()).copyWith(
              iconSize: const WidgetStatePropertyAll(21),
              visualDensity: VisualDensity.compact)),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        labelStyle: base.inputDecorationTheme.labelStyle
            ?.copyWith(fontSize: 13),
        hintStyle:
            base.inputDecorationTheme.hintStyle?.copyWith(fontSize: 13),
      ),
      chipTheme: base.chipTheme.copyWith(
        labelStyle: base.chipTheme.labelStyle?.copyWith(fontSize: 12),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
        labelPadding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      tabBarTheme: base.tabBarTheme.copyWith(
        labelStyle: base.tabBarTheme.labelStyle?.copyWith(fontSize: 12.5),
        unselectedLabelStyle:
            base.tabBarTheme.unselectedLabelStyle?.copyWith(fontSize: 12.5),
      ),
      listTileTheme: base.listTileTheme.copyWith(
          dense: true, visualDensity: VisualDensity.compact),
      segmentedButtonTheme: SegmentedButtonThemeData(
          style: (base.segmentedButtonTheme.style ?? const ButtonStyle())
              .copyWith(
                  visualDensity: VisualDensity.compact,
                  textStyle: const WidgetStatePropertyAll(label))),
    );
  }
  static ThemeData _build(Brightness brightness) {
    final colors = AppPalette(brightness == Brightness.dark);
    return ThemeData(
      useMaterial3: true,
      extensions: [colors],
      brightness: brightness,
      colorScheme: ColorScheme.fromSeed(
        brightness: brightness,
        seedColor: AppColors.primary,
        primary: brightness == Brightness.dark
            ? colors.primaryInk
            : AppColors.primary,
        secondary: AppColors.secondary,
        surface: colors.surface,
        error: AppColors.error,
      ).copyWith(
        surfaceContainerHighest: colors.background,
      ),
      scaffoldBackgroundColor: colors.background,
      // La tipografía del sistema no bloquea el inicio con descargas de fuentes.
      textTheme: ThemeData(brightness: brightness).textTheme.copyWith(
            displayLarge: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary),
            displayMedium: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary),
            headlineLarge: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary),
            headlineMedium: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary),
            headlineSmall: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary),
            titleLarge: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary),
            titleMedium: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: colors.textPrimary),
            bodyLarge: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.normal,
                color: colors.textPrimary),
            bodyMedium: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.normal,
                color: colors.textSecondary),
            bodySmall: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.normal,
                color: colors.textHint),
            labelLarge: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.primaryInk),
          ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: colors.textPrimary,
        ),
      ),
      dialogTheme: DialogThemeData(
          backgroundColor: colors.surface,
          surfaceTintColor: Colors.transparent,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(26))),
      popupMenuTheme: PopupMenuThemeData(
          color: colors.surface,
          surfaceTintColor: Colors.transparent,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          elevation: 8),
      menuTheme: MenuThemeData(
          style: MenuStyle(
              backgroundColor: WidgetStatePropertyAll(colors.surface),
              shape: WidgetStatePropertyAll(RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18))))),
      datePickerTheme: DatePickerThemeData(
          backgroundColor: colors.surface,
          surfaceTintColor: Colors.transparent,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          headerBackgroundColor: colors.surface,
          headerForegroundColor: colors.textPrimary,
          rangePickerBackgroundColor: colors.surface,
          rangePickerSurfaceTintColor: Colors.transparent,
          rangePickerHeaderBackgroundColor: colors.surface,
          rangePickerHeaderForegroundColor: colors.textPrimary,
          rangeSelectionBackgroundColor: colors.primary50,
          dayForegroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? Colors.white
                  : states.contains(WidgetState.disabled)
                      ? colors.textHint
                      : colors.textPrimary),
          dayBackgroundColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected)
                  ? AppColors.primary
                  : null)),
      // Soft UI: tarjetas blancas redondeadas con sombra suave, sin borde duro.
      cardTheme: CardThemeData(
        color: colors.card,
        elevation: 6,
        shadowColor: colors.shadow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
                color: brightness == Brightness.dark
                    ? colors.border.withValues(alpha: .6)
                    : Colors.white)),
        margin: EdgeInsets.zero,
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        iconColor: colors.textSecondary,
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(colors.inset),
        headingTextStyle: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: colors.textSecondary),
        dataTextStyle: TextStyle(fontSize: 13, color: colors.textPrimary),
        dividerThickness: .6,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          side: BorderSide(color: colors.border),
          selectedBackgroundColor: colors.primary50,
          selectedForegroundColor: colors.primaryInk,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: AppColors.primary,
        linearTrackColor: colors.inset,
        borderRadius: BorderRadius.circular(8),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(
              fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14))),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          // Botón principal con una sombra azul suave.
          elevation: 3,
          shadowColor: AppColors.primary.withValues(alpha: .45),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(
              fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.primaryInk,
          side: BorderSide(color: colors.primaryInk, width: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.primaryInk,
          textStyle: const TextStyle(
              fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w500),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.inset,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.error, width: 2),
        ),
        labelStyle: TextStyle(color: colors.textSecondary, fontSize: 14),
        hintStyle: TextStyle(color: colors.textHint, fontSize: 14),
        prefixIconColor: colors.textHint,
        suffixIconColor: colors.textHint,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF263349),
        contentTextStyle: const TextStyle(
            color: Colors.white, fontSize: 14, fontFamily: 'Inter'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        behavior: SnackBarBehavior.floating,
        elevation: 4,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 4,
        extendedTextStyle: TextStyle(
            fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14),
      ),
      dividerTheme: DividerThemeData(
        color: colors.border,
        space: 1,
        thickness: 1,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.primary50,
        selectedColor: AppColors.primary,
        // Texto blanco sobre el chip seleccionado (azul) para que se lea.
        labelStyle: TextStyle(
            fontSize: 13,
            fontFamily: 'Inter',
            color: WidgetStateColor.resolveWith((states) =>
                states.contains(WidgetState.selected)
                    ? Colors.white
                    : colors.textSecondary)),
        checkmarkColor: Colors.white,
        side: BorderSide(color: colors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: colors.primaryInk,
        unselectedLabelColor: colors.textHint,
        indicatorColor: AppColors.primary,
        labelStyle: TextStyle(
            fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13),
        unselectedLabelStyle: TextStyle(
            fontFamily: 'Inter', fontWeight: FontWeight.normal, fontSize: 13),
      ),
    );
  }
}

/// Helper: crea una sombra suave estilo neumórfico para tarjetas
List<BoxShadow> get cardShadow => [
      BoxShadow(
        color: const Color(0xFF3B6FF0).withValues(alpha: 0.06),
        blurRadius: 12,
        offset: const Offset(0, 4),
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.04),
        blurRadius: 8,
        offset: const Offset(0, 2),
      ),
    ];
