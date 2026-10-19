import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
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

class UsersScreen extends ConsumerWidget {
  const UsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncUsers = ref.watch(usersListProvider);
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
                                        '${users.length} usuarios registrados',
                                        style: TextStyle(
                                            fontSize: 13,
                                            color: context.colors.textHint))),
                              ])),
                      ElevatedButton.icon(
                          icon: const Icon(Icons.person_add, size: 18),
                          label: const Text('Nuevo Usuario'),
                          onPressed: () => _showCreateUserDialog(context, ref)),
                    ]))),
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
  String _rol = 'VENDEDOR';
  bool _obscure = true;
  bool _saving = false;
  bool get _isEdit => widget.user != null;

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
    setState(() => _saving = true);
    try {
      final body = <String, dynamic>{
        'username': _usernameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'nombre_completo': _nombreCtrl.text.trim(),
        'rol': _rol,
        if (_passwordCtrl.text.isNotEmpty) 'password': _passwordCtrl.text,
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
                : 'Usuario creado correctamente')));
      }
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _emailCtrl.dispose();
    _nombreCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(_isEdit ? 'Editar Usuario' : 'Nuevo Usuario',
          style: const TextStyle(fontWeight: FontWeight.w700)),
      content: SingleChildScrollView(
          child: SizedBox(
              width: 420,
              child: Form(
                  key: _formKey,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextFormField(
                        controller: _nombreCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Nombre Completo *',
                            prefixIcon: Icon(Icons.person_outline)),
                        validator: Validators.nombre),
                    const SizedBox(height: 12),
                    TextFormField(
                        controller: _usernameCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Usuario *',
                            prefixIcon: Icon(Icons.account_circle_outlined)),
                        validator: Validators.username),
                    const SizedBox(height: 12),
                    TextFormField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                            labelText: 'Email *',
                            prefixIcon: Icon(Icons.email_outlined)),
                        validator: Validators.email),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(borderRadius: BorderRadius.circular(18),
initialValue: _rol,
                        decoration: const InputDecoration(
                            labelText: 'Rol *',
                            prefixIcon: Icon(Icons.badge_outlined)),
                        items: const [
                          DropdownMenuItem(
                              value: 'ADMINISTRADOR',
                              child: Text('Administrador')),
                          DropdownMenuItem(
                              value: 'VENDEDOR', child: Text('Vendedor')),
                        ],
                        onChanged: (v) =>
                            setState(() => _rol = v ?? 'VENDEDOR'),
                        validator: (v) =>
                            Validators.seleccion(v, 'Seleccione un rol')),
                    const SizedBox(height: 12),
                    TextFormField(
                        controller: _passwordCtrl,
                        obscureText: _obscure,
                        decoration: InputDecoration(
                            labelText: _isEdit
                                ? 'Nueva contraseña (opcional)'
                                : 'Contraseña *',
                            prefixIcon: const Icon(Icons.lock_outline),
                            helperText: 'Mínimo 8 caracteres',
                            suffixIcon: IconButton(
                                icon: Icon(
                                    _obscure
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                    size: 20),
                                onPressed: () =>
                                    setState(() => _obscure = !_obscure))),
                        validator: (v) =>
                            Validators.password(v, required: !_isEdit)),
                    if (!_isEdit)
                      const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text(
                              'En su primer ingreso, el usuario vinculará su autenticador y confirmará el código de 6 dígitos.')),
                  ])))),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        ElevatedButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : Text(_isEdit ? 'Guardar Cambios' : 'Crear Usuario')),
      ],
    );
  }
}
