import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/barcode_input.dart';

/// Crea la ficha de un producto desde una compra. La API rechaza nombres con
/// el mismo tamaño y códigos de barras repetidos, así no se duplican fichas.
/// El costo no se pide: lo fija la compra que se está registrando.
class QuickProductDialog extends ConsumerStatefulWidget {
  const QuickProductDialog({super.key, this.initialName, this.initialBarcode});
  final String? initialName, initialBarcode;
  @override
  ConsumerState<QuickProductDialog> createState() => _QuickProductDialogState();
}

class _QuickProductDialogState extends ConsumerState<QuickProductDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initialName ?? '');
  late final _barcode = TextEditingController(text: widget.initialBarcode ?? '');
  final _size = TextEditingController(), _price = TextEditingController();
  List<Map<String, dynamic>> _units = [], _categories = [];
  int? _unit, _category;
  bool _loading = true, _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _barcode, _size, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final dio = ref.read(dioProvider);
      final r = await Future.wait(
          [dio.get(ApiConstants.unidades), dio.get(ApiConstants.categorias)]);
      if (!mounted) return;
      setState(() {
        _units = List<Map<String, dynamic>>.from(r[0].data['data'] as List);
        _categories = List<Map<String, dynamic>>.from(r[1].data['data'] as List);
        if (_units.isNotEmpty) _unit = (_units.first['id'] as num).toInt();
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'No se pudieron cargar unidades y categorías.';
        });
      }
    }
  }

  double? _number(String? text) =>
      double.tryParse((text ?? '').trim().replaceAll(',', '.'));

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _unit == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final code = normalizeProductBarcode(_barcode.text);
      final r = await ref.read(dioProvider).post(ApiConstants.productos, data: {
        'nombre': _name.text.trim(),
        'presentacion': _size.text.trim().isEmpty ? null : _size.text.trim(),
        'codigo_barras': code.isEmpty ? null : code,
        'unidad_medida_id': _unit,
        'categoria_id': _category,
        'precio_venta': _number(_price.text),
      });
      ref.read(businessRevisionProvider.notifier).changed();
      if (mounted) {
        Navigator.pop(context, Map<String, dynamic>.from(r.data['data'] as Map));
      }
    } on DioException catch (e) {
      if (mounted) {
        setState(() => _error =
            e.response?.data?['error']?['message'] as String? ??
                'No se pudo crear el producto.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nuevo producto'),
      content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
              child: Form(
                  key: _form,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (_loading) const LinearProgressIndicator(),
                    if (_error != null)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(_error!,
                              key: const Key('quick-product-error'),
                              style: const TextStyle(color: AppColors.error))),
                    TextFormField(
                        key: const Key('quick-product-name'),
                        controller: _name,
                        autofocus: true,
                        maxLength: 200,
                        decoration: const InputDecoration(
                            labelText: 'Nombre *', counterText: ''),
                        validator: (v) =>
                            (v ?? '').trim().isEmpty ? 'Requerido' : null),
                    const SizedBox(height: 12),
                    TextFormField(
                        key: const Key('quick-product-size'),
                        controller: _size,
                        maxLength: 60,
                        decoration: const InputDecoration(
                            labelText: 'Tamaño o contenido',
                            hintText: 'Ej.: 2 L, 500 ml',
                            counterText: '',
                            helperText: 'Cada tamaño es un producto distinto.')),
                    const SizedBox(height: 12),
                    TextFormField(
                        key: const Key('quick-product-barcode'),
                        controller: _barcode,
                        validator: validateProductBarcode,
                        decoration: const InputDecoration(
                            labelText: 'Código de barras',
                            prefixIcon: Icon(Icons.barcode_reader))),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                        key: ValueKey('quick-unit-$_unit-${_units.length}'),
                        initialValue: _unit,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Unidad base de inventario y venta *'),
                        items: _units
                            .map((u) => DropdownMenuItem(
                                value: (u['id'] as num).toInt(),
                                child: Text('${u['nombre']} (${u['simbolo']})')))
                            .toList(),
                        onChanged: (v) => setState(() => _unit = v),
                        validator: (v) => v == null ? 'Requerido' : null),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                        key: ValueKey('quick-category-${_categories.length}'),
                        initialValue: _category,
                        isExpanded: true,
                        decoration:
                            const InputDecoration(labelText: 'Categoría'),
                        items: [
                          const DropdownMenuItem(
                              value: null, child: Text('Sin categoría')),
                          ..._categories.map((c) => DropdownMenuItem(
                              value: (c['id'] as num).toInt(),
                              child: Text(c['nombre'] as String)))
                        ],
                        onChanged: (v) => setState(() => _category = v)),
                    const SizedBox(height: 12),
                    TextFormField(
                        key: const Key('quick-product-price'),
                        controller: _price,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'Precio de venta *',
                            prefixText: 'Bs. ',
                            helperText:
                                'El costo se toma de esta compra; no hace falta escribirlo aquí.',
                            helperMaxLines: 2),
                        validator: (v) => (_number(v) ?? -1) < 0
                            ? 'Escribe un precio válido'
                            : null),
                  ])))),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
            key: const Key('quick-product-save'),
            onPressed: _saving || _loading ? null : _save,
            child: Text(_saving ? 'Creando…' : 'Crear producto')),
      ],
    );
  }
}
