import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../platform/app_install_stub.dart'
    if (dart.library.js_interop) '../platform/app_install_web.dart' as platform;

class InstallAppButton extends StatelessWidget {
  const InstallAppButton({super.key, this.compact = false, this.light = false});
  final bool compact;
  final bool light;
  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return const SizedBox.shrink();
    if (compact) {
      return IconButton(
          onPressed: platform.showInstallHelp,
          tooltip: 'Instalar app',
          icon: const Icon(Icons.install_mobile_outlined));
    }
    return OutlinedButton.icon(
      onPressed: platform.showInstallHelp,
      style: light
          ? OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white70))
          : null,
      icon: const Icon(Icons.install_mobile_outlined, size: 19),
      label: const Text('Instalar app'),
    );
  }
}
