import '../../../../core/widgets/barcode_input.dart';
import '../../../../core/widgets/product_card.dart';
import '../../../../core/printing/receipt_printer.dart';
import '../../../../core/network/business_revision.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/parsers.dart';
import '../../../../core/utils/error_handler.dart';
import '../../../../core/widgets/barcode_scanner_screen.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/models/auth_state.dart';

/// Paquete o caja que se vende completo y equivale a varias unidades base.
class SalePack {
  const SalePack(
      {required this.id,
      required this.nombre,
      required this.unidades,
      required this.precio});
  factory SalePack.fromJson(Map json) => SalePack(
      id: json['id'] as String,
      nombre: json['nombre'] as String? ?? 'Paquete',
      unidades: toDouble(json['unidades']),
      precio: toDouble(json['precio_venta']));
  final String id, nombre;
  final double unidades, precio;
}

class CartItem {
  final String productoId;

  /// Nombre con tamaño ("Coca-Cola 2 L"): distingue presentaciones comerciales.
  final String nombre;
  final String? codigoBarras;
  final String? imagenUrl;
  final String unidad;

  /// Precio de la unidad base y existencias conocidas al agregar (unidades base).
  final double precioBase;
  final double stock;
  final List<SalePack> packs;

  /// null: se vende por unidad base. Con paquete, [cantidad] cuenta paquetes.
  final SalePack? pack;
  final double cantidad;
  final double descuentoItem;

  const CartItem(
      {required this.productoId,
      required this.nombre,
      this.codigoBarras,
      this.imagenUrl,
      this.unidad = '',
      required this.precioBase,
      this.stock = double.infinity,
      this.packs = const [],
      this.pack,
      this.cantidad = 1,
      this.descuentoItem = 0});

  String get key => '$productoId|${pack?.id ?? ''}';
  double get precioUnitario => pack?.precio ?? precioBase;

  /// Unidades base que saldrán del stock por esta línea.
  double get unidadesBase => cantidad * (pack?.unidades ?? 1);
  double get subtotal =>
      ((precioUnitario - descuentoItem) * cantidad * 100).roundToDouble() / 100;

  CartItem copyWith({double? cantidad, SalePack? pack, bool unit = false}) =>
      CartItem(
          productoId: productoId,
          nombre: nombre,
          codigoBarras: codigoBarras,
          imagenUrl: imagenUrl,
          unidad: unidad,
          precioBase: precioBase,
          stock: stock,
          packs: packs,
          pack: unit ? null : (pack ?? this.pack),
          cantidad: cantidad ?? this.cantidad,
          descuentoItem: descuentoItem);
}

class CartNotifier extends Notifier<List<CartItem>> {
  @override
  List<CartItem> build() {
    // Retener el borrador durante una expiración; descartarlo al cerrar sesión
    // explícitamente o al entrar con otra cuenta.
    ref.keepAlive();
    final auth = ref.read(authProvider);
    String? scope(AuthAuthenticated value) =>
        '${value.user.id}:${value.user.sucursalId}';
    var owner = auth is AuthAuthenticated ? scope(auth) : null;
    ref.listen(authProvider, (_, next) {
      if (next is AuthUnauthenticated) {
        state = [];
        owner = null;
      }
      if (next is AuthAuthenticated) {
        if (owner != null && owner != scope(next)) state = [];
        owner = scope(next);
      }
    });
    return [];
  }

  /// Unidades base de un producto ya comprometidas en el carrito.
  double baseUnits(String productoId, {String? exceptKey}) => state
      .where((i) => i.productoId == productoId && i.key != exceptKey)
      .fold(0, (sum, i) => sum + i.unidadesBase);

  /// Agrega una unidad (o un paquete) y devuelve false si supera el stock conocido.
  bool addOrUpdate(CartItem newItem) {
    final idx = state.indexWhere((i) => i.key == newItem.key);
    final target = idx >= 0
        ? state[idx].copyWith(cantidad: state[idx].cantidad + newItem.cantidad)
        : newItem;
    if (baseUnits(target.productoId, exceptKey: target.key) +
            target.unidadesBase >
        target.stock + 1e-9) {
      return false;
    }
    state = idx >= 0
        ? [...state.sublist(0, idx), target, ...state.sublist(idx + 1)]
        : [...state, target];
    return true;
  }

  bool updateQty(String key, double qty) {
    if (qty <= 0) {
      remove(key);
      return true;
    }
    final idx = state.indexWhere((i) => i.key == key);
    if (idx < 0) return true;
    final target = state[idx].copyWith(cantidad: qty);
    if (baseUnits(target.productoId, exceptKey: key) + target.unidadesBase >
        target.stock + 1e-9) {
      return false;
    }
    state = [...state.sublist(0, idx), target, ...state.sublist(idx + 1)];
    return true;
  }

  /// Cambia la línea entre unidad suelta y paquete; fusiona si ya existe.
  bool setPack(String key, SalePack? pack) {
    final idx = state.indexWhere((i) => i.key == key);
    if (idx < 0) return true;
    final changed =
        state[idx].copyWith(pack: pack, unit: pack == null, cantidad: 1);
    final others = [...state]..removeAt(idx);
    final existing = others.indexWhere((i) => i.key == changed.key);
    final target = existing >= 0
        ? others[existing].copyWith(cantidad: others[existing].cantidad + 1)
        : changed;
    final committed = others
        .where((i) => i.productoId == target.productoId && i.key != target.key)
        .fold<double>(0, (sum, i) => sum + i.unidadesBase);
    if (committed + target.unidadesBase > target.stock + 1e-9) return false;
    if (existing >= 0) {
      others[existing] = target;
      state = others;
    } else {
      others.insert(idx, target);
      state = others;
    }
    return true;
  }

  void remove(String key) {
    state = state.where((i) => i.key != key).toList();
  }

  void clear() => state = [];
  double get subtotal =>
      (state.fold<double>(0, (s, i) => s + i.subtotal) * 100).roundToDouble() /
      100;
  double get total => subtotal;
}

/// Identificador de un intento de cobro (UUID v4). Repetir el envío con la
/// misma clave devuelve la venta ya registrada en lugar de crear otra.
String newSaleKey() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

final cartProvider = NotifierProvider.autoDispose<CartNotifier, List<CartItem>>(
    CartNotifier.new);

class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});
  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  final _searchCtrl = TextEditingController();
  final _barcodeCtrl = TextEditingController();
  final _barcodeFocus = FocusNode();
  Future<void> _barcodeQueue = Future.value();
  final _pagosCtrl = TextEditingController();
  final _montoAperturaCtrl = TextEditingController(text: '0.00');
  String _metodoPago = 'EFECTIVO';
  bool _processing = false;
  Timer? _searchDebounce;
  // Catálogo visual: "todos", "frecuentes" o el id de una categoría. Las
  // categorías vienen de Productos; aquí no hay ninguna lista fija.
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _catalog = [];
  String _filter = 'todos';
  String _search = '';
  bool _catalogLoading = true, _catalogMore = false;
  int _catalogPage = 1, _catalogRequest = 0;
  String? _catalogError;
  String _saleKey = newSaleKey();

  // ── Estado de la caja ──
  bool _loadingCaja = true;
  Map<String, dynamic>? _cajaActiva;

  // ── QR config ──
  String? _qrImageUrl;

  @override
  void initState() {
    super.initState();
    _checkCaja();
    _loadQrConfig();
    _loadCategories();
    _loadCatalog();
  }

  Future<void> _loadCategories() async {
    try {
      final r = await ref.read(dioProvider).get(ApiConstants.categorias);
      if (!mounted) return;
      final list = List<Map<String, dynamic>>.from(r.data['data'] as List);
      setState(() {
        _categories = list;
        // La categoría elegida pudo desactivarse o borrarse.
        if (_filter != 'todos' &&
            _filter != 'frecuentes' &&
            !list.any((c) => '${c['id']}' == _filter)) {
          _filter = 'todos';
        }
      });
    } catch (_) {/* los filtros Todos y Frecuentes siguen disponibles */}
  }

  Future<void> _loadCatalog({bool more = false}) async {
    final request = ++_catalogRequest;
    final page = more ? _catalogPage + 1 : 1;
    if (!more) setState(() => _catalogLoading = true);
    try {
      final r = await ref
          .read(dioProvider)
          .get('${ApiConstants.productos}/catalogo', queryParameters: {
        'page': page,
        'limit': 60,
        if (_filter == 'frecuentes') 'filtro': 'frecuentes',
        if (_filter != 'todos' && _filter != 'frecuentes')
          'categoriaId': _filter,
        if (_search.isNotEmpty) 'search': _search,
      });
      if (!mounted || request != _catalogRequest) return;
      final items = List<Map<String, dynamic>>.from(r.data['data'] as List);
      setState(() {
        _catalog = more ? [..._catalog, ...items] : items;
        _catalogPage = page;
        _catalogMore = (r.data['meta'] as Map?)?['hasNextPage'] == true;
        _catalogLoading = false;
        _catalogError = null;
      });
    } catch (e) {
      if (!mounted || request != _catalogRequest) return;
      setState(() {
        _catalogLoading = false;
        _catalogError = friendlyError(e);
      });
    }
  }

  void _selectFilter(String filter) {
    if (_filter == filter) return;
    setState(() => _filter = filter);
    _loadCatalog();
  }

  /// En pantallas anchas el lector queda siempre listo para el siguiente producto.
  void _refocusScanner() {
    if (mounted && MediaQuery.of(context).size.width > 1100) {
      _barcodeFocus.requestFocus();
    }
  }

  void _notice(String message, {bool error = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(message),
          backgroundColor: error ? AppColors.error : AppColors.success));
  }

  Future<void> _loadQrConfig() async {
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio.get(ApiConstants.configuracion);
      final data = resp.data['data'] as Map<String, dynamic>? ?? {};
      final url = data['qr_image_url']?.toString();
      if (mounted && url != null && url.isNotEmpty) {
        setState(() => _qrImageUrl =
            '${ApiConstants.baseUrl.replaceAll('/api/v1', '')}$url');
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _barcodeCtrl.dispose();
    _barcodeFocus.dispose();
    _pagosCtrl.dispose();
    _montoAperturaCtrl.dispose();
    super.dispose();
  }

  // ── Verificar si hay caja abierta ──
  Future<void> _checkCaja() async {
    setState(() => _loadingCaja = true);
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio.get('${ApiConstants.cajas}/activa');
      final data = resp.data['data'];
      if (!mounted) return;
      setState(() {
        _cajaActiva =
            data != null ? Map<String, dynamic>.from(data as Map) : null;
        _loadingCaja = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cajaActiva = null;
        _loadingCaja = false;
      });
    }
  }

  // ── Abrir caja ──
  Future<void> _abrirCaja() async {
    final monto = double.tryParse(_montoAperturaCtrl.text) ?? 0;
    setState(() => _processing = true);
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio
          .post('${ApiConstants.cajas}/abrir', data: {'monto_apertura': monto});
      setState(() {
        _cajaActiva = Map<String, dynamic>.from(resp.data['data'] as Map);
        _processing = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('✅ Caja abierta exitosamente'),
            backgroundColor: AppColors.success));
      }
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
      setState(() => _processing = false);
    }
  }

  // ── Cerrar caja ──
  Future<void> _cerrarCaja() async {
    final montoCierreCtrl = TextEditingController();
    final observacionesCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: const Row(children: [
                Icon(Icons.lock_outline, color: AppColors.warning),
                SizedBox(width: 8),
                Text('Cerrar Caja')
              ]),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text(
                    'Ingrese el monto total en caja para hacer el arqueo:'),
                const SizedBox(height: 12),
                TextField(
                    controller: montoCierreCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'Monto en caja (Bs.)', prefixText: 'Bs. ')),
                const SizedBox(height: 8),
                TextField(
                    controller: observacionesCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Observaciones (opcional)')),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancelar')),
                ElevatedButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Cerrar Caja')),
              ],
            ));
    if (confirmed != true) return;

    setState(() => _processing = true);
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio.post('${ApiConstants.cajas}/cerrar', data: {
        'monto_cierre': double.tryParse(montoCierreCtrl.text) ?? 0,
        if (observacionesCtrl.text.isNotEmpty)
          'observaciones': observacionesCtrl.text,
      });
      final resumen = resp.data['data']?['resumen'] as Map<String, dynamic>?;
      setState(() {
        _cajaActiva = null;
        _processing = false;
      });
      ref.read(cartProvider.notifier).clear();
      if (mounted && resumen != null) {
        showDialog(
            context: context,
            builder: (dialogCtx) => AlertDialog(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  title: const Row(children: [
                    Icon(Icons.check_circle, color: AppColors.success),
                    SizedBox(width: 8),
                    Text('Caja Cerrada')
                  ]),
                  content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Ventas realizadas: ${resumen['total_ventas']}'),
                        Text(
                            'Total vendido: Bs. ${fmtMoney(resumen['monto_total_ventas'])}'),
                        const Divider(),
                        Text(
                            'Monto apertura: Bs. ${fmtMoney(resumen['monto_apertura'])}'),
                        Text(
                            'Monto esperado: Bs. ${fmtMoney(resumen['monto_esperado'])}'),
                        Text(
                            'Monto cierre: Bs. ${fmtMoney(resumen['monto_cierre'])}'),
                        const SizedBox(height: 8),
                        Text('Estado: ${resumen['estado_cuadre']}',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: resumen['estado_cuadre'] == 'CORRECTO'
                                    ? AppColors.success
                                    : AppColors.error)),
                      ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogCtx),
                        child: const Text('Aceptar'))
                  ],
                ));
      }
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
      setState(() => _processing = false);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
      setState(() => _processing = false);
    }
  }

  void _queueSearch(String q) {
    _searchDebounce?.cancel();
    final text = q.trim();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || text == _search) return;
      setState(() => _search = text);
      _loadCatalog();
    });
  }

  Future<void> _searchBarcode(String rawCode) {
    final code = normalizeProductBarcode(rawCode);
    if (code.isEmpty || _processing) return Future.value();
    _barcodeCtrl.clear();
    _barcodeFocus.requestFocus();
    // Los lectores externos pueden enviar Enter varias veces rápidamente.
    // Se conserva cada lectura y su orden, sin perder unidades del carrito.
    _barcodeQueue = _barcodeQueue.then((_) => _lookupBarcode(code));
    return _barcodeQueue;
  }

  Future<void> _lookupBarcode(String code) async {
    if (!mounted) return;
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio.get(
          '${ApiConstants.productos}/barcode/${Uri.encodeComponent(code)}');
      if (!mounted) return;
      final data = Map<String, dynamic>.from(resp.data['data'] as Map);
      // El código de un paquete agrega el paquete completo.
      final scanned = data['presentacion_escaneada'];
      _addToCart(data,
          pack: scanned is Map ? SalePack.fromJson(scanned) : null);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e is DioException && e.response?.statusCode == 404
                ? 'No hay un producto activo con el código $code.'
                : friendlyError(e)),
            backgroundColor: AppColors.error));
      }
    }
  }

  Future<void> _scanCamera() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final code = await scanProductBarcode(context, ref);
    if (mounted && code != null) await _searchBarcode(code);
  }

  void _addToCart(Map<String, dynamic> prod, {SalePack? pack}) {
    if (prod['stock_requiere_conteo'] == true ||
        prod['precio_requiere_confirmacion'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Producto importado: confirma la unidad, el precio vigente y el conteo físico antes de vender.')));
      return;
    }
    final unit = prod['unidad_medida'];
    final stock = toDouble(prod['stock_actual']);
    final name = '${prod['nombre_completo'] ?? prod['nombre']}';
    final added = ref.read(cartProvider.notifier).addOrUpdate(CartItem(
          productoId: prod['id'] as String,
          nombre: name,
          codigoBarras: prod['codigo_barras'] as String?,
          imagenUrl: prod['imagen_url'] as String?,
          unidad: unit is Map ? '${unit['simbolo'] ?? ''}' : '${unit ?? ''}',
          precioBase: toDouble(prod['precio_venta']),
          stock: prod.containsKey('stock_actual') ? stock : double.infinity,
          packs: (prod['presentaciones'] as List? ?? const [])
              .map((e) => SalePack.fromJson(e as Map))
              .toList(),
          pack: pack,
        ));
    if (!added) {
      _notice(stock <= 0
          ? '$name no tiene existencias.'
          : 'No hay más existencias de $name (quedan ${fmtQuantity(stock)}).');
    }
    _refocusScanner();
  }

  void _changeQty(CartItem item, double qty) {
    if (!ref.read(cartProvider.notifier).updateQty(item.key, qty)) {
      _notice(
          'Solo hay ${fmtQuantity(item.stock)} ${item.unidad} de ${item.nombre}.');
    }
  }

  Future<void> _processSale() async {
    if (_processing) return;
    await _barcodeQueue;
    if (!mounted || _processing) return;
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;
    final cartNotifier = ref.read(cartProvider.notifier);
    final montoIngresado = double.tryParse(_pagosCtrl.text) ?? 0;
    final total = cartNotifier.total;

    if (_metodoPago == 'EFECTIVO' && montoIngresado < total) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Monto insuficiente. Total: Bs. ${total.toStringAsFixed(2)}'),
          backgroundColor: AppColors.error));
      return;
    }

    setState(() => _processing = true);
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio.post(ApiConstants.ventas, data: {
        'items': cart
            .map((i) => ({
                  'producto_id': i.productoId,
                  if (i.pack != null) 'presentacion_id': i.pack!.id,
                  'cantidad': i.cantidad,
                }))
            .toList(),
        // Doble clic o reintento: la misma clave devuelve la misma venta.
        'clave_idempotencia': _saleKey,
        'pagos': [
          {
            'metodo_pago': _metodoPago,
            'monto': _metodoPago == 'EFECTIVO' ? montoIngresado : total
          }
        ],
      });
      if (!mounted) return;
      final data = resp.data['data'] as Map<String, dynamic>;
      final vuelto = toDouble(data['vuelto']);
      final ventaData = Map<String, dynamic>.from(data);
      cartNotifier.clear();
      _pagosCtrl.clear();
      _saleKey = newSaleKey();
      _loadCatalog();
      _refocusScanner();
      if (mounted) {
        showDialog(
            context: context,
            builder: (dialogContext) => AlertDialog(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  title: const Row(children: [
                    Icon(Icons.check_circle_outline, color: AppColors.success),
                    SizedBox(width: 8),
                    Text('Venta Registrada')
                  ]),
                  content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (data['duplicada'] == true)
                          const Padding(
                              padding: EdgeInsets.only(bottom: 6),
                              child: Text(
                                  'Esta venta ya estaba registrada; no se cobró dos veces.',
                                  style: TextStyle(color: AppColors.warning))),
                        Text('Recibo: ${data['numero_recibo']}'),
                        Text('Total: Bs. ${fmtMoney(data['total'])}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 18)),
                        if (vuelto > 0)
                          Text('Vuelto: Bs. ${fmtMoney(vuelto)}',
                              style: const TextStyle(
                                  color: AppColors.success,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16)),
                      ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Cerrar')),
                    ElevatedButton.icon(
                        icon: const Icon(Icons.print, size: 18),
                        label: const Text('Imprimir Recibo'),
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          _printRecibo(ventaData);
                        }),
                  ],
                ));
      }
    } on DioException catch (e) {
      // El stock se comprueba otra vez al cobrar: otra caja pudo vender antes.
      if (e.response?.data is Map &&
          (e.response!.data['error'] as Map?)?['code'] ==
              'STOCK_INSUFICIENTE') {
        _loadCatalog();
      }
      _notice(friendlyError(e));
    } catch (e) {
      _notice(friendlyError(e));
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  // ── Imprimir recibo PDF (web-safe) ──
  Future<void> _printRecibo(Map<String, dynamic> venta) async {
    try {
      await printReceipt(context, ref.read(dioProvider), venta);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    }
  }

  // ── Widget: Pantalla de apertura de caja ──
  Widget _buildAbrirCajaView() {
    return Center(
      child: Card(
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          width: 400,
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.point_of_sale,
                  size: 40, color: AppColors.primary),
            ),
            const SizedBox(height: 20),
            Text('Abrir Caja',
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Para iniciar las ventas debe abrir la caja registradora.',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.colors.textSecondary)),
            const SizedBox(height: 24),
            TextField(
              controller: _montoAperturaCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Monto de apertura',
                prefixText: 'Bs. ',
                prefixIcon: Icon(Icons.attach_money),
                hintText: '0.00',
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _processing ? null : _abrirCaja,
                  icon: _processing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.lock_open),
                  label: Text(_processing ? 'Abriendo...' : 'Abrir Caja'),
                )),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Una edición de producto, categoría o compra se refleja en el catálogo.
    ref.listen(businessRevisionProvider, (_, __) {
      _loadCategories();
      _loadCatalog();
    });
    // Cada carrito distinto es un intento de cobro distinto.
    ref.listen(cartProvider, (_, __) => _saleKey = newSaleKey());
    // Mientras verifica la caja, mostrar loader
    if (_loadingCaja) {
      return const Center(child: CircularProgressIndicator());
    }

    // Si no hay caja abierta, mostrar pantalla de apertura
    if (_cajaActiva == null) {
      return _buildAbrirCajaView();
    }

    // ── POS con caja abierta ──
    final cart = ref.watch(cartProvider);
    final cartNotifier = ref.read(cartProvider.notifier);
    final isWide = MediaQuery.of(context).size.width > 1100;
    final phone = MediaQuery.of(context).size.width < 600;
    Widget constrainItems(Widget child) => isWide
        ? Expanded(child: child)
        : SizedBox(
            height: cart.isEmpty ? 140 : (cart.length * 96.0).clamp(110, 360),
            child: child);

    // ── Parte superior: escáner y búsqueda ──
    final scanner = BarcodeInputBoundary(
        controller: _barcodeCtrl,
        onScan: _searchBarcode,
        child: TextField(
            controller: _barcodeCtrl,
            focusNode: _barcodeFocus,
            autofocus: isWide,
            enabled: !_processing,
            textInputAction: TextInputAction.done,
            onEditingComplete: () {},
            decoration: InputDecoration(
                labelText: 'Escanear código de barras',
                prefixIcon: const Icon(Icons.barcode_reader),
                hintText: 'Lector USB/Bluetooth · Enter o Tab',
                suffixIcon: IconButton(
                    tooltip: 'Escanear con cámara',
                    onPressed: _processing ? null : _scanCamera,
                    icon: const Icon(Icons.camera_alt_outlined))),
            onSubmitted: _searchBarcode));
    final search = TextField(
        key: const Key('pos-search'),
        controller: _searchCtrl,
        decoration: InputDecoration(
            labelText: 'Buscar producto por nombre',
            hintText: 'Nombre, tamaño o código',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searchCtrl.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Limpiar búsqueda',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _searchCtrl.clear();
                      _queueSearch('');
                      setState(() {});
                    })),
        onChanged: (q) {
          _queueSearch(q);
          setState(() {});
        });

    // ── Filtros: Todos, Frecuentes y las categorías de Productos ──
    Widget chip(String value, String label, {IconData? icon}) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
            key: Key('pos-filter-$value'),
            avatar: icon == null ? null : Icon(icon, size: 16),
            label: Text(label),
            selected: _filter == value,
            onSelected: (_) => _selectFilter(value)));
    final filters = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          chip('todos', 'Todos'),
          chip('frecuentes', 'Frecuentes', icon: Icons.star_outline),
          for (final c in _categories) chip('${c['id']}', '${c['nombre']}'),
        ]));

    Widget catalogBody({required bool shrink}) {
      if (_catalogLoading && _catalog.isEmpty) {
        return const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()));
      }
      if (_catalogError != null && _catalog.isEmpty) {
        return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_catalogError!, textAlign: TextAlign.center),
              TextButton(
                  onPressed: _loadCatalog, child: const Text('Reintentar')),
            ]));
      }
      if (_catalog.isEmpty) {
        return Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
                child: Text(
                    _search.isNotEmpty
                        ? 'Ningún producto coincide con "$_search".'
                        : _filter == 'frecuentes'
                            ? 'Todavía no hay ventas recientes para mostrar los más frecuentes.'
                            : 'No hay productos en este filtro.',
                    key: const Key('pos-catalog-empty'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.colors.textSecondary))));
      }
      final grid = ProductGrid(
          items: _catalog,
          shrinkWrap: true,
          builder: (p) => ProductCard(
              key: ValueKey('pos-card-${p['id']}'),
              product: p,
              onTap: () => _addToCart(p)));
      final more = _catalogMore
          ? Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Center(
                  child: OutlinedButton.icon(
                      onPressed: () => _loadCatalog(more: true),
                      icon: const Icon(Icons.expand_more),
                      label: const Text('Mostrar más productos'))))
          : const SizedBox.shrink();
      return shrink
          ? Column(mainAxisSize: MainAxisSize.min, children: [grid, more])
          : SingleChildScrollView(child: Column(children: [grid, more]));
    }

    final header = Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Punto de Venta',
              style: Theme.of(context)
                  .textTheme
                  .headlineMedium
                  ?.copyWith(fontSize: phone ? 17 : null)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.success.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
              border:
                  Border.all(color: AppColors.success.withValues(alpha: 0.3)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.circle, size: 8, color: AppColors.success),
              const SizedBox(width: 6),
              Text('Caja Abierta',
                  style: TextStyle(
                      color: AppColors.success,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
            ]),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: _processing ? null : _cerrarCaja,
            icon: const Icon(Icons.lock_outline, size: 16),
            label: const Text('Cerrar Caja'),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
          ),
        ]);

    // Escáner y búsqueda arriba; catálogo visual en el centro.
    Widget posPanel = Padding(
        padding: phone
            ? const EdgeInsets.fromLTRB(12, 10, 12, 0)
            : const EdgeInsets.fromLTRB(20, 20, 20, 0),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: isWide ? MainAxisSize.max : MainAxisSize.min,
            children: [
              header,
              SizedBox(height: phone ? 8 : 14),
              if (isWide)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: scanner),
                  const SizedBox(width: 12),
                  Expanded(child: search),
                ])
              else ...[scanner, SizedBox(height: phone ? 8 : 12), search],
              SizedBox(height: phone ? 8 : 12),
              filters,
              if (_catalogLoading && _catalog.isNotEmpty)
                const LinearProgressIndicator(minHeight: 2),
              if (isWide)
                Expanded(child: catalogBody(shrink: false))
              else
                catalogBody(shrink: true),
            ]));

    Widget cartPanel = Container(
        color: context.colors.surface,
        child: Column(
            mainAxisSize: isWide ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: phone ? 12 : 16, vertical: phone ? 8 : 16),
                  color: AppColors.primary,
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Carrito',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: phone ? 15 : 18)),
                        if (cart.isNotEmpty)
                          TextButton.icon(
                              onPressed: () {
                                ref.read(cartProvider.notifier).clear();
                              },
                              icon: const Icon(Icons.clear_all,
                                  color: Colors.white70, size: 16),
                              label: const Text('Limpiar',
                                  style: TextStyle(
                                      color: Colors.white70, fontSize: 12))),
                      ])),
              constrainItems(cart.isEmpty
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.shopping_cart_outlined,
                          size: 64, color: context.colors.textHint),
                      SizedBox(height: 8),
                      Text('Carrito vacío',
                          style: TextStyle(color: context.colors.textHint))
                    ]))
                  : ListView.separated(
                      itemCount: cart.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final item = cart[i];
                        return _CartLine(
                            key: ValueKey('cart-${item.key}'),
                            item: item,
                            onQty: (q) => _changeQty(item, q),
                            onRemove: () => cartNotifier.remove(item.key),
                            onDone: _refocusScanner,
                            onPack: (pack) {
                              if (!cartNotifier.setPack(item.key, pack)) {
                                _notice(
                                    'No hay existencias suficientes de ${item.nombre} para esa presentación.');
                              }
                            });
                      })),
              Container(
                  padding: EdgeInsets.all(phone ? 12 : 16),
                  decoration: BoxDecoration(
                      border: Border(
                          top: BorderSide(color: context.colors.border))),
                  child: Column(children: [
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('TOTAL:',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: phone ? 15 : 18)),
                          Text('Bs. ${cartNotifier.total.toStringAsFixed(2)}',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: phone ? 16 : 18,
                                  color: AppColors.primary)),
                        ]),
                    SizedBox(height: phone ? 8 : 12),
                    DropdownButtonFormField<String>(
                        borderRadius: BorderRadius.circular(18),
                        initialValue: _metodoPago,
                        decoration:
                            const InputDecoration(labelText: 'Método de pago'),
                        items: const [
                          DropdownMenuItem(
                              value: 'EFECTIVO', child: Text('Efectivo')),
                          DropdownMenuItem(value: 'QR', child: Text('QR')),
                        ],
                        onChanged: (v) => setState(() => _metodoPago = v!)),
                    if (_metodoPago == 'EFECTIVO') ...[
                      const SizedBox(height: 8),
                      TextField(
                          controller: _pagosCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                              labelText: 'Monto entregado',
                              prefixText: 'Bs. ',
                              hintText: '0.00'),
                          onChanged: (_) => setState(() {})),
                      if (double.tryParse(_pagosCtrl.text) != null &&
                          double.parse(_pagosCtrl.text) >= cartNotifier.total)
                        Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Vuelto:',
                                      style: TextStyle(
                                          color: AppColors.success,
                                          fontWeight: FontWeight.bold)),
                                  Text(
                                      'Bs. ${(double.parse(_pagosCtrl.text) - cartNotifier.total).toStringAsFixed(2)}',
                                      style: const TextStyle(
                                          color: AppColors.success,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16)),
                                ])),
                    ],
                    if (_metodoPago == 'QR') ...[
                      const SizedBox(height: 12),
                      if (_qrImageUrl != null)
                        Center(
                            child: Container(
                                width: 180,
                                height: 180,
                                decoration: BoxDecoration(
                                    border: Border.all(
                                        color: context.colors.border, width: 2),
                                    borderRadius: BorderRadius.circular(12)),
                                child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.network(_qrImageUrl!,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) => Center(
                                            child: Icon(Icons.broken_image,
                                                size: 48,
                                                color: context
                                                    .colors.textHint))))))
                      else
                        Container(
                            width: double.infinity,
                            height: 120,
                            decoration: BoxDecoration(
                                color: context.colors.primary50,
                                borderRadius: BorderRadius.circular(12),
                                border:
                                    Border.all(color: context.colors.border)),
                            child: Center(
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                  Icon(Icons.qr_code_2,
                                      size: 40, color: context.colors.textHint),
                                  SizedBox(height: 4),
                                  Text('QR no configurado',
                                      style: TextStyle(
                                          color: context.colors.textHint,
                                          fontSize: 12)),
                                  Text('Configure en Ajustes',
                                      style: TextStyle(
                                          color: context.colors.textHint,
                                          fontSize: 10)),
                                ]))),
                      const SizedBox(height: 8),
                      Text(
                          'El cliente escanea el QR. Verifica que el pago llegó antes de confirmar: mostrar el QR no registra el pago.',
                          key: const Key('pos-qr-note'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: context.colors.textSecondary,
                              fontSize: 12)),
                    ],
                    SizedBox(height: phone ? 10 : 16),
                    SizedBox(
                        width: double.infinity,
                        height: phone ? 44 : 52,
                        child: ElevatedButton.icon(
                            onPressed: cart.isEmpty || _processing
                                ? null
                                : _processSale,
                            icon: _processing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.payment),
                            label: Text(
                                _processing
                                    ? 'Procesando...'
                                    : _metodoPago == 'QR'
                                        ? 'Confirmar pago QR · Bs. ${cartNotifier.total.toStringAsFixed(2)}'
                                        : 'Cobrar Bs. ${cartNotifier.total.toStringAsFixed(2)}',
                                style: TextStyle(fontSize: phone ? 14 : 16)))),
                  ])),
            ]));

    if (isWide) {
      return Row(children: [
        Expanded(flex: 3, child: posPanel),
        Container(width: 1, color: context.colors.border),
        SizedBox(width: 380, child: cartPanel)
      ]);
    }
    return ListView(
        key: const Key('mobile-pos-scroll'), children: [posPanel, cartPanel]);
  }
}

/// Línea del carrito: producto con tamaño, cantidad editable, precio unitario
/// y subtotal. Si el producto tiene paquetes, permite venderlo completo.
class _CartLine extends StatefulWidget {
  const _CartLine(
      {super.key,
      required this.item,
      required this.onQty,
      required this.onRemove,
      required this.onPack,
      required this.onDone});
  final CartItem item;

  /// Enter en la cantidad: el foco vuelve al lector.
  final VoidCallback onDone;
  final ValueChanged<double> onQty;
  final VoidCallback onRemove;
  final ValueChanged<SalePack?> onPack;
  @override
  State<_CartLine> createState() => _CartLineState();
}

class _CartLineState extends State<_CartLine> {
  late final _ctrl =
      TextEditingController(text: fmtQuantity(widget.item.cantidad));
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant _CartLine old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _ctrl.text != fmtQuantity(widget.item.cantidad)) {
      _ctrl.text = fmtQuantity(widget.item.cantidad);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final value = double.tryParse(_ctrl.text.trim().replaceAll(',', '.'));
    if (value == null || value <= 0) {
      _ctrl.text = fmtQuantity(widget.item.cantidad);
      return;
    }
    if (value != widget.item.cantidad) widget.onQty(value);
    // Si el stock no alcanzó, vuelve a mostrar la cantidad vigente.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_focus.hasFocus) {
        _ctrl.text = fmtQuantity(widget.item.cantidad);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final unitLabel = item.pack == null
        ? (item.unidad.isEmpty ? 'c/u' : 'por ${item.unidad}')
        : 'por ${item.pack!.nombre}';
    return Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ProductPhoto(url: item.imagenUrl, size: 40),
            const SizedBox(width: 8),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(item.nombre,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 13)),
                  Text(
                      'Bs. ${item.precioUnitario.toStringAsFixed(2)} $unitLabel',
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textSecondary)),
                  if (item.pack != null)
                    Text(
                        '= ${fmtQuantity(item.unidadesBase)} ${item.unidad} del stock',
                        style: TextStyle(
                            fontSize: 11, color: context.colors.textHint)),
                ])),
            IconButton(
                tooltip: 'Quitar del carrito',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 18),
                onPressed: widget.onRemove),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            IconButton(
                tooltip: 'Restar',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline,
                    color: AppColors.error, size: 22),
                onPressed: () => widget.onQty(item.cantidad - 1)),
            SizedBox(
                width: 62,
                child: TextField(
                    key: Key('cart-qty-${item.key}'),
                    controller: _ctrl,
                    focusNode: _focus,
                    textAlign: TextAlign.center,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                    decoration: const InputDecoration(
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 8)),
                    onSubmitted: (_) {
                      _commit();
                      widget.onDone();
                    })),
            IconButton(
                tooltip: 'Sumar',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_circle_outline,
                    color: AppColors.primary, size: 22),
                onPressed: () => widget.onQty(item.cantidad + 1)),
            if (item.packs.isNotEmpty)
              Expanded(
                  child: DropdownButton<String>(
                      key: Key('cart-pack-${item.key}'),
                      value: item.pack?.id ?? '',
                      isExpanded: true,
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      style: TextStyle(
                          fontSize: 12, color: context.colors.textPrimary),
                      items: [
                        DropdownMenuItem(
                            value: '',
                            child: Text(
                                item.unidad.isEmpty ? 'Unidad' : item.unidad,
                                overflow: TextOverflow.ellipsis)),
                        for (final pack in item.packs)
                          DropdownMenuItem(
                              value: pack.id,
                              child: Text(pack.nombre,
                                  overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (id) => widget.onPack(id == null || id.isEmpty
                          ? null
                          : item.packs.firstWhere((p) => p.id == id))))
            else
              const Spacer(),
            Text('Bs. ${item.subtotal.toStringAsFixed(2)}',
                key: Key('cart-subtotal-${item.key}'),
                style: const TextStyle(
                    fontWeight: FontWeight.bold, color: AppColors.primary)),
            const SizedBox(width: 4),
          ]),
        ]));
  }
}
