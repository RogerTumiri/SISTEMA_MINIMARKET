import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr/qr.dart';
import '../../models/auth_state.dart';
import '../../providers/auth_provider.dart';

class MfaPanel extends ConsumerStatefulWidget {
  const MfaPanel({super.key, required this.state});
  final AuthMfaRequired state;
  @override
  ConsumerState<MfaPanel> createState() => _MfaPanelState();
}
class _MfaPanelState extends ConsumerState<MfaPanel> {
  final _code = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _recovery = false;
  @override
  void dispose() { _code.dispose(); super.dispose(); }
  void _submit() {
    if (!widget.state.busy && _form.currentState!.validate()) {
      ref.read(authProvider.notifier).verifyMfa(_code.text.trim());
    }
  }
  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final uri = state.otpauthUri;
    return Form(
      key: _form,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Icon(Icons.verified_user_outlined, size: 36, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 12),
        Text(uri != null ? 'Vincula tu autenticador' : 'Verificación en dos pasos',
          textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        Text(uri != null
          ? 'Escanea este QR con Google Authenticator o Microsoft Authenticator y escribe el código de 6 dígitos. No compartas el QR.'
          : 'Introduce el código actual de tu aplicación de autenticación.',
          textAlign: TextAlign.center),
        if (uri == null) ...[
          const SizedBox(height: 8),
          const Text('Si ya usaste ese código en otro dispositivo, espera a que cambie. Comprueba que tu teléfono tenga fecha y hora automáticas.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
        ],
        if (uri != null) ...[
          const SizedBox(height: 16),
          Center(child: LocalQrCode(data: uri)),
          Material(type: MaterialType.transparency, child: ExpansionTile(title: const Text('Configurar en este dispositivo'),
            tilePadding: EdgeInsets.zero,
            children: [
              const Text('En tu autenticador, agrega una cuenta con clave de configuración. Tipo: basado en tiempo.'),
              SelectableText(Uri.parse(uri).queryParameters['secret'] ?? '',
                textAlign: TextAlign.center),
            ])),
        ],
        const SizedBox(height: 16),
        if (state.error != null) Semantics(liveRegion: true,
          child: Padding(padding: const EdgeInsets.only(bottom: 12),
            child: Text(state.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)))),
        TextFormField(
          controller: _code,
          enabled: !state.busy,
          keyboardType: _recovery ? TextInputType.text : TextInputType.number,
          autofillHints: _recovery ? null : const [AutofillHints.oneTimeCode],
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _submit(),
          decoration: InputDecoration(labelText: _recovery ? 'Código de recuperación' : 'Código de 6 dígitos',
            prefixIcon: const Icon(Icons.password)),
          validator: (value) {
            if (_recovery) return RegExp(r'^[a-fA-F0-9-]{24,29}$').hasMatch(value?.trim() ?? '') ? null : 'Introduce un código de recuperación completo';
            return RegExp(r'^\d{6}$').hasMatch(value?.trim() ?? '') ? null : 'Introduce 6 dígitos';
          },
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: state.busy ? null : _submit,
          child: Text(state.busy ? 'Verificando…' : 'Verificar y continuar')),
        if (uri == null) TextButton(onPressed: state.busy ? null : () => setState(() { _recovery = !_recovery; _code.clear(); }),
          child: Text(_recovery ? 'Usar código del autenticador' : 'Usar código de recuperación')),
        TextButton(onPressed: state.busy ? null : () => ref.read(authProvider.notifier).cancelMfa(),
          child: const Text('Volver al inicio de sesión')),
        const Text('Por seguridad, este paso vence en 5 minutos.', textAlign: TextAlign.center),
      ]),
    );
  }
}

class LocalQrCode extends StatelessWidget {
  LocalQrCode({super.key, required String data})
    : _matrix = QrImage(QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M));
  final QrImage _matrix;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'QR para vincular la aplicación de autenticación',
    image: true,
    child: SizedBox(width: 240, height: 240, child: CustomPaint(painter: _QrPainter(_matrix))),
  );
}
class _QrPainter extends CustomPainter {
  _QrPainter(this.matrix);
  final QrImage matrix;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final unit = size.shortestSide / (matrix.moduleCount + 8);
    final paint = Paint()..color = Colors.black..isAntiAlias = false;
    for (var row = 0; row < matrix.moduleCount; row++) {
      for (var col = 0; col < matrix.moduleCount; col++) {
        if (matrix.isDark(row, col)) {
          canvas.drawRect(Rect.fromLTWH((col+4)*unit, (row+4)*unit, unit, unit), paint);
        }
      }
    }
  }
  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) => matrix != oldDelegate.matrix;
}
