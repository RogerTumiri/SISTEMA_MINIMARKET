import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../platform/secure_context_stub.dart'
    if (dart.library.js_interop) '../platform/secure_context_web.dart'
    as platform;

final cameraAccessProvider = Provider<bool>((ref) => kIsWeb
    ? platform.canPersistSession
    : [TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS]
        .contains(defaultTargetPlatform));

Future<String?> scanProductBarcode(BuildContext context, WidgetRef ref) async {
  if (!ref.read(cameraAccessProvider)) {
    await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Escaneo con cámara'),
              content: Text(kIsWeb
                  ? 'El navegador necesita una dirección HTTPS para permitir la cámara del teléfono. En esta dirección HTTP puedes escribir el código o usar un lector USB o Bluetooth que funcione como teclado.'
                  : 'En este dispositivo puedes usar un lector USB o Bluetooth que funcione como teclado, o escribir el código.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Entendido'))
              ],
            ));
    return null;
  }
  return Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()));
}

class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({super.key});
  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen>
    with WidgetsBindingObserver {
  final _controller = MobileScannerController();
  bool _accepted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.hasCameraPermission) return;
    if (state == AppLifecycleState.resumed && !_accepted) {
      unawaited(_controller.start());
    } else if (state != AppLifecycleState.resumed) {
      unawaited(_controller.stop());
    }
  }

  Future<void> _release() async {
    try {
      await _controller.stop();
    } finally {
      await _controller.dispose();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_release());
    super.dispose();
  }

  Future<void> _detect(BarcodeCapture capture) async {
    if (_accepted || !mounted) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value == null || value.isEmpty) continue;
      _accepted =
          true; // Una lectura por apertura, aunque lleguen varios fotogramas.
      await _controller.stop();
      if (!mounted) return;
      Navigator.of(context).pop(value);
      return;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Escanear producto')),
        body: Column(children: [
          Expanded(
              child: MobileScanner(
            controller: _controller,
            useAppLifecycleState: false,
            onDetect: _detect,
            errorBuilder: (context, error) => Center(
                child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.no_photography_outlined, size: 48),
                const SizedBox(height: 16),
                const Text(
                    'No se pudo abrir la cámara. Permite su acceso en el navegador o en los ajustes del teléfono. También puedes escribir el código o usar un lector externo.',
                    textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Volver')),
              ]),
            )),
          )),
          const SafeArea(
              top: false,
              child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                      'Apunta al código de barras con buena luz. Se leerá un producto y volverás a la pantalla anterior.',
                      textAlign: TextAlign.center))),
        ]),
      );
}
