import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:printing/printing.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/parsers.dart';
import '../../../../core/utils/error_handler.dart';
import '../../../../core/widgets/barcode_scanner_screen.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/models/auth_state.dart';

class CartItem {
  final String productoId;
  final String nombre;
  final String? codigoBarras;
  final double precioUnitario;
  final double precioCosto;
  double cantidad;
  double descuentoItem;

  CartItem(
      {required this.productoId,
      required this.nombre,
      this.codigoBarras,
      required this.precioUnitario,
      required this.precioCosto,
      this.cantidad = 1,
      this.descuentoItem = 0});

  double get subtotal => (precioUnitario - descuentoItem) * cantidad;
}

class CartNotifier extends Notifier<List<CartItem>> {
  @override
  List<CartItem> build() {
    // Retener el borrador durante una expiración; descartarlo al cerrar sesión
    // explícitamente o al entrar con otra cuenta.
    ref.keepAlive();
    final auth=ref.read(authProvider);
    var owner=auth is AuthAuthenticated?auth.user.id:null;
    ref.listen(authProvider,(_,next){
      if(next is AuthUnauthenticated){state=[];owner=null;}
      if(next is AuthAuthenticated){
        if(owner!=null&&owner!=next.user.id)state=[];
        owner=next.user.id;
      }
    });
    return [];
  }

  void addOrUpdate(CartItem newItem) {
    final idx = state.indexWhere((i) => i.productoId == newItem.productoId);
    if (idx >= 0) {
      state = [
        ...state.sublist(0, idx),
        CartItem(
            productoId: state[idx].productoId,
            nombre: state[idx].nombre,
            codigoBarras: state[idx].codigoBarras,
            precioUnitario: state[idx].precioUnitario,
            precioCosto: state[idx].precioCosto,
            cantidad: state[idx].cantidad + 1),
        ...state.sublist(idx + 1)
      ];
    } else {
      state = [...state, newItem];
    }
  }

  void updateQty(String productoId, double qty) {
    if (qty <= 0) {
      remove(productoId);
      return;
    }
    state = state
        .map((i) => i.productoId == productoId
            ? CartItem(
                productoId: i.productoId,
                nombre: i.nombre,
                codigoBarras: i.codigoBarras,
                precioUnitario: i.precioUnitario,
                precioCosto: i.precioCosto,
                cantidad: qty)
            : i)
        .toList();
  }

  void remove(String productoId) {
    state = state.where((i) => i.productoId != productoId).toList();
  }

  void clear() => state = [];
  double get subtotal => state.fold(0, (s, i) => s + i.subtotal);
  double get total => subtotal;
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
  List<Map<String, dynamic>> _searchResults = [];
  Timer? _searchDebounce;
  int _searchRequest = 0;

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
    _searchRequest++;
    if (q.length < 2) {
      setState(() => _searchResults = []);
      return;
    }
    _searchDebounce =
        Timer(const Duration(milliseconds: 250), () => _searchProducts(q));
  }

  Future<void> _searchProducts(String q) async {
    final request = _searchRequest;
    if (q.length < 2) {
      setState(() => _searchResults = []);
      return;
    }
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio.get(ApiConstants.productos,
          queryParameters: {'search': q, 'limit': '10', 'activo': 'true'});
      if (!mounted || request != _searchRequest) return;
      setState(() => _searchResults =
          List<Map<String, dynamic>>.from(resp.data['data'] as List));
    } catch (_) {}
  }

  Future<void> _searchBarcode(String rawCode) {
    final code = rawCode.trim();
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
      _addToCart(resp.data['data'] as Map<String, dynamic>);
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

  void _addToCart(Map<String, dynamic> prod) {
    _searchDebounce?.cancel();
    _searchRequest++;
    ref.read(cartProvider.notifier).addOrUpdate(CartItem(
          productoId: prod['id'] as String,
          nombre: prod['nombre'] as String,
          codigoBarras: prod['codigo_barras'] as String?,
          precioUnitario: toDouble(prod['precio_venta']),
          precioCosto: toDouble(prod['precio_costo']),
        ));
    setState(() => _searchResults = []);
    _searchCtrl.clear();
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
                  'cantidad': i.cantidad,
                  'descuento_item': i.descuentoItem,
                }))
            .toList(),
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
      if (mounted) setState(() => _processing = false);
    }
  }

  // ── Imprimir recibo PDF (web-safe) ──
  Future<void> _printRecibo(Map<String, dynamic> venta) async {
    try {
      final response = await ref.read(dioProvider).get<List<int>>(
        '${ApiConstants.ventas}/${venta['id']}/recibo',
        queryParameters: {'format': 'pdf'},
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = Uint8List.fromList(response.data!);
      await Printing.sharePdf(
          bytes: bytes,
          filename: 'recibo-${venta['numero_recibo'] ?? 'venta'}.pdf');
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
    Widget constrainItems(Widget child) => isWide
        ? Expanded(child: child)
        : SizedBox(
            height: cart.isEmpty ? 140 : (cart.length * 88.0).clamp(100, 320),
            child: child);

    Widget posPanel = Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          // Header con info de caja y botón de cerrar
          Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Punto de Venta',
                    style: Theme.of(context).textTheme.headlineMedium),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: AppColors.success.withValues(alpha: 0.3)),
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
              ]),
          const SizedBox(height: 16),
          TextField(
              controller: _barcodeCtrl,
              focusNode: _barcodeFocus,
              autofocus: isWide,
              enabled: !_processing,
              textInputAction: TextInputAction.done,
              onEditingComplete: () {},
              decoration: InputDecoration(
                  labelText: 'Escanear código de barras',
                  prefixIcon: const Icon(Icons.barcode_reader),
                  hintText: 'Escanea o escribe el código',
                  suffixIcon: IconButton(
                      tooltip: 'Escanear con cámara',
                      onPressed: _processing ? null : _scanCamera,
                      icon: const Icon(Icons.camera_alt_outlined))),
              onSubmitted: _searchBarcode),
          const SizedBox(height: 12),
          TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                  labelText: 'Buscar producto por nombre',
                  prefixIcon: Icon(Icons.search)),
              onChanged: _queueSearch),
          if (_searchResults.isNotEmpty)
            Container(
                margin: const EdgeInsets.only(top: 4),
                decoration: BoxDecoration(
                    color: context.colors.surface,
                    border: Border.all(color: context.colors.border),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: const [
                      BoxShadow(color: Colors.black12, blurRadius: 8)
                    ]),
                child: ListView(
                    shrinkWrap: true,
                    children: _searchResults
                        .map((p) => ListTile(
                            title: Text(p['nombre'] as String),
                            subtitle: Text(
                                'Bs. ${p['precio_venta']} · Stock: ${p['stock_actual']}'),
                            trailing: IconButton(
                                icon: const Icon(Icons.add_circle,
                                    color: AppColors.primary),
                                onPressed: () => _addToCart(p)),
                            onTap: () => _addToCart(p)))
                        .toList())),
        ]));

    Widget cartPanel = Container(
        color: context.colors.surface,
        child: Column(
            mainAxisSize: isWide ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Container(
                  padding: const EdgeInsets.all(16),
                  color: AppColors.primary,
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Carrito',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 18)),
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
                        return ListTile(
                            title: Text(item.nombre,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w500, fontSize: 13)),
                            subtitle: Text(
                                'Bs. ${item.precioUnitario.toStringAsFixed(2)} c/u'),
                            leading: IconButton(
                                icon: const Icon(Icons.remove_circle_outline,
                                    color: AppColors.error, size: 20),
                                onPressed: () => cartNotifier.updateQty(
                                    item.productoId, item.cantidad - 1)),
                            trailing:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(
                                  item.cantidad == item.cantidad.roundToDouble()
                                      ? '${item.cantidad.toInt()}'
                                      : item.cantidad.toStringAsFixed(2),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(width: 8),
                              IconButton(
                                  icon: const Icon(Icons.add_circle_outline,
                                      color: AppColors.primary, size: 20),
                                  onPressed: () => cartNotifier.updateQty(
                                      item.productoId, item.cantidad + 1)),
                              SizedBox(
                                  width: 80,
                                  child: Text(
                                      'Bs.${item.subtotal.toStringAsFixed(2)}',
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.primary))),
                            ]));
                      })),
              Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                      border: Border(
                          top: BorderSide(color: context.colors.border))),
                  child: Column(children: [
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('TOTAL:',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 18)),
                          Text('Bs. ${cartNotifier.total.toStringAsFixed(2)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                  color: AppColors.primary)),
                        ]),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(borderRadius: BorderRadius.circular(18),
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
                              labelText: 'Monto entregado', prefixText: 'Bs. ', hintText: '0.00'),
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
                      Text('Escanee el QR para pagar',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: context.colors.textSecondary,
                              fontSize: 12)),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                        width: double.infinity,
                        height: 52,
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
                                    : 'Cobrar Bs. ${cartNotifier.total.toStringAsFixed(2)}',
                                style: const TextStyle(fontSize: 16)))),
                  ])),
            ]));

    if (isWide) {
      return Row(children: [
        Expanded(flex: 3, child: posPanel),
        Container(width: 1, color: context.colors.border),
        SizedBox(width: 360, child: cartPanel)
      ]);
    }
    return ListView(
        key: const Key('mobile-pos-scroll'), children: [posPanel, cartPanel]);
  }
}
