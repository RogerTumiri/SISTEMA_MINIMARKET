import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../theme/theme_mode_provider.dart';

class ThemeModeButton extends ConsumerWidget {
  const ThemeModeButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode=ref.watch(themeModeProvider);
    final dark = mode == ThemeMode.dark || (mode == ThemeMode.system && MediaQuery.platformBrightnessOf(context)==Brightness.dark);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    void toggle() => ref
        .read(themeModeProvider.notifier)
        .select(dark ? ThemeMode.light : ThemeMode.dark);
    return Semantics(
      label: 'Tema oscuro',
      toggled: dark,
      onTap: toggle,
      child: Tooltip(
        message: dark ? 'Cambiar a claro' : 'Cambiar a oscuro',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('theme-toggle'),
              excludeFromSemantics: true,
              onTap: toggle,
              borderRadius: BorderRadius.circular(24),
              child: SizedBox(
                width: 80,
                height: 48,
                child: RepaintBoundary(child: Center(
                  child: AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeInOutCubic,
                    height: 36,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      color: dark
                          ? const Color(0xFF303946)
                          : const Color(0xFFE8E9E7),
                      border: Border.all(
                          color: dark
                              ? const Color(0xFF627084)
                              : const Color(0xFFC9CECE)),
                    ),
                    child: Stack(children: [
                      const Positioned(
                          left: 3,
                          top: 3,
                          child: Icon(Icons.light_mode_rounded,
                              size: 22, color: Color(0xFFE6A817))),
                      const Positioned(
                          right: 3,
                          top: 3,
                          child: Icon(Icons.nightlight_round,
                              size: 22, color: Color(0xFFFFCE63))),
                      AnimatedAlign(
                        duration: duration,
                        curve: Curves.easeInOutCubic,
                        alignment:
                            dark ? Alignment.centerLeft : Alignment.centerRight,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Colors.white, Color(0xFFDADDDC)]),
                            border: Border.all(color: Colors.white70),
                            boxShadow: const [
                              BoxShadow(
                                  color: Color(0x33000000),
                                  blurRadius: 4,
                                  offset: Offset(0, 2))
                            ],
                          ),
                        ),
                      ),
                    ]),
                  ),
                )),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
