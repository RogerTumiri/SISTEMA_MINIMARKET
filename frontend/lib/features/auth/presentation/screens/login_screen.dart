import '../../../../core/widgets/brand_logo.dart';
import '../../../../core/network/server_connection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/auth_provider.dart';
import '../../models/auth_state.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/animated_blue_background.dart';
import '../../../../core/widgets/install_app_button.dart';
import '../../../../core/storage/session_storage.dart';
import '../widgets/mfa_panel.dart';
import '../widgets/login_branch_panel.dart';
import '../../../settings/presentation/screens/installation_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (ref.read(authProvider).isLoading) return;
    if (!_formKey.currentState!.validate()) return;
    final selected = ref.read(branchChoiceProvider);
    await ref
        .read(authProvider.notifier)
        .login(_userCtrl.text.trim(), _passCtrl.text, sucursalId: selected);
  }

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final compact = viewport.width >= 600 && viewport.height < 800;
    final authState = ref.watch(authProvider);
    final installation = ref.watch(installationStatusProvider);
    if (installation.asData?.value == true) return const InstallationScreen();

    ref.listen<AuthState>(authProvider, (_, next) {
      if (next is AuthMfaRequired) _passCtrl.clear();
      if (next.isAuthenticated && mounted) {
        context.go('/dashboard');
      }
    });

    // Mismo diseño centrado en escritorio, tableta y celular.
    final header = Column(children: [
      BrandLogo(size: compact ? 64 : 76),
      SizedBox(height: compact ? 12 : 20),
      Text(
        'PredictStock',
        style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            letterSpacing: -0.5),
      ),
      const SizedBox(height: 6),
      Text(
        'Gestión Inteligente de Inventarios',
        style: TextStyle(
            fontSize: 14,
            color: Colors.white.withValues(alpha: 0.75),
            fontWeight: FontWeight.w400),
      ),
    ]);
    final card = Container(
      constraints: const BoxConstraints(maxWidth: 420),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(28),
        border:
            Border.all(color: Colors.white.withValues(alpha: .6), width: 1.2),
        boxShadow: [
          // Sombra leve en dos capas: halo suave y contacto cercano.
          BoxShadow(
              color: const Color(0xFF061B5C).withValues(alpha: 0.14),
              blurRadius: 32,
              spreadRadius: -8,
              offset: const Offset(0, 16)),
          BoxShadow(
              color: const Color(0xFF061B5C).withValues(alpha: 0.06),
              blurRadius: 6,
              offset: const Offset(0, 2)),
        ],
      ),
      padding: EdgeInsets.all(compact || viewport.width < 400 ? 24 : 36),
      child: authState is AuthMfaRequired
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Verifica tu identidad',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 16),
              MfaPanel(state: authState)
            ])
          : authState is AuthRecoveryCodes
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                      Text('Guarda tus códigos de recuperación',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 12),
                      const Text(
                          'Cada código puede usarse una sola vez si pierdes tu autenticador. Guárdalos en un lugar privado: no volverán a mostrarse.'),
                      const SizedBox(height: 16),
                      SelectableText(authState.codes.join('\n'),
                          textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(
                          onPressed: () => ref
                              .read(authProvider.notifier)
                              .confirmRecoverySaved(),
                          child: const Text('Ya guardé mis códigos')),
                    ])
              : authState is AuthBranchRequired
                  ? LoginBranchPanel(state: authState)
                  : Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Iniciar Sesión',
                            style: Theme.of(context)
                                .textTheme
                                .headlineMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Ingresa con tu cuenta para acceder a tu negocio',
                            style: Theme.of(context).textTheme.bodyMedium,
                            textAlign: TextAlign.center,
                          ),
                          SizedBox(height: compact ? 20 : 32),

                          // Error message
                          if (authState is AuthError)
                            Container(
                              margin: const EdgeInsets.only(bottom: 20),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: AppColors.error.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: AppColors.error
                                        .withValues(alpha: 0.25)),
                              ),
                              child: Row(children: [
                                const Icon(Icons.error_outline,
                                    color: AppColors.error, size: 18),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    authState.message,
                                    style: const TextStyle(
                                        color: AppColors.error, fontSize: 13),
                                  ),
                                ),
                              ]),
                            ),

                          if (installation.hasError)
                            TextButton.icon(
                                onPressed: () =>
                                    ref.invalidate(installationStatusProvider),
                                icon: const Icon(Icons.refresh),
                                label: const Text(
                                    'No se pudo comprobar la instalación. Reintentar')),
                          TextFormField(
                            controller: _userCtrl,
                            autofillHints: const [AutofillHints.username],
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Usuario o Email',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            validator: (v) => (v == null || v.isEmpty)
                                ? 'Campo requerido'
                                : null,
                          ),
                          const SizedBox(height: 14),

                          // Contraseña
                          TextFormField(
                            controller: _passCtrl,
                            obscureText: _obscure,
                            autofillHints: const [AutofillHints.password],
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _login(),
                            decoration: InputDecoration(
                              labelText: 'Contraseña',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                tooltip: _obscure
                                    ? 'Mostrar contraseña'
                                    : 'Ocultar contraseña',
                                icon: Icon(
                                    _obscure
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                    size: 20),
                                onPressed: () =>
                                    setState(() => _obscure = !_obscure),
                              ),
                            ),
                            validator: (v) => (v == null || v.isEmpty)
                                ? 'Campo requerido'
                                : null,
                          ),
                          const SizedBox(height: 6),

                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () {
                                context.go('/forgot-password');
                              },
                              child: const Text('¿Olvidaste tu contraseña?'),
                            ),
                          ),
                          const SizedBox(height: 4),

                          // Login button
                          SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed:
                                  authState.isLoading || !installation.hasValue
                                      ? null
                                      : _login,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              child: authState.isLoading
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: Colors.white),
                                    )
                                  : const Text('Ingresar al Sistema',
                                      style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700)),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.verified_user_outlined,
                                    size: 15, color: context.colors.textHint),
                                const SizedBox(width: 6),
                                Flexible(
                                    child: Text(
                                        'Acceso protegido con verificación en 2 pasos',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: context.colors.textHint))),
                              ]),
                        ],
                      ),
                    ),
    );
    final footer = Column(children: [
      if (!kIsWeb)
        TextButton.icon(
            onPressed:
                authState.isLoading ? null : () => configureServer(context),
            icon: const Icon(Icons.dns_outlined),
            label: const Text('Configurar servidor')),
      if (kIsWeb) ...[
        const SizedBox(height: 20),
        if (viewport.width >= 900) const InstallAppButton(light: true),
      ],
      if (!sessionStorage.persistent) ...[
        const SizedBox(height: 12),
        const SizedBox(
            width: 420,
            child: Text(
              'Conexión local HTTP: la sesión se cierra al recargar o cerrar esta pestaña. Úsala solo en una red de confianza.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 12),
            )),
      ],
      SizedBox(height: compact ? 12 : 28),
      Text(
        '© 2026 PredictStock · v1.0.0',
        style: TextStyle(
            color: Colors.white.withValues(alpha: 0.55), fontSize: 12),
      ),
    ]);
    return Scaffold(
      body: AnimatedBlueBackground(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(compact ? 16 : 24),
            child: Column(children: [
              header,
              SizedBox(height: compact ? 20 : 30),
              card,
              footer,
            ]),
          ),
        ),
      ),
    );
  }
}
