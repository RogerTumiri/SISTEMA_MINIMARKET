import 'dart:async';
import '../../../../core/utils/parsers.dart';
import '../../../../core/widgets/product_card.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/widgets/expiry_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_handler.dart';

/// Página de existencias: stock en unidad base, mínimo y estado.
typedef StockQuery = ({String search, String? estado, int page});

final inventoryStockProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, StockQuery>((ref, query) async {
  ref.watch(businessRevisionProvider);
  final resp = await ref
      .watch(dioProvider)
      .get('${ApiConstants.inventario}/existencias', queryParameters: {
    'page': query.page,
    'limit': 50,
    if (query.search.isNotEmpty) 'search': query.search,
    if (query.estado != null) 'estado': query.estado,
  });
  return Map<String, dynamic>.from(resp.data as Map);
});

/// Kardex general: movimientos con signo, causa, usuario y referencia.
typedef MovementQuery = ({String? sentido, int page});

final inventoryMovementsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, MovementQuery>((ref, query) async {
  ref.watch(businessRevisionProvider);
  final resp = await ref
      .watch(dioProvider)
      .get('${ApiConstants.inventario}/movimientos', queryParameters: {
    'page': query.page,
    'limit': 50,
    if (query.sentido != null) 'sentido': query.sentido,
  });
  return Map<String, dynamic>.from(resp.data as Map);
});

class InventoryScreen extends ConsumerWidget {
  const InventoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
        length: 3,
        child: Scaffold(
          backgroundColor: context.colors.background,
          body: Column(children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              decoration: BoxDecoration(
                  color: context.colors.surface,
                  border:
                      Border(bottom: BorderSide(color: context.colors.border))),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Existencias, movimientos y vencimientos',
                        style: TextStyle(
                            fontSize: 13, color: context.colors.textHint)),
                    const SizedBox(height: 12),
                    Wrap(spacing: 12, children: [
                      TextButton.icon(
                          onPressed: () => context.go('/purchases'),
                          icon: const Icon(Icons.local_shipping_outlined),
                          label: const Text('Registrar compra')),
                      TextButton.icon(
                          onPressed: () => showAdjustmentDialog(context),
                          icon: const Icon(Icons.inventory_outlined),
                          label: const Text('Nuevo ajuste'))
                    ]),
                    const TabBar(tabs: [
                      Tab(text: 'Existencias'),
                      Tab(text: 'Movimientos'),
                      Tab(text: 'Vencimientos')
                    ]),
                  ]),
            ),
            const Expanded(
                child: TabBarView(children: [
              _StockTab(),
              _MovementsTab(),
              ExpiryAlertsList()
            ])),
          ]),
        ));
  }
}

/// Abre el ajuste de inventario; todo ajuste exige un motivo.
Future<void> showAdjustmentDialog(BuildContext context,
        {Map<String, dynamic>? product}) =>
    showDialog<void>(
        context: context, builder: (_) => _AjusteDialog(product: product));

const _stateLabels = {'NORMAL': 'Normal', 'BAJO': 'Bajo', 'AGOTADO': 'Agotado'};
Color _stateColor(String state) => state == 'AGOTADO'
    ? AppColors.error
    : state == 'BAJO'
        ? AppColors.stockBajo
        : AppColors.stockNormal;

class _StockTab extends ConsumerStatefulWidget {
  const _StockTab();
  @override
  ConsumerState<_StockTab> createState() => _StockTabState();
}

class _StockTabState extends ConsumerState<_StockTab>
    with AutomaticKeepAliveClientMixin {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String _search = '';
  String? _estado;
  int _page = 1;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() {
          _search = text.trim();
          _page = 1;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final async = ref.watch(
        inventoryStockProvider((search: _search, estado: _estado, page: _page)));
    final data = async.value;
    final summary = data?['resumen'] as Map? ?? const {};
    final meta = data?['meta'] as Map? ?? const {};
    final rows =
        List<Map<String, dynamic>>.from(data?['data'] as List? ?? const []);
    Widget chip(String? value, String label, Object? count) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
            key: Key('stock-filter-${value ?? 'todos'}'),
            label: Text(count == null ? label : '$label ($count)'),
            selected: _estado == value,
            onSelected: (_) => setState(() {
                  _estado = value;
                  _page = 1;
                })));
    return Column(children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
              key: const Key('stock-search'),
              controller: _searchCtrl,
              onChanged: _onSearch,
              decoration: const InputDecoration(
                  labelText: 'Buscar por nombre, tamaño o código',
                  prefixIcon: Icon(Icons.search)))),
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                chip(null, 'Todos', summary['total']),
                chip('NORMAL', 'Normal', summary['normal']),
                chip('BAJO', 'Bajo', summary['bajo']),
                chip('AGOTADO', 'Agotado', summary['agotado']),
              ]))),
      if (summary.isNotEmpty)
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                    'Valor al costo promedio: Bs. ${fmtMoney(summary['valor_costo'])}${toInt(summary['productos_sin_costo']) > 0 ? ' · ${summary['productos_sin_costo']} producto(s) con stock y sin costo registrado' : ''}',
                    key: const Key('stock-value'),
                    style: TextStyle(
                        fontSize: 12, color: context.colors.textSecondary)))),
      if (async.isLoading) const LinearProgressIndicator(minHeight: 2),
      Expanded(
          child: async.hasError && data == null
              ? _EmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'No se pudieron cargar las existencias',
                  subtitle: friendlyError(async.error!))
              : rows.isEmpty && !async.isLoading
                  ? const _EmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: 'Sin productos en este filtro',
                      subtitle:
                          'Cambia la búsqueda o el estado para ver otras existencias.')
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: rows.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        if (i == rows.length) {
                          return _Pager(
                              page: _page,
                              hasNext: meta['hasNextPage'] == true,
                              total: toInt(meta['total']),
                              onPage: (p) => setState(() => _page = p));
                        }
                        final r = rows[i];
                        final state = '${r['estado']}';
                        return Container(
                            key: ValueKey('stock-row-${r['id']}'),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                                color: context.colors.surface,
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: cardShadow),
                            child: Row(children: [
                              ProductPhoto(
                                  url: r['imagen_url'] as String?, size: 44),
                              const SizedBox(width: 12),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text('${r['nombre_completo']}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14)),
                                    Text(
                                        '${r['categoria'] ?? 'Sin categoría'}${r['codigo_barras'] == null ? '' : ' · ${r['codigo_barras']}'}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: context.colors.textHint,
                                            fontSize: 12)),
                                    Text(
                                        r['stock_minimo'] == null ? 'Mínimo por definir' : 'Mínimo: ${fmtQuantity(r['stock_minimo'])} ${r['unidad'] ?? ''}',
                                        style: TextStyle(
                                            color: context.colors.textHint,
                                            fontSize: 12)),
                                  ])),
                              Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                        r['stock_actual'] == null ? 'Por contar' : '${fmtQuantity(r['stock_actual'])} ${r['unidad'] ?? ''}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 16)),
                                    Container(
                                        margin: const EdgeInsets.only(top: 4),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                            color: _stateColor(state)
                                                .withValues(alpha: .12),
                                            borderRadius:
                                                BorderRadius.circular(10)),
                                        child: Text(
                                            _stateLabels[state] ?? state,
                                            style: TextStyle(
                                                color: _stateColor(state),
                                                fontWeight: FontWeight.w700,
                                                fontSize: 11))),
                                  ]),
                              IconButton(
                                  tooltip: 'Ajustar con motivo',
                                  icon: const Icon(Icons.tune, size: 20),
                                  onPressed: () => showAdjustmentDialog(context,
                                      product: r)),
                            ]));
                      })),
    ]);
  }
}

class _MovementsTab extends ConsumerStatefulWidget {
  const _MovementsTab();
  @override
  ConsumerState<_MovementsTab> createState() => _MovementsTabState();
}

class _MovementsTabState extends ConsumerState<_MovementsTab>
    with AutomaticKeepAliveClientMixin {
  String? _sentido;
  int _page = 1;

  @override
  bool get wantKeepAlive => true;

  String _date(Object? iso) {
    final d = DateTime.tryParse('$iso')?.toLocal();
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final async =
        ref.watch(inventoryMovementsProvider((sentido: _sentido, page: _page)));
    final data = async.value;
    final meta = data?['meta'] as Map? ?? const {};
    final rows =
        List<Map<String, dynamic>>.from(data?['data'] as List? ?? const []);
    Widget chip(String? value, String label) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
            key: Key('movement-filter-${value ?? 'todos'}'),
            label: Text(label),
            selected: _sentido == value,
            onSelected: (_) => setState(() {
                  _sentido = value;
                  _page = 1;
                })));
    return Column(children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                chip(null, 'Todos'),
                chip('ENTRADA', 'Entradas (+)'),
                chip('SALIDA', 'Salidas (−)'),
              ]))),
      if (async.isLoading) const LinearProgressIndicator(minHeight: 2),
      Expanded(
          child: async.hasError && data == null
              ? _EmptyState(
                  icon: Icons.swap_vert,
                  title: 'No se pudieron cargar los movimientos',
                  subtitle: friendlyError(async.error!))
              : rows.isEmpty && !async.isLoading
                  ? const _EmptyState(
                      icon: Icons.swap_vert,
                      title: 'Sin movimientos registrados',
                      subtitle:
                          'Las compras recibidas, ventas y ajustes aparecen aquí.')
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: rows.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        if (i == rows.length) {
                          return _Pager(
                              page: _page,
                              hasNext: meta['hasNextPage'] == true,
                              total: toInt(meta['total']),
                              onPage: (p) => setState(() => _page = p));
                        }
                        final m = rows[i];
                        final qty = toDouble(m['cantidad']);
                        final product = m['producto'] as Map? ?? const {};
                        final color =
                            qty >= 0 ? AppColors.accentGreen : AppColors.error;
                        final reference = m['referencia'];
                        final reason = '${m['motivo'] ?? ''}';
                        return Container(
                            key: ValueKey('movement-row-${m['id']}'),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                                color: context.colors.surface,
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: cardShadow),
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ProductPhoto(
                                      url: product['imagen_url'] as String?,
                                      size: 40),
                                  const SizedBox(width: 12),
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text('${product['nombre'] ?? 'Producto'}',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 14)),
                                        Text(
                                            '${m['causa']}${reference == null ? '' : ' · $reference'}${m['es_simulada'] == true ? ' · Demostración' : ''}',
                                            style: TextStyle(
                                                color:
                                                    context.colors.textSecondary,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600)),
                                        if (reason.isNotEmpty)
                                          Text(reason,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  color: context.colors.textHint,
                                                  fontSize: 12)),
                                        Text(
                                            '${_date(m['fecha'])} · ${m['usuario'] ?? 'Sistema'}',
                                            style: TextStyle(
                                                color: context.colors.textHint,
                                                fontSize: 11)),
                                      ])),
                                  Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                            '${qty > 0 ? '+' : ''}${fmtQuantity(qty)} ${product['unidad'] ?? ''}',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 15,
                                                color: color)),
                                        Text(
                                            'Saldo: ${fmtQuantity(m['stock_resultante'])}',
                                            style: TextStyle(
                                                color: context.colors.textHint,
                                                fontSize: 11)),
                                      ]),
                                ]));
                      })),
    ]);
  }
}

class _Pager extends StatelessWidget {
  const _Pager(
      {required this.page,
      required this.hasNext,
      required this.total,
      required this.onPage});
  final int page, total;
  final bool hasNext;
  final ValueChanged<int> onPage;
  @override
  Widget build(BuildContext context) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
                tooltip: 'Página anterior',
                onPressed: page > 1 ? () => onPage(page - 1) : null,
                icon: const Icon(Icons.chevron_left)),
            Flexible(
                child: Text('Página $page · $total registros',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: context.colors.textHint, fontSize: 12))),
            IconButton(
                tooltip: 'Página siguiente',
                onPressed: hasNext ? () => onPage(page + 1) : null,
                icon: const Icon(Icons.chevron_right)),
          ]);
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  const _EmptyState(
      {required this.icon, required this.title, required this.subtitle});
  @override
  Widget build(BuildContext context) => Center(
      child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                    color: context.colors.primary50,
                    borderRadius: BorderRadius.circular(20)),
                child: Icon(icon, size: 36, color: AppColors.primary)),
            const SizedBox(height: 16),
            Text(title,
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.colors.textPrimary)),
            const SizedBox(height: 8),
            Text(subtitle,
                style: TextStyle(color: context.colors.textHint, fontSize: 13),
                textAlign: TextAlign.center),
          ])));
}

class _AjusteDialog extends ConsumerStatefulWidget {
  /// Producto elegido desde Existencias (opcional).
  final Map<String, dynamic>? product;
  const _AjusteDialog({this.product});
  @override
  ConsumerState<_AjusteDialog> createState() => _AjusteDialogState();
}

class _AjusteDialogState extends ConsumerState<_AjusteDialog> {
  final _formKey = GlobalKey<FormState>();
  final _cantidadCtrl = TextEditingController();
  final _motivoCtrl = TextEditingController();
  String _tipo = 'SALIDA';
  List<Map<String, dynamic>> _productos = [];
  String? _productoId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.product != null) {
      _productos = [widget.product!];
      _productoId = widget.product!['id'] as String;
      _tipo = 'AJUSTE';
    }
    _loadProductos();
  }

  @override
  void dispose() {
    _cantidadCtrl.dispose();
    _motivoCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _selected {
    for (final p in _productos) {
      if (p['id'] == _productoId) return p;
    }
    return null;
  }

  Future<void> _loadProductos() async {
    try {
      final resp = await ref
          .read(dioProvider)
          .get(ApiConstants.productos, queryParameters: {'limit': 200});
      if (!mounted) return;
      final list = List<Map<String, dynamic>>.from(resp.data['data'] as List);
      setState(() => _productos = [
            if (widget.product != null &&
                !list.any((p) => p['id'] == widget.product!['id']))
              widget.product!,
            ...list
          ]);
    } catch (_) {}
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(dioProvider)
          .post('${ApiConstants.inventario}/ajustes', data: {
        'producto_id': _productoId,
        'tipo': _tipo,
        'cantidad': double.parse(_cantidadCtrl.text.replaceAll(',', '.')),
        'motivo': _motivoCtrl.text.trim(),
      });
      if (mounted) {
        // Existencias, kardex y catálogo de Vender leen el dato ya guardado.
        ref.read(businessRevisionProvider.notifier).changed();
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Ajuste registrado correctamente')));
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
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Corregir inventario',
          style: TextStyle(fontWeight: FontWeight.w700)),
      content: SizedBox(
          width: 400,
          child: Form(
              key: _formKey,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text(
                    'Para mercadería del proveedor usa Compras. Aquí registra pérdidas, sobrantes o el conteo físico real.'),
                const SizedBox(height: 16),
                if (_productos.isNotEmpty)
                  DropdownButtonFormField<String>(
                      borderRadius: BorderRadius.circular(18),
                      isExpanded: true,
                      key: ValueKey('adjust-product-${_productos.length}'),
                      initialValue: _productos.any((p) => p['id'] == _productoId)
                          ? _productoId
                          : null,
                      decoration: InputDecoration(
                          labelText: 'Producto *',
                          helperText: _selected == null
                              ? null
                              : 'Stock actual: ${fmtQuantity(_selected!['stock_actual'])}'),
                      items: _productos
                          .map((p) => DropdownMenuItem(
                              value: p['id'] as String,
                              child: Text(
                                  '${p['nombre_completo'] ?? p['nombre']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) => setState(() => _productoId = v),
                      validator: (v) =>
                          v == null ? 'Seleccione un producto' : null),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                    borderRadius: BorderRadius.circular(18),
                    isExpanded: true,
                    initialValue: _tipo,
                    decoration: const InputDecoration(labelText: 'Tipo *'),
                    items: const [
                      DropdownMenuItem(
                          value: 'ENTRADA',
                          child: Text('Sobrante de inventario (+)')),
                      DropdownMenuItem(
                          value: 'SALIDA', child: Text('Pérdida o retiro (−)')),
                      DropdownMenuItem(
                          value: 'AJUSTE',
                          child: Text('Conteo físico (cantidad real)')),
                    ],
                    onChanged: (v) => setState(() => _tipo = v ?? 'SALIDA')),
                const SizedBox(height: 12),
                TextFormField(
                    controller: _cantidadCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                        labelText: _tipo == 'AJUSTE'
                            ? 'Cantidad real encontrada *'
                            : 'Cantidad de la diferencia *'),
                    validator: (v) =>
                        (double.tryParse((v ?? '').replaceAll(',', '.')) ==
                                    null ||
                                double.parse(v!.replaceAll(',', '.')) <
                                    (_tipo == 'AJUSTE' ? 0 : 0.001))
                            ? 'Ingrese una cantidad válida'
                            : null),
                const SizedBox(height: 12),
                TextFormField(
                    controller: _motivoCtrl,
                    key: const Key('adjust-reason'),
                    maxLength: 500,
                    decoration: const InputDecoration(
                        labelText: 'Motivo obligatorio', counterText: ''),
                    maxLines: 2,
                    validator: (v) => (v ?? '').trim().length < 3
                        ? 'Explica la diferencia encontrada'
                        : null),
              ]))),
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
                : const Text('Registrar')),
      ],
    );
  }
}
