import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/widgets/animated_blue_background.dart';

/// Two steps: 1) request a 6-digit code by email, 2) enter the code and the new
/// password. `/reset-password` opens directly on step 2.
class PasswordRecoveryScreen extends ConsumerStatefulWidget {
  const PasswordRecoveryScreen({super.key, this.email, this.reset = false});
  final String? email;
  final bool reset;
  @override
  ConsumerState<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends ConsumerState<PasswordRecoveryScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email ?? '');
  final _code = TextEditingController(), _password = TextEditingController(), _confirmation = TextEditingController();
  late bool _codeStep = widget.reset;
  bool _busy = false, _done = false;
  String? _message;

  @override
  void didUpdateWidget(covariant PasswordRecoveryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reset != widget.reset) _codeStep = widget.reset;
  }

  @override
  void dispose() {
    for (final c in [_email, _code, _password, _confirmation]) {
      c.dispose();
    }
    super.dispose();
  }

  String _apiMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      final details = data is Map ? data['error'] : null;
      final message = details is Map ? details['message'] as String? : null;
      if (message != null) return message;
    }
    return 'No se pudo completar la solicitud. Intenta nuevamente.';
  }

  Future<void> _requestCode() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() { _busy = true; _message = null; });
    try {
      final r = await ref.read(dioProvider).post('/auth/forgot-password', data: {'email': _email.text.trim()});
      if (!mounted) return;
      final serverMessage = r.data is Map ? r.data['message'] as String? : null;
      setState(() {
        _codeStep = true;
        _message = serverMessage ?? 'Si el correo está registrado, recibirás un código de 6 dígitos en unos minutos.';
      });
    } catch (e) {
      if (mounted) setState(() => _message = _apiMessage(e));
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _resetPassword() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() { _busy = true; _message = null; });
    try {
      await ref.read(dioProvider).post('/auth/reset-password', data: {
        'email': _email.text.trim(), 'code': _code.text.trim(), 'newPassword': _password.text});
      if (!mounted) return;
      for (final c in [_code, _password, _confirmation]) {
        c.clear();
      }
      setState(() { _done = true; _message = 'Contraseña actualizada. Inicia sesión con tu nueva contraseña y tu autenticador.'; });
    } catch (e) {
      if (mounted) setState(() => _message = _apiMessage(e));
    } finally { if (mounted) setState(() => _busy = false); }
  }

  String? _validateEmail(String? value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((value ?? '').trim()) ? null : 'Escribe un correo válido';

  String? _validatePassword(String? value) {
    final text = value ?? '';
    return text.length >= 8 && text.length <= 72 && RegExp(r'[A-Z]').hasMatch(text) &&
            RegExp(r'[a-z]').hasMatch(text) && RegExp(r'\d').hasMatch(text)
        ? null : 'Revisa los requisitos de la contraseña';
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: AnimatedBlueBackground(child: SafeArea(
    child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Card(
        child: Padding(padding: const EdgeInsets.all(24), child: Form(key: _form, child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_codeStep ? 'Nueva contraseña' : 'Recuperar acceso', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(_codeStep
                ? 'Ingresa el código de 6 dígitos que enviamos a tu correo. Vence en 15 minutos.'
                : 'Te enviaremos un código de 6 dígitos al correo registrado en tu cuenta.'),
            const SizedBox(height: 20),
            if (!_done) ...[
              TextFormField(key: const Key('recovery-email'), controller: _email, enabled: !_busy && !_codeStep,
                keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Correo electrónico'),
                validator: _validateEmail),
              if (_codeStep) ...[
                const SizedBox(height: 16),
                TextFormField(key: const Key('recovery-code'), controller: _code, enabled: !_busy,
                  keyboardType: TextInputType.number, maxLength: 6,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Código de 6 dígitos', counterText: ''),
                  validator: (v) => RegExp(r'^\d{6}$').hasMatch(v ?? '') ? null : 'El código tiene 6 dígitos'),
                const SizedBox(height: 16),
                TextFormField(key: const Key('recovery-password'), controller: _password, enabled: !_busy, obscureText: true,
                  keyboardType: TextInputType.visiblePassword, autofillHints: const [AutofillHints.newPassword],
                  decoration: const InputDecoration(labelText: 'Contraseña nueva',
                    helperText: '8–72 caracteres, mayúscula, minúscula y número.', helperMaxLines: 2),
                  validator: _validatePassword),
                const SizedBox(height: 16),
                TextFormField(key: const Key('recovery-confirmation'), controller: _confirmation, enabled: !_busy, obscureText: true,
                  decoration: const InputDecoration(labelText: 'Confirmar contraseña'),
                  validator: (value) => value == _password.text ? null : 'Las contraseñas no coinciden'),
              ],
              const SizedBox(height: 20),
              FilledButton(onPressed: _busy ? null : (_codeStep ? _resetPassword : _requestCode),
                child: Text(_codeStep ? 'Guardar contraseña' : 'Enviar código')),
              if (_codeStep)
                Wrap(alignment: WrapAlignment.spaceBetween, children: [
                  TextButton(onPressed: _busy ? null : _requestCode, child: const Text('Reenviar código')),
                  TextButton(onPressed: _busy ? null : () => setState(() {
                    _codeStep = false; _message = null; _code.clear();
                  }), child: const Text('Usar otro correo')),
                ]),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 16),
              child: Semantics(liveRegion: true, child: Text(_message!, key: const Key('recovery-message')))),
            TextButton(onPressed: _busy ? null : () => context.go('/login'), child: const Text('Volver al inicio de sesión')),
          ],
        ))),
      )),
    )),
  )));
}
