import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/widgets/animated_blue_background.dart';

class PasswordRecoveryScreen extends ConsumerStatefulWidget {
  const PasswordRecoveryScreen({super.key, this.token, this.userId, this.reset = false});
  final String? token, userId;
  final bool reset;
  @override
  ConsumerState<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends ConsumerState<PasswordRecoveryScreen> {
  final _form = GlobalKey<FormState>();
  final _input = TextEditingController(), _confirmation = TextEditingController();
  bool _busy = false, _done = false;
  String? _message;
  bool get _invalidLink => widget.reset && ((widget.token?.isEmpty ?? true) || (widget.userId?.isEmpty ?? true));
  @override
  void dispose() { _input.dispose(); _confirmation.dispose(); super.dispose(); }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() { _busy = true; _message = null; });
    try {
      final dio = ref.read(dioProvider);
      if (widget.reset) {
        await dio.post('/auth/reset-password', data: {'userId': widget.userId, 'token': widget.token, 'newPassword': _input.text});
      } else {
        await dio.post('/auth/forgot-password', data: {'email': _input.text.trim()});
      }
      if (!mounted) return;
      _input.clear(); _confirmation.clear();
      setState(() { _done = true; _message = widget.reset
        ? 'Contraseña actualizada. Inicia sesión con tu nueva contraseña y tu autenticador.'
        : 'Si el correo está registrado, recibirás un enlace válido durante 30 minutos.'; });
    } on DioException catch (e) {
      if (!mounted) return;
      final data = e.response?.data;
      final details = data is Map ? data['error'] : null;
      final message = details is Map ? details['message'] as String? : null;
      setState(() => _message = message ?? 'No se pudo completar la solicitud.');
    } catch (_) {
      if (mounted) setState(() => _message = 'No se pudo completar la solicitud. Intenta nuevamente.');
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: AnimatedBlueBackground(child: SafeArea(
    child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Card(
        child: Padding(padding: const EdgeInsets.all(24), child: Form(key: _form, child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.reset ? 'Nueva contraseña' : 'Recuperar acceso', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 20),
            if (_invalidLink) const Text('El enlace está incompleto. Solicita uno nuevo desde la pantalla de acceso.')
            else if (!_done) ...[
              TextFormField(controller: _input, enabled: !_busy, obscureText: widget.reset,
                keyboardType: widget.reset ? TextInputType.visiblePassword : TextInputType.emailAddress,
                autofillHints: [widget.reset ? AutofillHints.newPassword : AutofillHints.email],
                decoration: InputDecoration(labelText: widget.reset ? 'Contraseña nueva' : 'Correo electrónico',
                  helperText: widget.reset ? '8–72 caracteres, mayúscula, minúscula y número.' : null, helperMaxLines: 2),
                validator: (value) {
                  final text = value ?? '';
                  if (!widget.reset) return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text.trim()) ? null : 'Escribe un correo válido';
                  return text.length >= 8 && text.length <= 72 && RegExp(r'[A-Z]').hasMatch(text) && RegExp(r'[a-z]').hasMatch(text) && RegExp(r'\d').hasMatch(text) ? null : 'Revisa los requisitos de la contraseña';
                }),
              if (widget.reset) ...[
                const SizedBox(height: 16),
                TextFormField(controller: _confirmation, enabled: !_busy, obscureText: true,
                  decoration: const InputDecoration(labelText: 'Confirmar contraseña'),
                  validator: (value) => value == _input.text ? null : 'Las contraseñas no coinciden'),
              ],
              const SizedBox(height: 20),
              FilledButton(onPressed: _busy ? null : _submit, child: Text(widget.reset ? 'Guardar contraseña' : 'Enviar enlace')),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Semantics(liveRegion: true, child: Text(_message!))),
            TextButton(onPressed: _busy ? null : () => context.go('/login'), child: const Text('Volver al inicio de sesión')),
          ],
        ))),
      )),
    )),
  )));
}
