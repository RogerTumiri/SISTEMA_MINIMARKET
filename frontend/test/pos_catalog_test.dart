import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/widgets/product_card.dart';
import 'package:minimarket_flutter/features/pos/presentation/screens/pos_screen.dart';

const _pack = {'id': 'pack6', 'nombre': 'Paquete x6', 'unidades': 6, 'precio_venta': 50};
final _products = [
  {
    'id': 'coca2', 'nombre': 'Coca-Cola', 'presentacion': '2 L', 'nombre_completo': 'Coca-Cola 2 L',
    'precio_venta': 9, 'stock_actual': 8, 'stock_minimo': 2, 'categoria_id': 1, 'unidad_medida': 'und',
    'presentaciones': [_pack]
  },
  {
    'id': 'coca3', 'nombre': 'Coca-Cola', 'presentacion': '3 L', 'nombre_completo': 'Coca-Cola 3 L',
    'precio_venta': 13, 'stock_actual': 2, 'stock_minimo': 2, 'categoria_id': 1, 'unidad_medida': 'und',
    'presentaciones': []
  },
  {
    'id': 'papas', 'nombre': 'Papas', 'presentacion': null, 'nombre_completo': 'Papas',
    'precio_venta': 5, 'stock_actual': 0, 'stock_minimo': 1, 'categoria_id': null, 'unidad_medida': 'und',
    'presentaciones': []
  },
];

void main() {
  test('cart: lines by product and presentation, stock in base units', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final cart = container.read(cartProvider.notifier);
    const pack = SalePack(id: 'pack6', nombre: 'Paquete x6', unidades: 6, precio: 50);
    CartItem item({SalePack? p}) => CartItem(
        productoId: 'coca2', nombre: 'Coca-Cola 2 L', unidad: 'und', precioBase: 9, stock: 8, packs: const [pack], pack: p);
    expect(cart.addOrUpdate(item()), isTrue);
    expect(cart.addOrUpdate(item()), isTrue);
    expect(cart.addOrUpdate(item(p: pack)), isTrue, reason: '2 unidades + 1 paquete = 8 unidades base');
    expect(container.read(cartProvider).map((i) => i.key), ['coca2|', 'coca2|pack6']);
    expect(cart.baseUnits('coca2'), 8);
    expect(cart.total, 68);
    expect(cart.addOrUpdate(item()), isFalse, reason: 'el paquete ya comprometió el stock');
    expect(cart.updateQty('coca2|pack6', 2), isFalse);
    expect(cart.updateQty('coca2|', 1), isTrue);
    expect(cart.setPack('coca2|', pack), isFalse, reason: 'dos paquetes superan el stock');
    cart.remove('coca2|pack6');
    expect(cart.setPack('coca2|', pack), isTrue);
    expect(container.read(cartProvider).single.unidadesBase, 6);
    expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(newSaleKey()), isTrue);
    expect(newSaleKey(), isNot(newSaleKey()));
  });

  testWidgets('catalog filters come from categories; scan, cart and single charge', (tester) async {
    tester.view.physicalSize = const Size(1500, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final catalogQueries = <Map<String, dynamic>>[];
    final sales = <Map<String, dynamic>>[];
    final pending = Completer<void>();
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) async {
        dynamic data = <String, dynamic>{};
        Map<String, dynamic>? meta;
        if (r.path == '/cajas/activa') data = {'id': 'caja', 'monto_apertura': 0};
        if (r.path == '/categorias') {
          data = [
            {'id': 1, 'nombre': 'Bebidas'},
            {'id': 5, 'nombre': 'Snacks'},
            {'id': 9, 'nombre': 'Lácteos'}
          ];
        }
        if (r.path == '/productos/catalogo') {
          catalogQueries.add(Map<String, dynamic>.from(r.queryParameters));
          final category = r.queryParameters['categoriaId'];
          final search = '${r.queryParameters['search'] ?? ''}'.toLowerCase();
          data = _products
              .where((p) => category == null || '${p['categoria_id']}' == '$category')
              .where((p) => search.split(' ').every((t) => '${p['nombre_completo']}'.toLowerCase().contains(t)))
              .toList();
          meta = {'hasNextPage': false};
        }
        if (r.path.contains('/barcode/')) {
          data = {..._products[0], 'presentacion_escaneada': _pack};
        }
        if (r.path == '/ventas' && r.method == 'POST') {
          sales.add(Map<String, dynamic>.from(r.data as Map));
          await pending.future; // la respuesta tarda: el segundo clic no debe reenviar
          data = {'id': 'v1', 'numero_recibo': 'REC-1', 'total': 59, 'vuelto': 41, 'duplicada': false};
        }
        h.resolve(Response(requestOptions: r, statusCode: 200, data: {'data': data, if (meta != null) 'meta': meta}));
      }));
    addTearDown(dio.close);
    await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: const MaterialApp(home: Scaffold(body: PosScreen()))));
    await tester.pumpAndSettle();

    // Filtros: Todos, Frecuentes y las categorías configuradas (sin lista fija).
    for (final label in ['Todos', 'Frecuentes', 'Bebidas', 'Snacks', 'Lácteos']) {
      expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
    }
    expect(find.byType(ProductCard), findsNWidgets(3), reason: 'sin categoría también aparece en Todos');
    expect(find.text('Coca-Cola 2 L'), findsOneWidget);
    expect(find.text('Coca-Cola 3 L'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Bebidas'));
    await tester.pumpAndSettle();
    expect(catalogQueries.last['categoriaId'], '1');
    expect(find.byType(ProductCard), findsNWidgets(2));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Frecuentes'));
    await tester.pumpAndSettle();
    expect(catalogQueries.last['filtro'], 'frecuentes');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Todos'));
    await tester.pumpAndSettle();

    // La búsqueda distingue tamaños.
    await tester.enterText(find.byKey(const Key('pos-search')), 'coca 3');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(catalogQueries.last['search'], 'coca 3');
    expect(find.byType(ProductCard), findsOneWidget);
    await tester.enterText(find.byKey(const Key('pos-search')), '');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    // Pulsar una tarjeta agrega al carrito; la línea muestra producto con tamaño,
    // precio unitario, cantidad editable y subtotal.
    await tester.tap(find.byKey(const ValueKey('pos-card-coca3')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pos-card-coca3')));
    await tester.pump();
    expect(find.byKey(const Key('cart-subtotal-coca3|')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('cart-subtotal-coca3|'))).data, 'Bs. 26.00');
    expect(find.text('Bs. 13.00 por und'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pos-card-coca3')));
    await tester.pump();
    expect(find.textContaining('No hay más existencias de Coca-Cola 3 L'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pos-card-papas')));
    await tester.pump();
    expect(find.textContaining('Papas no tiene existencias'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('cart-qty-coca3|')), '1');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('cart-subtotal-coca3|'))).data, 'Bs. 13.00');

    // El escáner mantiene el foco y el código de un paquete agrega el paquete.
    final scanner = find.widgetWithText(TextField, 'Escanear código de barras');
    expect(tester.widget<TextField>(scanner).focusNode!.hasFocus, isTrue);
    await tester.enterText(scanner, '7791234567890');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Bs. 50.00 por Paquete x6'), findsOneWidget);
    expect(find.text('= 6 und del stock'), findsOneWidget);
    expect(tester.widget<TextField>(scanner).focusNode!.hasFocus, isTrue, reason: 'listo para el siguiente producto');
    expect(find.text('Cobrar Bs. 63.00'), findsOneWidget);

    // QR: se muestra al elegirlo y exige confirmación manual.
    await tester.tap(find.text('Efectivo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('QR').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pos-qr-note')), findsOneWidget);
    expect(find.text('Confirmar pago QR · Bs. 63.00'), findsOneWidget);
    expect(sales, isEmpty, reason: 'mostrar el QR no registra la venta');
    await tester.tap(find.text('QR').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Efectivo').last);
    await tester.pumpAndSettle();

    // Efectivo: monto recibido y cambio; doble clic = un solo cobro.
    // Los avisos de stock ya se cerraron y no tapan el botón de cobro.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Monto entregado'), '100');
    await tester.pump();
    expect(find.text('Bs. 37.00'), findsOneWidget);
    await tester.tap(find.text('Cobrar Bs. 63.00'));
    await tester.pump();
    await tester.tap(find.text('Procesando...'), warnIfMissed: false);
    await tester.pump();
    pending.complete();
    await tester.pumpAndSettle();
    expect(sales.length, 1);
    final body = sales.single;
    expect(RegExp(r'^[0-9a-f-]{36}$').hasMatch('${body['clave_idempotencia']}'), isTrue);
    expect(body['items'], [
      {'producto_id': 'coca3', 'cantidad': 1.0},
      {'producto_id': 'coca2', 'presentacion_id': 'pack6', 'cantidad': 1.0},
    ]);
    expect((body['items'] as List).any((i) => (i as Map).containsKey('precio_unitario')), isFalse,
        reason: 'el precio lo decide el servidor');
    expect(find.text('Venta Registrada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
