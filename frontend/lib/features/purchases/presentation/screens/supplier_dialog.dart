import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/utils/error_handler.dart';

class SupplierDialog extends ConsumerStatefulWidget {
  const SupplierDialog({super.key, this.supplier});
  final Map<String, dynamic>? supplier;
  @override
  ConsumerState<SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends ConsumerState<SupplierDialog> {
  final _form = GlobalKey<FormState>();
  final _fields = <String, TextEditingController>{};
  bool _saving = false;
  String? _error;
  static const labels = {
    'nombre_empresa': 'Nombre del proveedor *',
    'nit_ruc': 'NIT (opcional)',
    'contacto': 'Persona de contacto',
    'telefono': 'Teléfono',
    'email': 'Correo electrónico',
    'direccion': 'Dirección'
  };
  @override
  void initState() {
    super.initState();
    for (final key in labels.keys) {
      _fields[key] =
          TextEditingController(text: widget.supplier?[key]?.toString() ?? '');
    }
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final body = <String,dynamic>{for(final e in _fields.entries) e.key: e.value.text.trim().isEmpty ? null : e.value.text.trim()};
      final dio = ref.read(dioProvider);
      final r = widget.supplier == null
          ? await dio.post('/proveedores', data: body)
          : await dio.put('/proveedores/${widget.supplier!['id']}', data: body);
      if (mounted) {
        Navigator.pop(
            context, Map<String, dynamic>.from(r.data['data'] as Map));
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          scrollable: true,
          title: Text(
              widget.supplier == null ? 'Nuevo proveedor' : 'Editar proveedor'),
          content: SizedBox(
              width: 440,
              child: Form(
                  key: _form,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (_error != null)
                      Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    for (final e in labels.entries)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: TextFormField(
                            controller: _fields[e.key],
                            decoration: InputDecoration(labelText: e.value),
                            enabled: !_saving,
                            maxLength: e.key == 'nombre_empresa'
                                ? 150
                                : e.key == 'nit_ruc' || e.key == 'telefono'
                                    ? 20
                                    : e.key == 'contacto'
                                        ? 100
                                        : null,
                            keyboardType: e.key == 'email'
                                ? TextInputType.emailAddress
                                : e.key == 'telefono'
                                    ? TextInputType.phone
                                    : TextInputType.text,
                            validator: (v) {
                              if (e.key == 'nombre_empresa' &&
                                  (v ?? '').trim().isEmpty) {
                                return 'Escribe el nombre';
                              }
                              if (e.key == 'email' &&
                                  (v ?? '').isNotEmpty &&
                                  !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                      .hasMatch(v!)) {
                                return 'Correo no válido';
                              }
                              return null;
                            },
                          )),
                  ]))),
          actions: [
            TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Guardando…' : 'Guardar proveedor'))
          ]);
}

class SuppliersDialog extends ConsumerStatefulWidget {
  const SuppliersDialog({super.key});
  @override
  ConsumerState<SuppliersDialog> createState() => _SuppliersDialogState();
}

class _SuppliersDialogState extends ConsumerState<SuppliersDialog> {
  List<Map<String, dynamic>> _suppliers = [];
  String? _error;
  bool _loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await ref.read(dioProvider).get('/proveedores');
      if (mounted) {
        setState(() => _suppliers =
            List<Map<String, dynamic>>.from(r.data['data'] as List));
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([Map<String, dynamic>? supplier]) async {
    final r = await showDialog<Map<String, dynamic>>(
        context: context, builder: (_) => SupplierDialog(supplier: supplier));
    if (r != null && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('Proveedores'),
          content: SizedBox(
              width: 500,
              height: 340,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Text(_error!)
                      : ListView(children: [
                          if (_suppliers.isEmpty)
                            const Text('Añade tu primer proveedor.'),
                          for (final s in _suppliers)
                            ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text('${s['nombre_empresa']}'),
                                subtitle: Text(
                                    '${s['telefono'] ?? s['email'] ?? 'Sin contacto registrado'}'),
                                trailing: IconButton(
                                    tooltip: 'Editar proveedor',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () => _edit(s))),
                        ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cerrar')),
            FilledButton.icon(
                onPressed: () => _edit(),
                icon: const Icon(Icons.add),
                label: const Text('Nuevo proveedor'))
          ]);
}
