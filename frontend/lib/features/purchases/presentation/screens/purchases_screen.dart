import 'supplier_dialog.dart';
import 'purchase_dialog.dart';
import 'receive_purchase_dialog.dart';
import '../../../../core/widgets/compact_date_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/parsers.dart';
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
    if (action == 'anular') {
      final reason = await _askCancelReason(purchase);
      if (reason == null || !mounted) return;
      payload = {'motivo': reason};
    }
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

  static const _statusLabels = {
    'BORRADOR': 'Borrador (sin efecto en stock)',
    'APROBADA': 'Aprobada, pendiente de recibir',
    'CONFIRMADA': 'Recibida',
    'ANULADA': 'Anulada',
  };

  String _line(Map item) {
    final product = item['producto'] as Map?;
    final name = product == null
        ? 'Producto'
        : '${product['nombre']}${product['presentacion'] == null ? '' : ' ${product['presentacion']}'}';
    final unit = (product?['unidad_medida'] as Map?)?['simbolo'] ?? '';
    final quantity = fmtQuantity(item['cantidad']);
    final pack = item['presentacion_cantidad'] == null
        ? ''
        : ' (${fmtQuantity(item['presentacion_cantidad'])} ${item['presentacion_nombre'] ?? 'paquete'} × ${fmtQuantity(item['unidades_por_presentacion'])})';
    final cost = item['costo_unitario'] ?? item['precio_unitario'];
    return '$name: $quantity $unit$pack · Bs. ${fmtMoney(cost)} c/u · Bs. ${fmtMoney(item['subtotal'])}';
  }

  Future<String?> _askCancelReason(Map<String, dynamic> purchase) {
    final ctrl = TextEditingController();
    final received = purchase['estado'] == 'CONFIRMADA';
    return showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, setLocal) => AlertDialog(
                  title: const Text('Anular compra'),
                  content: SizedBox(
                      width: 420,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(received
                            ? 'La compra ya ingresó al stock. Se registrará un movimiento de salida que la compensa; el historial se conserva. Solo es posible si sus unidades no se vendieron ni ajustaron.'
                            : 'La compra no ingresó al stock. Quedará anulada en el historial.'),
                        const SizedBox(height: 12),
                        TextField(
                            key: const Key('purchase-cancel-reason'),
                            controller: ctrl,
                            autofocus: true,
                            maxLength: 500,
                            minLines: 2,
                            maxLines: 3,
                            onChanged: (_) => setLocal(() {}),
                            decoration: const InputDecoration(
                                labelText: 'Motivo de la anulación *')),
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancelar')),
                    FilledButton(
                        key: const Key('purchase-cancel-confirm'),
                        onPressed: ctrl.text.trim().length < 5
                            ? null
                            : () => Navigator.pop(ctx, ctrl.text.trim()),
                        child: const Text('Anular compra')),
                  ],
                )));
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
                  FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              final created = await showDialog<bool>(
                                  context: context,
                                  builder: (_) => const PurchaseDialog());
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
                'Un borrador no modifica el stock. Apruébalo y confirma la recepción: las unidades y el costo ingresan una sola vez, al recibir.')),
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
                                      '${p['numero_factura'] ?? 'Sin comprobante'} · ${_statusLabels[status] ?? status}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold)),
                                  Text(
                                      '${p['proveedor']?['nombre_empresa'] ?? 'Sin proveedor'} · ${p['fecha_compra']}'),
                                  for (final item
                                      in p['items'] as List? ?? const [])
                                    Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(_line(item as Map),
                                            style: TextStyle(
                                                fontSize: 13,
                                                color: context
                                                    .colors.textSecondary))),
                                  Text('Total: Bs. ${fmtMoney(p['total'])}'),
                                  if (status == 'ANULADA' &&
                                      p['motivo_anulacion'] != null)
                                    Text(
                                        'Motivo de anulación: ${p['motivo_anulacion']}',
                                        style: const TextStyle(
                                            color: AppColors.error)),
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
                                  if (status != 'ANULADA')
                                    TextButton(
                                        key: Key('purchase-cancel-${p['id']}'),
                                        style: TextButton.styleFrom(
                                            foregroundColor: AppColors.error),
                                        onPressed: _busy
                                            ? null
                                            : () => _action(p, 'anular'),
                                        child: const Text('Anular compra')),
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
                                '${l['producto_nombre']}${l['producto_presentacion'] == null ? '' : ' ${l['producto_presentacion']}'} · ${l['codigo']}'),
                            subtitle: Text(
                                'Recibido: ${l['cantidad']} · Saldo: ${l['cantidad_disponible']}\nVencimiento: ${displayDate(l['fecha_vencimiento'] as String?)}${l['saldo_inicial_estimado'] == true ? '\nSaldo histórico estimado; verifica las unidades físicas.' : ''}'),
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
