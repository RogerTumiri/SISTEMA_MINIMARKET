import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_handler.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/models/auth_state.dart';
import 'settings_section_card.dart';

final businessSettingsProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  ref.watch(sessionScopeProvider);
  final response = await ref.watch(dioProvider).get('/negocio');
  return Map<String, dynamic>.from(response.data['data']);
});

class BusinessSettingsPanel extends ConsumerWidget {
  const BusinessSettingsPanel({super.key, required this.onChanged});
  final VoidCallback onChanged;
  Future<void> edit(BuildContext context, WidgetRef ref,
      {Map<String, dynamic>? value, bool branch = false}) async {
    final saved = await showDialog<bool>(
        context: context,
        builder: (_) => _BusinessDialog(value: value, branch: branch));
    if (saved != true || !context.mounted) return;
    ref.invalidate(businessSettingsProvider);
    ref.invalidate(branchesProvider);
    onChanged();
    try {
      await ref.read(authProvider.notifier).reloadUser();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Datos guardados. Recarga la página si el nombre de la tienda no se actualiza.')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(businessSettingsProvider);
    final auth = ref.watch(authProvider);
    final current = auth is AuthAuthenticated ? auth.user.sucursalId : null;
    return SettingsSectionCard(
        icon: Icons.storefront_outlined,
        title: 'Información de la tienda',
        description:
            'Nombre, dirección y teléfono que se muestran en la aplicación y en los recibos.',
        child: data.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) =>
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                      'No se pudieron cargar los datos del negocio. ${friendlyError(e)}'),
                  TextButton.icon(
                      onPressed: () => ref.invalidate(businessSettingsProvider),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Reintentar')),
                ]),
            data: (data) {
              final business =
                  Map<String, dynamic>.from(data['negocio'] as Map);
              final branches =
                  List<Map<String, dynamic>>.from(data['sucursales'] as List);
              String text(Map<String, dynamic>? m, String key) =>
                  (m?[key] as String? ?? '').trim();
              // Una sola tienda: negocio y tienda se muestran una vez. Se usan
              // los datos del negocio y, si alguno falta, el de la tienda.
              final store = branches.isEmpty
                  ? null
                  : branches.firstWhere((b) => b['id'] == current,
                      orElse: () => branches.first);
              String pick(String key) => text(business, key).isNotEmpty
                  ? text(business, key)
                  : text(store, key);
              // El diálogo abre con lo mismo que se ve en pantalla.
              final shown = {
                ...business,
                for (final key in ['nombre', 'direccion', 'telefono'])
                  key: pick(key)
              };
              // Solo si el recibo usa datos distintos se muestran aparte.
              final receipt = [
                for (final key in ['nombre', 'direccion', 'telefono'])
                  if (text(store, key).isNotEmpty &&
                      text(store, key) != pick(key))
                    text(store, key)
              ];
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SoftInset(
                        padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Wrap(
                                        spacing: 10,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                      Text(pick('nombre'),
                                          key: const Key('business-name'),
                                          style: const TextStyle(
                                              fontSize: 19,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: -.2)),
                                      if (store != null)
                                        SoftPill(
                                            store['id'] == current
                                                ? 'Tienda actual'
                                                : 'Activa',
                                            dense: true,
                                            color: context.colors.primaryInk,
                                            icon: Icons.check_circle_rounded),
                                    ])),
                                if (store != null)
                                  IconButton(
                                      tooltip: 'Editar datos del recibo',
                                      key: ValueKey(
                                          'edit-branch-${store['id']}'),
                                      onPressed: () => edit(context, ref,
                                          value: store, branch: true),
                                      icon: const Icon(
                                          Icons.receipt_long_outlined,
                                          size: 20)),
                              ]),
                              const SizedBox(height: 8),
                              SettingsInfoRow(
                                  Icons.place_outlined,
                                  'Dirección',
                                  pick('direccion').isEmpty
                                      ? 'Sin dirección registrada'
                                      : pick('direccion')),
                              SettingsInfoRow(
                                  Icons.phone_outlined,
                                  'Teléfono',
                                  pick('telefono').isEmpty
                                      ? 'Sin teléfono registrado'
                                      : pick('telefono')),
                              const SettingsInfoRow(Icons.payments_outlined,
                                  'Moneda', 'Bolivianos (BOB)'),
                              if (receipt.isNotEmpty)
                                SettingsInfoRow(Icons.receipt_outlined,
                                    'En recibos', receipt.join(' · ')),
                            ])),
                    const SizedBox(height: 14),
                    LayoutBuilder(builder: (context, box) {
                      final note = Text(
                          'Esta instalación administra una sola tienda independiente.',
                          style: TextStyle(
                              fontSize: 12,
                              color: context.colors.textSecondary));
                      final button = FilledButton.tonalIcon(
                          key: const Key('edit-business'),
                          style: FilledButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14))),
                          onPressed: () => edit(context, ref, value: shown),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Editar datos'));
                      // Angosto: el botón pasa debajo de la nota.
                      if (box.maxWidth < 400) {
                        return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              note,
                              const SizedBox(height: 10),
                              Align(
                                  alignment: Alignment.centerRight,
                                  child: button),
                            ]);
                      }
                      return Row(children: [
                        Expanded(child: note),
                        const SizedBox(width: 10),
                        button,
                      ]);
                    }),
                  ]);
            }));
  }
}

class _BusinessDialog extends ConsumerStatefulWidget {
  const _BusinessDialog({this.value, required this.branch});
  final Map<String, dynamic>? value;
  final bool branch;
  @override
  ConsumerState<_BusinessDialog> createState() => _BusinessDialogState();
}

class _BusinessDialogState extends ConsumerState<_BusinessDialog> {
  final form = GlobalKey<FormState>();
  late final name =
      TextEditingController(text: widget.value?['nombre'] as String? ?? '');
  late final address =
      TextEditingController(text: widget.value?['direccion'] as String? ?? '');
  late final phone =
      TextEditingController(text: widget.value?['telefono'] as String? ?? '');
  late bool active = widget.value?['activa'] != false;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    address.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final payload = {
        'nombre': name.text.trim(),
        'direccion': address.text.trim(),
        'telefono': phone.text.trim(),
        if (widget.branch) 'activa': active
      };
      final dio = ref.read(dioProvider);
      if (!widget.branch) {
        await dio.put('/negocio', data: payload);
      } else if (widget.value == null) {
        await dio.post('/negocio/sucursales', data: payload);
      } else {
        await dio.put('/negocio/sucursales/${widget.value!['id']}',
            data: payload);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = friendlyError(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
        canPop: !busy,
        child: AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.all(16),
          title: Text(widget.branch
              ? (widget.value == null ? 'Nueva sucursal' : 'Datos de la tienda')
              : 'Datos del negocio'),
          content: SizedBox(
              width: 480,
              child: Form(
                  key: form,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                            controller: name,
                            maxLength: 150,
                            decoration: const InputDecoration(
                                labelText: 'Nombre', counterText: ''),
                            validator: (v) => v == null || v.trim().isEmpty
                                ? 'Escribe el nombre'
                                : null),
                        const SizedBox(height: 16),
                        TextFormField(
                            controller: address,
                            maxLength: 300,
                            decoration: const InputDecoration(
                                labelText: 'Dirección', counterText: '')),
                        const SizedBox(height: 16),
                        TextFormField(
                            controller: phone,
                            maxLength: 50,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                                labelText: 'Teléfono', counterText: '')),
                        if (widget.branch) ...[
                          const SizedBox(height: 16),
                          const Text(
                              'Estos datos se mostrarán en los recibos de esta tienda.'),
                        ],
                        if (error != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: Text(error!,
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error))),
                      ]))),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: busy ? null : save,
                child: Text(busy ? 'Guardando…' : 'Guardar'))
          ],
        ));
  }
}
