import '../../../auth/providers/auth_provider.dart';
import '../../../auth/models/auth_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/utils/error_handler.dart';

final usersListProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final dio = ref.watch(dioProvider);
  final resp = await dio.get(ApiConstants.usuarios);
  return List<Map<String, dynamic>>.from(resp.data['data'] as List);
});

/// true si el sistema puede enviar correos (cuenta remitente configurada).
/// Si la consulta falla se asume disponible: el envío informará el motivo.
final emailDeliveryProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    final resp = await ref
        .watch(dioProvider)
        .get('${ApiConstants.usuarios}/email-status');
    return resp.data['data']?['disponible'] != false;
  } catch (_) {
    return true;
  }
});

/// Aviso cuando falta la cuenta remitente: sin ella no se pueden enviar los
/// códigos para crear usuarios ni cambiar correos.
class EmailSetupNotice extends StatelessWidget {
  const EmailSetupNotice(
      {super.key, this.compact = false, this.creating = false});
  final bool compact, creating;
  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFE5892C);
    return Container(
        key: const Key('email-setup-notice'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: accent.withValues(alpha: context.colors.dark ? .18 : .10),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent.withValues(alpha: .35))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.mark_email_unread_outlined, color: accent, size: 22),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                const Text('El envío de correos no está configurado',
                    style:
                        TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                const SizedBox(height: 4),
                Text(
                    compact && creating
                        ? 'Para crear el usuario se envía un código a su correo. Configura primero la cuenta remitente del sistema.'
                        : compact
                            ? 'No se puede enviar el código de verificación. Puedes editar nombre, rol o contraseña sin cambiar el correo.'
                            : 'Para crear usuarios o cambiar su correo se envía un código de verificación. Configura la cuenta remitente en el servidor con configurar-correo.bat y reinicia el sistema.',
                    style: TextStyle(
                        fontSize: 12.5, color: context.colors.textSecondary)),
              ])),
        ]));
  }
}

class UsersScreen extends ConsumerWidget {
  const UsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncUsers = ref.watch(usersListProvider);
    final auth = ref.watch(authProvider);
    final branchName = auth is AuthAuthenticated
        ? auth.user.sucursalNombre ?? 'actual'
        : 'actual';
    return Scaffold(
      backgroundColor: context.colors.background,
      body: Column(children: [
        Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            decoration: BoxDecoration(
                color: context.colors.surface,
                border:
                    Border(bottom: BorderSide(color: context.colors.border))),
            child: LayoutBuilder(
                builder: (_, box) =>
                    Wrap(spacing: 16, runSpacing: 12, children: [
                      SizedBox(
                          width: box.maxWidth < 600
                              ? box.maxWidth
                              : box.maxWidth - 190,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Gestión de Usuarios',
                                    style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                        color: context.colors.textPrimary)),
                                const SizedBox(height: 2),
                                asyncUsers.when(
                                    loading: () => Text('Cargando...',
                                        style: TextStyle(
                                            fontSize: 13,
                                            color: context.colors.textHint)),
                                    error: (_, __) => const SizedBox.shrink(),
                                    data: (users) => Text(
                                        '${users.length} usuarios · Tienda $branchName',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 13,
                                            color: context.colors.textHint))),
                              ])),
                      ElevatedButton.icon(
                          icon: const Icon(Icons.person_add, size: 18),
                          label: const Text('Nuevo Usuario'),
                          onPressed: () => _showCreateUserDialog(context, ref)),
                    ]))),
        if (ref.watch(emailDeliveryProvider).value == false)
          const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: EmailSetupNotice()),
        Expanded(
            child: asyncUsers.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(20)),
                child: const Icon(Icons.people_outline,
                    size: 36, color: AppColors.error)),
            const SizedBox(height: 16),
            const Text('No se pudo cargar usuarios',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
            const SizedBox(height: 8),
            ElevatedButton.icon(
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Reintentar'),
                onPressed: () => ref.invalidate(usersListProvider)),
          ])),
          data: (users) => users.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                          color: context.colors.primary50,
                          borderRadius: BorderRadius.circular(20)),
                      child: const Icon(Icons.people_outline,
                          size: 36, color: AppColors.primary)),
                  const SizedBox(height: 16),
                  const Text('Sin usuarios registrados',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                  const SizedBox(height: 8),
                  Text('Crea el primer usuario con el botón "Nuevo Usuario"',
                      style: TextStyle(
                          color: context.colors.textHint, fontSize: 13),
                      textAlign: TextAlign.center),
                ]))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: users.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _UserTile(user: users[i], ref: ref)),
        )),
      ]),
    );
  }

  static void _showCreateUserDialog(BuildContext context, WidgetRef ref) {
    showDialog(context: context, builder: (_) => _UserDialog(ref: ref));
  }
}

class _UserTile extends StatelessWidget {
  final Map<String, dynamic> user;
  final WidgetRef ref;
  const _UserTile({required this.user, required this.ref});

  @override
  Widget build(BuildContext context) {
    final rol = (user['rol'] as String? ?? '').toUpperCase();
    final activo = user['activo'] as bool? ?? true;
    final initials = _getInitials(user['nombre_completo'] as String? ??
        user['username'] as String? ??
        'U');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(14),
          boxShadow: cardShadow),
      child: Row(children: [
        Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                color: _roleColor(context, rol).withValues(alpha: 0.15),
                shape: BoxShape.circle),
            child: Center(
                child: Text(initials,
                    style: TextStyle(
                        color: _roleColor(context, rol),
                        fontWeight: FontWeight.w700,
                        fontSize: 15)))),
        const SizedBox(width: 14),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              user['nombre_completo'] as String? ??
                  user['username'] as String? ??
                  '',
              style:
                  const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          const SizedBox(height: 2),
          Text(user['email'] as String? ?? '',
              style: TextStyle(color: context.colors.textHint, fontSize: 12)),
          const SizedBox(height: 8),
          Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                        color: _roleColor(context, rol).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20)),
                    child: Text(_rolLabel(rol),
                        style: TextStyle(
                            color: _roleColor(context, rol),
                            fontSize: 11,
                            fontWeight: FontWeight.w700))),
                Text(activo ? 'Activo' : 'Inactivo',
                    style: TextStyle(
                        fontSize: 11,
                        color: activo
                            ? AppColors.accentGreen
                            : context.colors.textHint)),
                Text(
                    user['email_verificado_en'] != null
                        ? 'Correo verificado'
                        : 'Correo sin verificar',
                    style: TextStyle(
                        fontSize: 11,
                        color: user['email_verificado_en'] != null
                            ? AppColors.accentGreen
                            : context.colors.textHint)),
              ]),
        ])),
        if (rol != 'AUDITOR_GENERAL')
          PopupMenuButton<String>(
              icon: Icon(Icons.more_vert,
                  color: context.colors.textHint, size: 18),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              itemBuilder: (_) => [
                    PopupMenuItem(
                        value: 'edit',
                        child: Row(children: [
                          Icon(Icons.edit_outlined,
                              size: 16, color: context.colors.textSecondary),
                          SizedBox(width: 8),
                          Text('Editar')
                        ])),
                    PopupMenuItem(
                        value: 'toggle',
                        child: Row(children: [
                          Icon(
                              activo ? Icons.block : Icons.check_circle_outline,
                              size: 16,
                              color: activo
                                  ? AppColors.error
                                  : AppColors.accentGreen),
                          const SizedBox(width: 8),
                          Text(activo ? 'Desactivar' : 'Activar',
                              style: TextStyle(
                                  color: activo
                                      ? AppColors.error
                                      : AppColors.accentGreen))
                        ])),
                  ],
              onSelected: (v) async {
                if (v == 'edit') {
                  showDialog(
                      context: context,
                      builder: (_) => _UserDialog(ref: ref, user: user));
                }
                if (v == 'toggle') {
                  try {
                    await ref.read(dioProvider).patch(
                        '${ApiConstants.usuarios}/${user['id']}/toggle-activo');
                    ref.invalidate(usersListProvider);
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(friendlyError(e)),
                          backgroundColor: AppColors.error));
                    }
                  }
                }
              }),
      ]),
    );
  }

  String _getInitials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return name.isNotEmpty ? name[0].toUpperCase() : 'U';
  }

  Color _roleColor(BuildContext context, String rol) {
    switch (rol.toUpperCase()) {
      case 'ADMINISTRADOR':
        return context.colors.primaryInk;
      case 'AUDITOR_GENERAL':
        return AppColors.accentPurple;
      case 'VENDEDOR':
        return AppColors.accentOrange;
      default:
        return context.colors.textSecondary;
    }
  }

  String _rolLabel(String rol) {
    switch (rol.toUpperCase()) {
      case 'ADMINISTRADOR':
        return 'Administrador';
      case 'AUDITOR_GENERAL':
        return 'Auditor general';
      case 'VENDEDOR':
        return 'Vendedor';
      default:
        return 'Rol desconocido';
    }
  }
}

class _UserDialog extends ConsumerStatefulWidget {
  final WidgetRef ref;
  final Map<String, dynamic>? user;
  const _UserDialog({required this.ref, this.user});
  @override
  ConsumerState<_UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends ConsumerState<_UserDialog> {
  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _nombreCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmationCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  String? _sentTo;
  String? _error;
  String _rol = 'VENDEDOR';
  bool _obscure = true;
  bool _saving = false;
  bool get _isEdit => widget.user != null;
  String get _email => _emailCtrl.text.trim().toLowerCase();
  bool get _needsVerification =>
      !_isEdit ||
      _sentTo != null ||
      _email != (widget.user!['email'] as String? ?? '').trim().toLowerCase();
  bool get _codeSent => _sentTo == _email;
  bool get _mailReady => ref.watch(emailDeliveryProvider).value != false;

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      _usernameCtrl.text = widget.user!['username'] as String? ?? '';
      _emailCtrl.text = widget.user!['email'] as String? ?? '';
      _nombreCtrl.text = widget.user!['nombre_completo'] as String? ?? '';
      _rol = widget.user!['rol'] as String? ?? 'VENDEDOR';
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_needsVerification && !_codeSent) {
      await _sendCode();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final body = <String, dynamic>{
        'username': _usernameCtrl.text.trim(),
        'email': _email,
        'nombre_completo': _nombreCtrl.text.trim(),
        'rol': _rol,
        if (_passwordCtrl.text.isNotEmpty) 'password': _passwordCtrl.text,
        if (_passwordCtrl.text.isNotEmpty)
          'password_confirmation': _confirmationCtrl.text,
        if (_needsVerification)
          'email_verification_code': _codeCtrl.text.trim(),
      };
      if (_isEdit) {
        await ref
            .read(dioProvider)
            .put('${ApiConstants.usuarios}/${widget.user!['id']}', data: body);
      } else {
        await ref.read(dioProvider).post(ApiConstants.usuarios, data: body);
      }
      if (mounted) {
        ref.invalidate(usersListProvider);
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(_isEdit
                ? 'Usuario actualizado'
                : 'Usuario creado con correo verificado')));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyError(e));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _sendCode() async {
    final emailError = Validators.email(_email);
    if (emailError != null) {
      setState(() => _error = emailError);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(dioProvider).post(
          '${ApiConstants.usuarios}/email-verification',
          data: {'email': _email});
      if (mounted) {
        setState(() {
          _sentTo = _email;
          _codeCtrl.clear();
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _passwordError(String? value) {
    final password = value ?? '';
    if (_isEdit && password.isEmpty) return null;
    if (password.length < 8 || password.length > 72) {
      return 'Usa entre 8 y 72 caracteres';
    }
    if (!RegExp(r'[A-Z]').hasMatch(password) ||
        !RegExp(r'[a-z]').hasMatch(password) ||
        !RegExp(r'[0-9]').hasMatch(password)) {
      return 'Incluye mayúsculas, minúsculas y números';
    }
    return null;
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _emailCtrl.dispose();
    _nombreCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmationCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
        canPop: !_saving,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(_isEdit ? 'Editar Usuario' : 'Nuevo Usuario',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          content: AbsorbPointer(
              absorbing: _saving,
              child: SingleChildScrollView(
                  child: SizedBox(
                      width: 420,
                      child: Form(
                          key: _formKey,
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            TextFormField(
                                key: const Key('user-name'),
                                controller: _nombreCtrl,
                                decoration: const InputDecoration(
                                    labelText: 'Nombre Completo *',
                                    prefixIcon: Icon(Icons.person_outline)),
                                validator: Validators.nombre),
                            const SizedBox(height: 12),
                            TextFormField(
                                key: const Key('user-username'),
                                controller: _usernameCtrl,
                                decoration: const InputDecoration(
                                    labelText: 'Usuario *',
                                    prefixIcon:
                                        Icon(Icons.account_circle_outlined)),
                                validator: Validators.username),
                            const SizedBox(height: 12),
                            TextFormField(
                                key: const Key('user-email'),
                                controller: _emailCtrl,
                                keyboardType: TextInputType.emailAddress,
                                onChanged: (_) => setState(() {
                                      _sentTo = null;
                                      _codeCtrl.clear();
                                      _error = null;
                                    }),
                                decoration: const InputDecoration(
                                    labelText: 'Correo de recuperación *',
                                    helperText:
                                        'Un correo al que el usuario tenga acceso.',
                                    prefixIcon: Icon(Icons.email_outlined)),
                                validator: Validators.email),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                                isExpanded: true,
                                borderRadius: BorderRadius.circular(18),
                                initialValue: _rol,
                                decoration: const InputDecoration(
                                    labelText: 'Rol *',
                                    prefixIcon: Icon(Icons.badge_outlined)),
                                items: const [
                                  DropdownMenuItem(
                                      value: 'ADMINISTRADOR',
                                      child: Text('Administrador')),
                                  DropdownMenuItem(
                                      value: 'VENDEDOR',
                                      child: Text('Vendedor')),
                                ],
                                onChanged: (v) =>
                                    setState(() => _rol = v ?? 'VENDEDOR'),
                                validator: (v) => Validators.seleccion(
                                    v, 'Seleccione un rol')),
                            const SizedBox(height: 12),
                            TextFormField(
                                key: const Key('user-password'),
                                controller: _passwordCtrl,
                                obscureText: _obscure,
                                decoration: InputDecoration(
                                    labelText: _isEdit
                                        ? 'Nueva contraseña (opcional)'
                                        : 'Contraseña de PredictStock *',
                                    prefixIcon: const Icon(Icons.lock_outline),
                                    helperText:
                                        '8 a 72 caracteres: mayúsculas, minúsculas y números.',
                                    helperMaxLines: 2,
                                    suffixIcon: IconButton(
                                        icon: Icon(
                                            _obscure
                                                ? Icons.visibility_off
                                                : Icons.visibility,
                                            size: 20),
                                        onPressed: () => setState(
                                            () => _obscure = !_obscure))),
                                validator: _passwordError),
                            const SizedBox(height: 12),
                            TextFormField(
                                key: const Key('user-confirmation'),
                                controller: _confirmationCtrl,
                                obscureText: _obscure,
                                decoration: const InputDecoration(
                                    labelText:
                                        'Confirmar contraseña de PredictStock',
                                    prefixIcon: Icon(Icons.lock_outline)),
                                validator: (v) => v != _passwordCtrl.text
                                    ? 'Las contraseñas no coinciden'
                                    : null),
                            if (_needsVerification && !_mailReady)
                              Padding(
                                  padding: const EdgeInsets.only(top: 14),
                                  child: EmailSetupNotice(
                                      compact: true, creating: !_isEdit))
                            else if (_needsVerification)
                              const Padding(
                                  padding: EdgeInsets.only(top: 12),
                                  child: Text(
                                      'Confirmaremos el correo con un código de 6 dígitos.')),
                            if (_codeSent) ...[
                              const SizedBox(height: 16),
                              Text(
                                  'Código enviado a $_sentTo. Revisa también spam. Vence en 15 minutos.'),
                              const SizedBox(height: 12),
                              TextFormField(
                                  key: const Key('user-email-code'),
                                  controller: _codeCtrl,
                                  keyboardType: TextInputType.number,
                                  autofillHints: const [
                                    AutofillHints.oneTimeCode
                                  ],
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                    LengthLimitingTextInputFormatter(6)
                                  ],
                                  decoration: const InputDecoration(
                                      labelText: 'Código recibido por correo',
                                      prefixIcon:
                                          Icon(Icons.mark_email_read_outlined)),
                                  validator: (v) =>
                                      RegExp(r'^\d{6}$').hasMatch(v ?? '')
                                          ? null
                                          : 'El código tiene 6 dígitos'),
                              TextButton(
                                  onPressed: _saving ? null : _sendCode,
                                  child: const Text('Reenviar código')),
                            ] else if (_isEdit &&
                                !_needsVerification &&
                                widget.user!['email_verificado_en'] == null &&
                                _mailReady)
                              TextButton(
                                  onPressed: _saving ? null : _sendCode,
                                  child: const Text('Verificar este correo')),
                            if (!_isEdit)
                              const Padding(
                                  padding: EdgeInsets.only(top: 12),
                                  child: Text(
                                      'En su primer ingreso, el usuario vinculará su autenticador y confirmará el código de 6 dígitos.')),
                            if (_error != null)
                              Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Text(_error!,
                                      style: const TextStyle(
                                          color: AppColors.error))),
                          ]))))),
          actions: [
            TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Cancelar')),
            ElevatedButton(
                key: const Key('user-save'),
                // Sin cuenta remitente no se puede enviar el código.
                onPressed: _saving || (_needsVerification && !_mailReady)
                    ? null
                    : _save,
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : Text(_needsVerification && !_codeSent
                        ? 'Enviar código al correo'
                        : _codeSent
                            ? (_isEdit
                                ? 'Verificar y guardar'
                                : 'Verificar y crear usuario')
                            : 'Guardar Cambios')),
          ],
        ));
  }
}
