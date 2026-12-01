import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:minimarket_flutter/main.dart';
import 'package:minimarket_flutter/core/router/app_router.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/core/theme/theme_mode_provider.dart';

class _ThemeProbe extends StatefulWidget {
  const _ThemeProbe({super.key});
  @override
  State<_ThemeProbe> createState() => _ThemeProbeState();
}

class _ThemeProbeState extends State<_ThemeProbe> {
  final text = TextEditingController(text: 'Venta pendiente');
  int builds = 0;
  Color? background;
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    builds++;
    background = context.colors.background;
    return Scaffold(body: TextField(controller: text));
  }
}

void main() {
  testWidgets('theme changes in one frame without rebuilding retained pages on every animation frame',
      (tester) async {
    SharedPreferences.setMockInitialValues({'appearance.mode': 'light'});
    final active = GlobalKey<_ThemeProbeState>();
    final retained = GlobalKey<_ThemeProbeState>();
    final page = IndexedStack(children: [
      _ThemeProbe(key: active),
      _ThemeProbe(key: retained),
    ]);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => page),
    ]);
    final container = ProviderContainer(overrides: [
      routerProvider.overrideWithValue(router),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const PredictStockApp()));
    await tester.pumpAndSettle();
    final activeState = active.currentState!;
    final retainedState = retained.currentState!;
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      await container.read(themeModeProvider.notifier).select(mode);
      await tester.pump();
      final target = AppPalette(mode == ThemeMode.dark).background;
      expect(activeState.background, target);
      expect(retainedState.background, target);
      final activeBuilds = activeState.builds;
      final retainedBuilds = retainedState.builds;
      // Counts work across frames; it does not claim physical-device FPS.
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(activeState.builds, activeBuilds);
      expect(retainedState.builds, retainedBuilds);
      expect(active.currentState, same(activeState));
      expect(activeState.text.text, 'Venta pendiente');
    }
    expect((await SharedPreferences.getInstance()).getString('appearance.mode'),
        'light');
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    router.dispose();
  });
}
