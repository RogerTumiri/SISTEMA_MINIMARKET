import 'core/network/server_connection.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadServerConnection();
  runApp(ValueListenableBuilder<int>(valueListenable: connectionRevision,
    builder: (_, revision, child) => ProviderScope(key: ValueKey(revision), child: const PredictStockApp())));
}

class PredictStockApp extends ConsumerWidget {
  const PredictStockApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'PredictStock',
      locale: const Locale('es', 'BO'),
      supportedLocales: const [Locale('es', 'BO')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ref.watch(themeModeProvider),
      // Apply the palette once. Animating the inherited Theme rebuilds every
      // themed widget on each frame, including retained, offstage modules.
      // The switch keeps its small local animation in ThemeModeButton.
      themeAnimationDuration: Duration.zero,
      // En celular, botones, campos y chips compactos y uniformes en todo el sistema.
      builder: (context, child) =>
          MediaQuery.sizeOf(context).width < AppTheme.compactBreakpoint
              ? Theme(data: AppTheme.compact(Theme.of(context)), child: child!)
              : child!,
      routerConfig: router,
    );
  }
}
