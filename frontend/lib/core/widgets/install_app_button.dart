import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../platform/app_install_stub.dart'
    if (dart.library.js_interop) '../platform/app_install_web.dart' as platform;

class InstallAppButton extends StatefulWidget {
  const InstallAppButton({super.key, this.compact = false, this.light = false});
  final bool compact;
  final bool light;
  @override State<InstallAppButton> createState()=>_InstallAppButtonState();
}
class _InstallAppButtonState extends State<InstallAppButton> {
  bool _available=false;
  VoidCallback? _unsubscribe;
  @override void initState(){super.initState();_unsubscribe=platform.observeInstallAvailability((value){if(mounted)setState(()=>_available=value);});}
  @override void dispose(){_unsubscribe?.call();super.dispose();}
  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || !_available) return const SizedBox.shrink();
    if (widget.compact) {
      return IconButton(
          onPressed: platform.showInstallHelp,
          tooltip: 'Instalar app',
          icon: const Icon(Icons.install_mobile_outlined));
    }
    return OutlinedButton.icon(
      onPressed: platform.showInstallHelp,
      style: widget.light
          ? OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white70))
          : null,
      icon: const Icon(Icons.install_mobile_outlined, size: 19),
      label: const Text('Instalar app'),
    );
  }
}
