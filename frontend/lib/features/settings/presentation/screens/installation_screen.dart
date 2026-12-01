import '../../../../core/widgets/brand_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_handler.dart';

final installationStatusProvider = FutureProvider<bool>((ref) async {
  final response = await ref.watch(dioProvider).get('/instalacion');
  return response.data['data']['pendiente'] == true;
});

class InstallationScreen extends ConsumerStatefulWidget {
  const InstallationScreen({super.key});
  @override
  ConsumerState<InstallationScreen> createState() => _InstallationScreenState();
}

class _InstallationScreenState extends ConsumerState<InstallationScreen> {
  final form = GlobalKey<FormState>();
  final fields = {
    for (final k in [
      'negocio',
      'direccion',
      'telefono',
      'sucursal',
      'sucursal_direccion',
      'sucursal_telefono',
      'nombre',
      'usuario',
      'email',
      'password',
      'confirm',
      'codigo'
    ])
      k: TextEditingController()
  };
  int step = 0;
  bool busy = false, sameAddress = true, hidePassword = true;
  String? error;
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  String value(String key) => fields[key]!.text.trim();
  Widget input(String key, String label,
          {bool required = true,
          bool secret = false,
          int max = 150,
          TextInputType? keyboard}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TextFormField(
              key: ValueKey('setup-$key'),
              controller: fields[key],
              maxLength: max,
              obscureText: secret && hidePassword,
              keyboardType: keyboard,
              decoration: InputDecoration(
                  labelText: label,
                  counterText: '',
                  suffixIcon: secret
                      ? IconButton(
                          onPressed: () =>
                              setState(() => hidePassword = !hidePassword),
                          icon: Icon(hidePassword
                              ? Icons.visibility_off
                              : Icons.visibility))
                      : null),
              validator: (text) {
                if (required && (text == null || text.trim().isEmpty)) {
                  return 'Campo requerido';
                }
                if (key == 'email' &&
                    !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                        .hasMatch(text ?? '')) {
                  return 'Escribe un correo válido';
                }
                if (key == 'usuario' &&
                    !RegExp(r'^[a-zA-Z0-9_.-]{3,50}$').hasMatch(text ?? '')) {
                  return 'Usa de 3 a 50 letras, números, punto, guion o guion bajo';
                }
                if (key == 'password' &&
                    ((text?.length ?? 0) < 12 ||
                        !RegExp(r'[A-Z]').hasMatch(text!) ||
                        !RegExp(r'[a-z]').hasMatch(text) ||
                        !RegExp(r'[0-9]').hasMatch(text))) {
                  return 'Mínimo 12 caracteres, mayúscula, minúscula y número';
                }
                if (key == 'confirm' && text != fields['password']!.text) {
                  return 'Las contraseñas no coinciden';
                }
                if (key == 'codigo' && (text?.trim().length ?? 0) < 32) {
                  return 'Introduce el código completo de instalación';
                }
                return null;
              }));
  Future<void> next() async {
    if (!form.currentState!.validate() || busy) return;
    if (step < 2) {
      if (step == 0 && sameAddress) {
        fields['sucursal_direccion']!.text = value('direccion');
        fields['sucursal_telefono']!.text = value('telefono');
      }
      setState(() => step++);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(dioProvider).post('/instalacion', data: {
        'codigo': value('codigo'),
        'negocio': {
          'nombre': value('negocio'),
          'direccion': value('direccion'),
          'telefono': value('telefono')
        },
        'sucursal': {
          'nombre': value('sucursal'),
          'direccion':
              sameAddress ? value('direccion') : value('sucursal_direccion'),
          'telefono':
              sameAddress ? value('telefono') : value('sucursal_telefono')
        },
        'administrador': {
          'nombre_completo': value('nombre'),
          'username': value('usuario'),
          'email': value('email'),
          'password': fields['password']!.text
        },
      });
      fields['password']!.clear();
      fields['confirm']!.clear();
      fields['codigo']!.clear();
      ref.invalidate(installationStatusProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Negocio configurado. Inicia sesión y vincula tu autenticador.')));
      }
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor: context.colors.background,
      body: Center(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          const BrandLogo(size: 40),
                          const SizedBox(width: 12),
                          const Text('PredictStock',
                              style: TextStyle(
                                  fontSize: 24, fontWeight: FontWeight.w800))
                        ]),
                        const SizedBox(height: 28),
                        Text('Configura tu negocio',
                            style: Theme.of(context).textTheme.headlineMedium),
                        const SizedBox(height: 8),
                        const Text(
                            'Una instalación independiente para tu minimarket. Comienza con tus propios datos.'),
                        const SizedBox(height: 24),
                        LinearProgressIndicator(
                            value: (step + 1) / 3,
                            borderRadius: BorderRadius.circular(8)),
                        const SizedBox(height: 12),
                        Text(
                            'Paso ${step + 1} de 3 · ${[
                              'Negocio',
                              'Mi tienda',
                              'Administrador'
                            ][step]}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 20),
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Form(
                                    key: form,
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          if (step == 0) ...[
                                            input('negocio',
                                                'Nombre del negocio'),
                                            input('direccion',
                                                'Dirección del negocio',
                                                required: false, max: 300),
                                            input('telefono',
                                                'Teléfono de contacto',
                                                required: false,
                                                max: 50,
                                                keyboard: TextInputType.phone),
                                            const Text(
                                                'Alcance de esta versión: minimarkets, importes en bolivianos (BOB) y fechas de Bolivia. Los comprobantes son recibos de venta.')
                                          ],
                                          if (step == 1) ...[
                                            input('sucursal',
                                                'Nombre de la tienda'),
                                            CheckboxListTile(
                                                contentPadding: EdgeInsets.zero,
                                                value: sameAddress,
                                                onChanged: (v) => setState(
                                                    () => sameAddress = v!),
                                                title: const Text(
                                                    'Usar dirección y teléfono del negocio')),
                                            if (!sameAddress) ...[
                                              input('sucursal_direccion',
                                                  'Dirección de la tienda',
                                                  required: false, max: 300),
                                              input('sucursal_telefono',
                                                  'Teléfono de la tienda',
                                                  required: false, max: 50)
                                            ],
                                            const Text(
                                                'Cada minimarket utiliza su propia instalación, base de datos y cuentas de acceso.')
                                          ],
                                          if (step == 2) ...[
                                            input('nombre',
                                                'Nombre completo del administrador'),
                                            input('usuario', 'Usuario',
                                                max: 50),
                                            input('email', 'Correo electrónico',
                                                keyboard:
                                                    TextInputType.emailAddress),
                                            input('password', 'Contraseña',
                                                secret: true, max: 72),
                                            input('confirm',
                                                'Repite la contraseña',
                                                secret: true, max: 72),
                                            const Text(
                                                'Para proteger la primera configuración, introduce el código guardado en .runtime/setup-code.txt en la computadora del servidor.'),
                                            const SizedBox(height: 12),
                                            input('codigo',
                                                'Código de instalación',
                                                secret: true, max: 128),
                                            const Text(
                                                'Al ingresar por primera vez deberás vincular tu aplicación de autenticación. No se crean usuarios ni contraseñas predeterminados.')
                                          ],
                                          if (error != null)
                                            Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 12),
                                                child: Text(error!,
                                                    style: TextStyle(
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .error))),
                                          const SizedBox(height: 24),
                                          Wrap(
                                              alignment: WrapAlignment.end,
                                              spacing: 12,
                                              runSpacing: 12,
                                              children: [
                                                if (step > 0)
                                                  TextButton(
                                                      onPressed: busy
                                                          ? null
                                                          : () => setState(
                                                              () => step--),
                                                      child: const Text(
                                                          'Anterior')),
                                                FilledButton(
                                                    onPressed:
                                                        busy ? null : next,
                                                    child: Text(busy
                                                        ? 'Guardando…'
                                                        : step == 2
                                                            ? 'Crear mi negocio'
                                                            : 'Continuar')),
                                              ]),
                                        ])))),
                      ])))));
}
