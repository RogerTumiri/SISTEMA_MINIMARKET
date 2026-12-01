import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../theme/app_theme.dart';
import '../platform/app_install_stub.dart'
    if (dart.library.js_interop) '../platform/app_install_web.dart' as platform;

/// El navegador informa si tiene sentido ofrecer la instalación. También puede
/// abrir instrucciones cuando todavía no ha emitido beforeinstallprompt.
class AppInstallBridge {
  const AppInstallBridge(
      {required this.observeAvailability, required this.showHelp});

  final VoidCallback Function(ValueChanged<bool>) observeAvailability;
  final void Function({required bool dark}) showHelp;
}

/// PredictStock se instala como app web (PWA): un ícono que abre el sistema en
/// su propia ventana y necesita conexión con el servidor; no es una app de tienda.
const installShortcutLabel = 'Instalar acceso directo';

final appInstallBridgeProvider =
    Provider<AppInstallBridge>((ref) => AppInstallBridge(
          observeAvailability: platform.observeInstallAvailability,
          showHelp: ({required dark}) => platform.showInstallHelp(dark: dark),
        ));

class InstallAppButton extends ConsumerStatefulWidget {
  const InstallAppButton({super.key, this.compact = false, this.light = false});
  final bool compact;
  final bool light;

  @override
  ConsumerState<InstallAppButton> createState() => _InstallAppButtonState();
}

class _InstallAppButtonState extends ConsumerState<InstallAppButton> {
  bool _available = false;
  VoidCallback? _unsubscribe;

  @override
  void initState() {
    super.initState();
    _unsubscribe =
        ref.read(appInstallBridgeProvider).observeAvailability((value) {
      if (mounted && value != _available) setState(() => _available = value);
    });
  }

  @override
  void dispose() {
    _unsubscribe?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();
    final foreground = widget.light ? Colors.white : context.colors.primaryInk;
    return Padding(
      padding: widget.compact
          ? const EdgeInsets.fromLTRB(16, 6, 16, 0)
          : EdgeInsets.zero,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color:
                  AppColors.primary.withValues(alpha: widget.light ? .08 : .10),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: FilledButton.icon(
          key: const Key('install-app-action'),
          onPressed: () => ref
              .read(appInstallBridgeProvider)
              .showHelp(dark: Theme.of(context).brightness == Brightness.dark),
          style: FilledButton.styleFrom(
            foregroundColor: foreground,
            backgroundColor: widget.light
                ? Colors.white.withValues(alpha: .14)
                : context.colors.primary50,
            side: BorderSide(
                color: widget.light
                    ? Colors.white54
                    : foreground.withValues(alpha: .14)),
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          icon: const Icon(Icons.install_mobile_outlined, size: 20),
          label: const Text(installShortcutLabel, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
