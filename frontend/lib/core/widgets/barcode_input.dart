import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

String normalizeProductBarcode(String value) =>
    value.trim().replaceFirst(RegExp(r'^\](E0|C0)'), '');

String? validateProductBarcode(String? value) {
  final code = normalizeProductBarcode(value ?? '');
  if (code.length > 50 ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(code) ||
      code.startsWith(']')) {
    return 'Código inválido. Usa el lector en modo teclado sin prefijos compuestos.';
  }
  return null;
}

/// Keyboard-wedge readers use Enter or Tab. Only the focused barcode field
/// consumes Tab with content; ordinary empty-field keyboard navigation survives.
class BarcodeInputBoundary extends StatelessWidget {
  const BarcodeInputBoundary(
      {super.key,
      required this.controller,
      required this.onScan,
      required this.child});
  final TextEditingController controller;
  final ValueChanged<String> onScan;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.tab &&
            !HardwareKeyboard.instance.isShiftPressed &&
            controller.text.trim().isNotEmpty) {
          onScan(controller.text);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child);
}
