import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/parsers.dart';
import '../../../../core/widgets/barcode_input.dart';
import '../../../../core/widgets/compact_date_picker.dart';
import 'supplier_dialog.dart';
import 'quick_product_dialog.dart';

/// Same limits the API enforces (backend/src/modules/compras/purchase-rules.ts).
const double maxPurchaseUnitCost = 100000;
const double maxPurchaseQuantity = 100000;
const double maxPurchasePackCost = 10000000;
const _wholeUnits = {'und', 'unidad', 'cja', 'caja', 'doc', 'docena', 'pza', 'pieza', 'paq', 'paquete'};

/// Accepts "12,5" or "12.5". Returns null for empty or invalid text.
double? parseDecimalInput(String? text) {
  final value = (text ?? '').trim().replaceAll(' ', '');
  if (value.isEmpty || !RegExp(r'^\d+([.,]\d+)?$').hasMatch(value)) return null;
  return double.tryParse(value.replaceAll(',', '.'));
}

bool _hasAtMostDecimals(String text, int decimals) {
  final parts = text.trim().replaceAll(',', '.').split('.');
  return parts.length < 2 || parts[1].length <= decimals;
}

int toCentsValue(num value) => (value * 100).round();
int toMilliValue(num value) => (value * 1000).round();

/// Half-up rounding of quantity × unit cost, in cents (no float additions).
int lineSubtotalCents(int quantityMilli, int unitCents) =>
    (quantityMilli * unitCents * 2 + 1000) ~/ 2000;

/// Presentación de compra → unidades base y costo por unidad.
/// 2 paquetes de 12 a Bs. 60 → 24 unidades, Bs. 120,00, Bs. 5,0000 por unidad.
/// Devuelve null si las unidades no resultan en milésimas exactas.
({int unitsMilli, int subtotalCents, double unitCost})? packConversion(
    int packsMilli, int unitsPerPackMilli, int packCents) {
  final product = packsMilli * unitsPerPackMilli;
  if (product <= 0 || product % 1000 != 0) return null;
  final unitsMilli = product ~/ 1000;
  final subtotal = lineSubtotalCents(packsMilli, packCents);
  return (
    unitsMilli: unitsMilli,
    subtotalCents: subtotal,
    unitCost: ((subtotal * 100000 / unitsMilli).round()) / 10000
  );
}

String productDisplayName(Map<String, dynamic> product) =>
    '${product['nombre_completo'] ?? product['nombre'] ?? ''}';

String formatCents(int cents) {
  final whole = cents ~/ 100, fraction = (cents % 100).toString().padLeft(2, '0');
  return '$whole,$fraction';
}

/// Reference purchase cost as text for the cost field; null when missing.
String? referenceCostText(Map<String, dynamic> product) {
  final cost = product['ultimo_costo'] ?? product['precio_compra'] ?? product['precio_costo'];
  if (cost == null || toDouble(cost) <= 0) return null;
  return formatCents(toCentsValue(toDouble(cost)));
}

bool productRequiresWholeQuantity(Map<String, dynamic> product) {
  final unit = product['unidad_medida'];
  if (unit is! Map) return false;
  return _wholeUnits.contains('${unit['simbolo'] ?? ''}'.trim().toLowerCase()) ||
      _wholeUnits.contains('${unit['nombre'] ?? ''}'.trim().toLowerCase());
}

class PurchaseDialog extends ConsumerStatefulWidget {
  const PurchaseDialog({super.key});
  @override
  ConsumerState<PurchaseDialog> createState() => _PurchaseDialogState();
}

class _PurchaseDialogState extends ConsumerState<PurchaseDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1'),
      _cost = TextEditingController(),
      _invoice = TextEditingController(),
      _lotCode = TextEditingController(),
      _packName = TextEditingController(text: 'Paquete'),
      _packCount = TextEditingController(text: '1'),
      _packUnits = TextEditingController(),
      _packCost = TextEditingController();
  // false: unidades sueltas y costo por unidad. true: paquetes o cajas.
  bool _byPack = false;
  TextEditingController? _productText;
  String? _expiry;
  List<Map<String, dynamic>> _suppliers = [];
  final List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _product;
  String? _supplier, _error, _costNotice, _productError;
  // Product whose reference cost is in the cost field (survives search typing).
  Object? _costProductId;
  bool _loading = true, _saving = false, _costEdited = false;
  int _searchSerial = 0;

  @override
  void initState() {
    super.initState();
    for (final c in [_quantity, _cost, _packCount, _packUnits, _packCost]) {
      c.addListener(_refresh);
    }
    _load();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final r = await ref.read(dioProvider).get('/proveedores');
      if (!mounted) return;
      _suppliers = List<Map<String, dynamic>>.from(r.data['data'] as List);
    } catch (_) {
      _error = 'No se pudieron cargar los proveedores.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _quantity.dispose();
    _cost.dispose();
    _invoice.dispose();
    _lotCode.dispose();
    for (final c in [_packName, _packCount, _packUnits, _packCost]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<Iterable<Map<String, dynamic>>> _searchProducts(String text) async {
    final serial = ++_searchSerial;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (serial != _searchSerial) return const [];
    try {
      final r = await ref.read(dioProvider).get(ApiConstants.productos,
          queryParameters: {
            if (text.trim().isNotEmpty) 'search': text.trim(),
            'limit': 20
          });
      if (serial != _searchSerial) return const [];
      return List<Map<String, dynamic>>.from(r.data['data'] as List);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _scan(String raw) async {
    final code = normalizeProductBarcode(raw);
    if (code.isEmpty || validateProductBarcode(code) != null) return;
    try {
      final r = await ref.read(dioProvider).get(
          '${ApiConstants.productos}/barcode/${Uri.encodeComponent(code)}');
      final data = r.data['data'];
      if (data is Map && mounted) _selectProduct(Map<String, dynamic>.from(data));
    } on DioException {
      if (mounted) {
        setState(() => _productError = 'No se encontró un producto activo con ese código; elige uno de la lista.');
      }
    }
  }

  /// A new product always brings its own reference cost. Re-selecting the same
  /// product keeps a cost the user already edited.
  void _selectProduct(Map<String, dynamic> product) {
    final changed = _costProductId != product['id'];
    setState(() {
      _product = product;
      _costProductId = product['id'];
      _productError = null;
      _productText?.text = productDisplayName(product);
      if (changed || !_costEdited) {
        final reference = referenceCostText(product);
        _cost.text = reference ?? '';
        _costEdited = false;
        _costNotice = reference == null
            ? 'Este producto todavía no tiene costo registrado. Ingresa el de esta compra.'
            : null;
      }
    });
    if (changed) _suggestPresentation(product['id']);
  }

  /// Propone la presentación de la última compra del producto (si la hubo).
  Future<void> _suggestPresentation(Object? productId) async {
    try {
      final r = await ref
          .read(dioProvider)
          .get('${ApiConstants.compras}/ultima-presentacion/$productId');
      final last = r.data['data'];
      if (!mounted || _costProductId != productId || last is! Map) return;
      if (last['unidades_por_presentacion'] == null) return;
      setState(() {
        _byPack = true;
        _packName.text = last['presentacion_nombre'] as String? ?? 'Paquete';
        _packUnits.text = fmtQuantity(last['unidades_por_presentacion']);
        _packCost.text =
            formatCents(toCentsValue(toDouble(last['costo_presentacion'])));
      });
    } catch (_) {/* sin sugerencia */}
  }

  Future<void> _createProduct() async {
    final typed = _productText?.text.trim() ?? '';
    final isCode = RegExp(r'^\d{6,}$').hasMatch(typed);
    final created = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => QuickProductDialog(
            initialName: isCode ? null : typed,
            initialBarcode: isCode ? typed : null));
    if (created != null && mounted) _selectProduct(created);
  }

  String? _positiveError(String? value, {int decimals = 3, bool whole = false}) {
    final number = parseDecimalInput(value);
    if (number == null || number <= 0) return 'Debe ser mayor que cero';
    if (number > maxPurchaseQuantity) return 'Máximo $maxPurchaseQuantity';
    if (!_hasAtMostDecimals(value!, decimals)) return 'Máximo $decimals decimales';
    if (whole && toMilliValue(number) % 1000 != 0) return 'Debe ser un número entero';
    return null;
  }

  String? _packCostError(String? value) {
    final cost = parseDecimalInput(value);
    if (cost == null) return 'Ingresa el costo por presentación';
    if (cost > maxPurchasePackCost) return 'Costo demasiado alto';
    if (!_hasAtMostDecimals(value!, 2)) return 'Máximo 2 decimales';
    return null;
  }

  /// Conversión de la línea que se está escribiendo; null si aún no es válida.
  ({int unitsMilli, int subtotalCents, double unitCost})? get _packDraft {
    if (_positiveError(_packCount.text) != null ||
        _positiveError(_packUnits.text) != null ||
        _packCostError(_packCost.text) != null) {
      return null;
    }
    return packConversion(
        toMilliValue(parseDecimalInput(_packCount.text)!),
        toMilliValue(parseDecimalInput(_packUnits.text)!),
        toCentsValue(parseDecimalInput(_packCost.text)!));
  }

  String get _unitSymbol {
    final unit = _product?['unidad_medida'];
    return unit is Map ? '${unit['simbolo'] ?? ''}' : '${unit ?? ''}';
  }

  String? _quantityError(String? value) {
    final quantity = parseDecimalInput(value);
    if (quantity == null || quantity <= 0) return 'Debe ser mayor que cero';
    if (quantity > maxPurchaseQuantity) return 'Máximo $maxPurchaseQuantity';
    if (!_hasAtMostDecimals(value!, 3)) return 'Máximo 3 decimales';
    if (_product != null &&
        productRequiresWholeQuantity(_product!) &&
        toMilliValue(quantity) % 1000 != 0) {
      return 'Este producto se compra por unidades enteras';
    }
    return null;
  }

  String? _costError(String? value) {
    final cost = parseDecimalInput(value);
    if (cost == null) return 'Ingresa el costo por unidad';
    if (cost > maxPurchaseUnitCost) return 'Máximo Bs. ${formatCents(toCentsValue(maxPurchaseUnitCost))}';
    if (!_hasAtMostDecimals(value!, 2)) return 'Máximo 2 decimales';
    return null;
  }

  int? get _draftSubtotalCents {
    if (_quantityError(_quantity.text) != null || _costError(_cost.text) != null) return null;
    return lineSubtotalCents(toMilliValue(parseDecimalInput(_quantity.text)!),
        toCentsValue(parseDecimalInput(_cost.text)!));
  }

  int get _totalCents => _items.fold(0, (sum, i) => sum + (i['subtotal_cents'] as int));

  void _add() {
    if (_product == null) {
      setState(() => _productError = 'Selecciona un producto');
      return;
    }
    if (!_form.currentState!.validate()) return;
    final pack = _byPack ? _packDraft : null;
    if (_byPack && pack == null) {
      setState(() => _error =
          'Las unidades por presentación no resultan en una cantidad válida.');
      return;
    }
    if (pack != null &&
        productRequiresWholeQuantity(_product!) &&
        pack.unitsMilli % 1000 != 0) {
      setState(() => _error = 'Este producto se compra por unidades enteras.');
      return;
    }
    final quantityMilli =
        pack?.unitsMilli ?? toMilliValue(parseDecimalInput(_quantity.text)!);
    final unitCents = pack != null
        ? (pack.unitCost * 100).round()
        : toCentsValue(parseDecimalInput(_cost.text)!);
    final lot = _lotCode.text.trim();
    final duplicate = _items.any((i) =>
        i['producto_id'] == _product!['id'] &&
        '${i['lote_codigo'] ?? ''}'.toLowerCase() == lot.toLowerCase() &&
        i['fecha_vencimiento'] == _expiry);
    if (duplicate) {
      setState(() => _error =
          'Ese producto con el mismo lote ya está en la compra. Quítalo para cambiarlo.');
      return;
    }
    setState(() {
      _error = null;
      _items.add({
        'producto_id': _product!['id'],
        'nombre': productDisplayName(_product!),
        'unidad': _unitSymbol,
        'cantidad_milli': quantityMilli,
        'precio_cents': unitCents,
        'subtotal_cents':
            pack?.subtotalCents ?? lineSubtotalCents(quantityMilli, unitCents),
        if (pack != null) ...{
          'presentacion_nombre': _packName.text.trim().isEmpty
              ? 'Paquete'
              : _packName.text.trim(),
          'presentacion_milli': toMilliValue(parseDecimalInput(_packCount.text)!),
          'unidades_presentacion_milli':
              toMilliValue(parseDecimalInput(_packUnits.text)!),
          'costo_presentacion_cents':
              toCentsValue(parseDecimalInput(_packCost.text)!),
          'costo_unitario': pack.unitCost,
        },
        if (lot.isNotEmpty) 'lote_codigo': lot,
        if (_expiry != null) 'fecha_vencimiento': _expiry
      });
      _product = null;
      _productText?.clear();
      _quantity.text = '1';
      _cost.clear();
      _packCount.text = '1';
      _packUnits.clear();
      _packCost.clear();
      _packName.text = 'Paquete';
      _byPack = false;
      _lotCode.clear();
      _expiry = null;
      _costEdited = false;
      _costProductId = null;
      _costNotice = null;
    });
  }

  Future<void> _save() async {
    if (_items.isEmpty) {
      setState(() => _error = 'Agrega al menos un producto.');
      return;
    }
    setState(() => _saving = true);
    try {
      // Only quantities and unit costs travel; the API computes all totals.
      await ref.read(dioProvider).post('/compras', data: {
        'estado': 'BORRADOR',
        if (_supplier != null) 'proveedor_id': _supplier,
        if (_invoice.text.trim().isNotEmpty)
          'numero_factura': _invoice.text.trim(),
        'items': _items
            .map((i) => {
                  'producto_id': i['producto_id'],
                  // Con presentación viajan paquetes, unidades por paquete y
                  // costo por paquete; la API calcula unidades y costo unitario.
                  if (i['presentacion_milli'] != null) ...{
                    'presentacion_nombre': i['presentacion_nombre'],
                    'presentacion_cantidad':
                        (i['presentacion_milli'] as int) / 1000,
                    'unidades_por_presentacion':
                        (i['unidades_presentacion_milli'] as int) / 1000,
                    'costo_presentacion':
                        (i['costo_presentacion_cents'] as int) / 100,
                  } else ...{
                    'cantidad': (i['cantidad_milli'] as int) / 1000,
                    'precio_unitario': (i['precio_cents'] as int) / 100,
                  },
                  if (i['lote_codigo'] != null) 'lote_codigo': i['lote_codigo'],
                  if (i['fecha_vencimiento'] != null)
                    'fecha_vencimiento': i['fecha_vencimiento']
                })
            .toList(),
      });
      if (mounted) Navigator.pop(context, true);
    } on DioException catch (e) {
      if (mounted) {
        setState(() => _error =
            e.response?.data?['error']?['message'] as String? ??
                'No se pudo guardar.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = _byPack ? _packDraft?.subtotalCents : _draftSubtotalCents;
    final pack = _byPack ? _packDraft : null;
    return AlertDialog(
      backgroundColor: context.colors.surface,
      title: const Text('Nueva compra en borrador'),
      content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            DropdownButtonFormField<String>(
                borderRadius: BorderRadius.circular(18),
                isExpanded: true,
                decoration:
                    const InputDecoration(labelText: 'Proveedor (opcional)'),
                key: ValueKey(_supplier),
                initialValue: _supplier,
                items: _suppliers
                    .map((p) => DropdownMenuItem(
                        value: p['id'] as String,
                        child: Text(p['nombre_empresa'] as String,
                            overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged:
                    _saving ? null : (v) => setState(() => _supplier = v)),
            Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                    icon: const Icon(Icons.add_business_outlined),
                    label: const Text('Nuevo proveedor'),
                    onPressed: _saving
                        ? null
                        : () async {
                            final created =
                                await showDialog<Map<String, dynamic>>(
                                    context: context,
                                    builder: (_) => const SupplierDialog());
                            if (created != null && mounted) {
                              setState(() {
                                _suppliers.add(created);
                                _supplier = created['id'] as String;
                              });
                            }
                          })),
            const SizedBox(height: 8),
            TextField(
                controller: _invoice,
                maxLength: 50,
                decoration: const InputDecoration(
                    labelText: 'Comprobante o factura (opcional)', counterText: '')),
            const SizedBox(height: 16),
            Form(
                key: _form,
                child: Column(children: [
                  Autocomplete<Map<String, dynamic>>(
                      displayStringForOption: productDisplayName,
                      optionsBuilder: (value) => _searchProducts(value.text),
                      onSelected: _selectProduct,
                      fieldViewBuilder: (context, controller, focus, submit) {
                        _productText = controller;
                        return BarcodeInputBoundary(
                            controller: controller,
                            onScan: _scan,
                            child: TextField(
                                key: const Key('purchase-product'),
                                controller: controller,
                                focusNode: focus,
                                enabled: !_saving,
                                onSubmitted: (text) {
                                  if (_product == null) submit();
                                  if (_product == null) _scan(text);
                                },
                                onChanged: (text) {
                                  if (_product != null && text != productDisplayName(_product!)) {
                                    setState(() => _product = null);
                                  }
                                },
                                decoration: InputDecoration(
                                    labelText: 'Producto (nombre o código de barras)',
                                    prefixIcon: const Icon(Icons.search),
                                    errorText: _productError)));
                      }),
                  Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                          key: const Key('purchase-new-product'),
                          onPressed: _saving ? null : _createProduct,
                          icon: const Icon(Icons.add_box_outlined, size: 18),
                          label: const Text('¿No existe? Crear producto'))),
                  SegmentedButton<bool>(
                      key: const Key('purchase-mode'),
                      segments: const [
                        ButtonSegment(
                            value: false,
                            label: Text('Por unidad'),
                            icon: Icon(Icons.looks_one_outlined)),
                        ButtonSegment(
                            value: true,
                            label: Text('Por paquete o caja'),
                            icon: Icon(Icons.inventory_2_outlined)),
                      ],
                      selected: {_byPack},
                      onSelectionChanged: _saving
                          ? null
                          : (v) => setState(() => _byPack = v.first)),
                  if (!_byPack) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                      key: const Key('purchase-quantity'),
                      controller: _quantity,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Cantidad'),
                      validator: _quantityError),
                  const SizedBox(height: 12),
                  TextFormField(
                      key: const Key('purchase-cost'),
                      controller: _cost,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => _costEdited = true,
                      decoration: InputDecoration(
                          labelText: 'Costo por unidad (Bs.)',
                          helperText: _costNotice,
                          helperMaxLines: 2,
                          helperStyle: TextStyle(color: AppColors.warning)),
                      validator: _costError),
                  ] else ...[
                    const SizedBox(height: 12),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                          flex: 3,
                          child: TextFormField(
                              key: const Key('purchase-pack-name'),
                              controller: _packName,
                              maxLength: 60,
                              decoration: const InputDecoration(
                                  labelText: 'Presentación',
                                  hintText: 'Paquete, caja…',
                                  counterText: ''))),
                      const SizedBox(width: 8),
                      Expanded(
                          flex: 2,
                          child: TextFormField(
                              key: const Key('purchase-pack-count'),
                              controller: _packCount,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText: 'Cantidad'),
                              validator: (v) => _positiveError(v, whole: true))),
                    ]),
                    const SizedBox(height: 12),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                          child: TextFormField(
                              key: const Key('purchase-pack-units'),
                              controller: _packUnits,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: InputDecoration(
                                  labelText: 'Unidades por presentación',
                                  suffixText: _unitSymbol),
                              validator: _positiveError)),
                      const SizedBox(width: 8),
                      Expanded(
                          child: TextFormField(
                              key: const Key('purchase-pack-cost'),
                              controller: _packCost,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText: 'Costo por presentación',
                                  prefixText: 'Bs. '),
                              validator: _packCostError)),
                    ]),
                    if (pack != null)
                      Container(
                          key: const Key('purchase-pack-summary'),
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                              color: context.colors.primary50,
                              borderRadius: BorderRadius.circular(10)),
                          child: Text(
                              'Ingresarán ${fmtQuantity(pack.unitsMilli / 1000)} $_unitSymbol · Costo por unidad: Bs. ${pack.unitCost.toStringAsFixed(pack.unitCost * 100 == (pack.unitCost * 100).roundToDouble() ? 2 : 4).replaceAll('.', ',')}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600))),
                  ],
                  if (draft != null)
                    Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('Subtotal: Bs. ${formatCents(draft)}',
                                key: const Key('purchase-draft-subtotal')))),
                  const SizedBox(height: 12),
                  TextField(
                      controller: _lotCode,
                      maxLength: 80,
                      decoration: const InputDecoration(
                          labelText: 'Código de lote (opcional)')),
                  ExpiryDateField(
                      value: _expiry,
                      onChanged: (v) => setState(() => _expiry = v)),
                  const SizedBox(height: 8),
                  TextButton.icon(
                      onPressed: _saving ? null : _add,
                      icon: const Icon(Icons.add),
                      label: const Text('Agregar producto')),
                ])),
            for (var i = 0; i < _items.length; i++)
              ListTile(
                  title: Text(_items[i]['nombre'] as String),
                  subtitle: Text(_items[i]['presentacion_milli'] != null
                      ? '${fmtQuantity((_items[i]['presentacion_milli'] as int) / 1000)} ${_items[i]['presentacion_nombre']} × ${fmtQuantity((_items[i]['unidades_presentacion_milli'] as int) / 1000)} = ${fmtQuantity((_items[i]['cantidad_milli'] as int) / 1000)} ${_items[i]['unidad']} · Bs. ${formatCents(_items[i]['costo_presentacion_cents'] as int)} c/u = Bs. ${formatCents(_items[i]['subtotal_cents'] as int)} · Vence: ${displayDate(_items[i]['fecha_vencimiento'] as String?)}'
                      : '${fmtQuantity((_items[i]['cantidad_milli'] as int) / 1000)} × Bs. ${formatCents(_items[i]['precio_cents'] as int)} = Bs. ${formatCents(_items[i]['subtotal_cents'] as int)} · Vence: ${displayDate(_items[i]['fecha_vencimiento'] as String?)}'),
                  trailing: IconButton(
                      tooltip: 'Quitar producto',
                      icon: const Icon(Icons.close),
                      onPressed: _saving
                          ? null
                          : () => setState(() => _items.removeAt(i)))),
            if (_items.isNotEmpty)
              Align(
                  alignment: Alignment.centerRight,
                  child: Text('Total: Bs. ${formatCents(_totalCents)}',
                      key: const Key('purchase-total'),
                      style: const TextStyle(fontWeight: FontWeight.w700))),
            const Text(
                'Guardar el borrador no modifica el stock. Las unidades ingresan una sola vez, al recibir la compra aprobada.'),
          ]))),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
            onPressed: _saving || _loading ? null : _save,
            child: Text(_saving ? 'Guardando…' : 'Guardar borrador'))
      ],
    );
  }
}
