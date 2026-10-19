import 'supplier_dialog.dart';
import 'receive_purchase_dialog.dart';
import '../../../../core/widgets/compact_date_picker.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/business_revision.dart';

class PurchasesScreen extends ConsumerStatefulWidget {
  const PurchasesScreen({super.key});
  @override
  ConsumerState<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends ConsumerState<PurchasesScreen> {
  List<Map<String, dynamic>> _purchases = [], _lots = [];
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    ref.listenManual(businessRevisionProvider, (_, __) => _load());
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final responses = await Future.wait([
        ref.read(dioProvider).get('/compras', queryParameters: {'limit': 100}),
        ref.read(dioProvider).get('/compras/lotes'),
      ]);
      if (!mounted) return;
      _purchases =
          List<Map<String, dynamic>>.from(responses[0].data['data'] as List);
      _lots =
          List<Map<String, dynamic>>.from(responses[1].data['data'] as List);
    } catch (_) {
      _error = 'No se pudieron cargar las compras.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _action(Map<String, dynamic> purchase, String action) async {
    if (_busy) return;
    Map<String, dynamic> payload = {};
    if (action == 'recibir') {
      final lots = await showDialog<List<Map<String, dynamic>>>(
          context: context,
          builder: (_) => ReceivePurchaseDialog(
              items: List<Map<String, dynamic>>.from(
                  purchase['items'] as List? ?? [])));
      if (lots == null || !mounted) return;
      payload = {'lotes': lots};
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(dioProvider)
          .post('/compras/${purchase['id']}/$action', data: payload);
      await _load();
    } on DioException catch (e) {
      if (mounted) {
        setState(() => _error =
            e.response?.data?['error']?['message'] as String? ??
                'No se pudo completar la operación.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
      length: 2,
      child: Column(children: [
        Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Compras',
                      style:
                          TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              final created = await showDialog<bool>(
                                  context: context,
                                  builder: (_) => const _PurchaseDialog());
                              if (created == true && mounted) await _load();
                            },
                      icon: const Icon(Icons.add),
                      label: const Text('Nueva compra')),
                  OutlinedButton.icon(
                      onPressed: () => showDialog(
                          context: context,
                          builder: (_) => const SuppliersDialog()),
                      icon: const Icon(Icons.business_outlined),
                      label: const Text('Proveedores')),
                  IconButton(
                      onPressed: _busy ? null : _load,
                      tooltip: 'Actualizar',
                      icon: const Icon(Icons.refresh)),
                ])),
        if (_error != null)
          Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.error))),
        if (_busy) const LinearProgressIndicator(),
        const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Text(
                'Registra la compra, apruébala y confirma su recepción. El stock ingresa una sola vez al recibir.')),
        const TabBar(
            tabs: [Tab(text: 'Compras'), Tab(text: 'Lotes recibidos')]),
        Expanded(
            child: TabBarView(children: [
          _purchases.isEmpty
              ? const Center(child: Text('Todavía no hay compras registradas.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _purchases.length,
                  itemBuilder: (context, i) {
                    final p = _purchases[i];
                    final status = p['estado'] as String;
                    return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      '${p['numero_factura'] ?? 'Sin factura'} · $status',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold)),
                                  Text(
                                      '${p['proveedor']?['nombre_empresa'] ?? 'Sin proveedor'} · ${p['fecha_compra']}'),
                                  Text('Total: Bs. ${p['total']}'),
                                  if (status == 'BORRADOR')
                                    TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _action(p, 'aprobar'),
                                        child: const Text('Aprobar compra')),
                                  if (status == 'APROBADA')
                                    TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _action(p, 'recibir'),
                                        child: const Text(
                                            'Recibir mercadería e ingresar stock')),
                                ])));
                  }),
          _lots.isEmpty
              ? const Center(
                  child: Text('Los lotes se crean al recibir una compra.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _lots.length,
                  itemBuilder: (context, i) {
                    final l = _lots[i];
                    return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: ListTile(
                            contentPadding: const EdgeInsets.all(16),
                            title: Text(
                                '${l['producto_nombre']} · ${l['codigo']}'),
                            subtitle: Text(
                                'Recibido: ${l['cantidad']} · Saldo: ${l['cantidad_disponible']}\nVencimiento: ${displayDate(l['fecha_vencimiento'] as String?)}${l['saldo_inicial_estimado']==true?'\nSaldo histórico estimado; verifica las unidades físicas.':''}'),
                            trailing: IconButton(
                                tooltip: 'Editar lote y vencimiento',
                                icon: const Icon(Icons.edit_calendar_outlined),
                                onPressed: () async {
                                  final edited = await showDialog<
                                          List<Map<String, dynamic>>>(
                                      context: context,
                                      builder: (_) => ReceivePurchaseDialog(
                                          items: [l], editLot: true));
                                  if (edited == null || !mounted) return;
                                  try {
                                    await ref.read(dioProvider).put(
                                        '/compras/lotes/${l['id']}',
                                        data: {
                                          'codigo': edited.first['codigo'],
                                          'fecha_vencimiento':
                                              edited.first['fecha_vencimiento']
                                        });
                                    if (mounted) await _load();
                                  } catch (_) {
                                    if (mounted) {
                                      setState(() => _error =
                                          'No se pudo actualizar el lote.');
                                    }
                                  }
                                })));
                  }),
        ])),
      ]));
}

class _PurchaseDialog extends ConsumerStatefulWidget {
  const _PurchaseDialog();
  @override
  ConsumerState<_PurchaseDialog> createState() => _PurchaseDialogState();
}

class _PurchaseDialogState extends ConsumerState<_PurchaseDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1'),
      _cost = TextEditingController(),
      _invoice = TextEditingController(),
      _lotCode = TextEditingController();
  String? _expiry;
  List<Map<String, dynamic>> _products = [], _suppliers = [];
  final List<Map<String, dynamic>> _items = [];
  String? _product, _supplier, _error;
  bool _loading = true, _saving = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        ref
            .read(dioProvider)
            .get('/productos', queryParameters: {'limit': 100}),
        ref.read(dioProvider).get('/proveedores')
      ]);
      if (!mounted) return;
      _products = List<Map<String, dynamic>>.from(r[0].data['data'] as List);
      _suppliers = List<Map<String, dynamic>>.from(r[1].data['data'] as List);
    } catch (_) {
      _error = 'No se pudieron cargar los catálogos.';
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
    super.dispose();
  }

  void _add() {
    if (!_form.currentState!.validate()) return;
    final product = _products.firstWhere((p) => p['id'] == _product);
    setState(() => _items.add({
          'producto_id': _product,
          'nombre': product['nombre'],
          'cantidad': double.parse(_quantity.text.replaceAll(',', '.')),
          'precio_unitario': double.parse(_cost.text.replaceAll(',', '.')),
          if (_lotCode.text.trim().isNotEmpty)
            'lote_codigo': _lotCode.text.trim(),
          if (_expiry != null) 'fecha_vencimiento': _expiry
        }));
  }

  Future<void> _save() async {
    if (_items.isEmpty) {
      setState(() => _error = 'Agrega al menos un producto.');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(dioProvider).post('/compras', data: {
        'estado': 'BORRADOR',
        if (_supplier != null) 'proveedor_id': _supplier,
        if (_invoice.text.trim().isNotEmpty)
          'numero_factura': _invoice.text.trim(),
        'items': _items
            .map((i) => {
                  'producto_id': i['producto_id'],
                  'cantidad': i['cantidad'],
                  'precio_unitario': i['precio_unitario'],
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

  String? _positive(String? value) =>
      ((double.tryParse((value ?? '').replaceAll(',', '.')) ?? 0) > 0)
          ? null
          : 'Debe ser mayor que cero';
  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: context.colors.surface,
        title: const Text('Nueva compra en borrador'),
        content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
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
                  decoration: const InputDecoration(
                      labelText: 'Número de factura (opcional)')),
              const SizedBox(height: 16),
              Form(
                  key: _form,
                  child: Column(children: [
                    DropdownButtonFormField<String>(
                        borderRadius: BorderRadius.circular(18),
                        isExpanded: true,
                        decoration:
                            const InputDecoration(labelText: 'Producto'),
                        items: _products
                            .map((p) => DropdownMenuItem(
                                value: p['id'] as String,
                                child: Text(p['nombre'] as String,
                                    overflow: TextOverflow.ellipsis)))
                            .toList(),
                        onChanged: _saving
                            ? null
                            : (v) => setState(() => _product = v),
                        validator: (v) =>
                            v == null ? 'Selecciona un producto' : null),
                    const SizedBox(height: 12),
                    TextFormField(
                        controller: _quantity,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration:
                            const InputDecoration(labelText: 'Cantidad'),
                        validator: _positive),
                    const SizedBox(height: 12),
                    TextFormField(
                        controller: _cost,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'Costo por unidad (Bs.)'),
                        validator: _positive),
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
                    subtitle: Text(
                        '${_items[i]['cantidad']} × Bs. ${_items[i]['precio_unitario']} · Vence: ${displayDate(_items[i]['fecha_vencimiento'] as String?)}'),
                    trailing: IconButton(
                        tooltip: 'Quitar producto',
                        icon: const Icon(Icons.close),
                        onPressed: _saving
                            ? null
                            : () => setState(() => _items.removeAt(i)))),
              const Text(
                  'El stock ingresará después de aprobar y recibir la compra.'),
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
