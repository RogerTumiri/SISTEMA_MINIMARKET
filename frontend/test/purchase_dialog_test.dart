import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/features/purchases/presentation/screens/purchase_dialog.dart';

final _soda = {
  'id': 'soda', 'nombre': 'Gaseosa 2L', 'precio_compra': '5.00', 'precio_venta': '9.00',
  'unidad_medida': {'nombre': 'Unidad', 'simbolo': 'und'}
};
final _rice = {
  'id': 'rice', 'nombre': 'Arroz a granel', 'precio_compra': '0.00', 'precio_venta': '12.00',
  'unidad_medida': {'nombre': 'Kilogramo', 'simbolo': 'kg'}
};

void main() {
  test('decimal input, rounding and reference cost', () {
    expect(parseDecimalInput('12,5'), 12.5);
    expect(parseDecimalInput(' 12.5 '), 12.5);
    expect(parseDecimalInput('-1'), isNull);
    expect(parseDecimalInput('abc'), isNull);
    expect(lineSubtotalCents(1500, 1235), 1853);
    expect(formatCents(10 + 20), '0,30');
    expect(referenceCostText(_soda), '5,00');
    expect(referenceCostText(_rice), isNull);
    expect(referenceCostText({'precio_compra': null}), isNull);
    expect(productRequiresWholeQuantity(_soda), isTrue);
    expect(productRequiresWholeQuantity(_rice), isFalse);
  });

  test('pack conversion: packs to base units and unit cost', () {
    // 2 paquetes de 12 botellas a Bs. 60 → 24 botellas, Bs. 120, Bs. 5 por unidad.
    final exact = packConversion(2000, 12000, 6000)!;
    expect(exact.unitsMilli, 24000);
    expect(exact.subtotalCents, 12000);
    expect(exact.unitCost, 5.0);
    // 1 caja de 12 a Bs. 50: el total es exacto y el costo unitario tiene 4 decimales.
    final uneven = packConversion(1000, 12000, 5000)!;
    expect(uneven.subtotalCents, 5000);
    expect(uneven.unitCost, 4.1667);
    expect(packConversion(1500, 2500, 100)!.unitsMilli, 3750);
    expect(packConversion(1001, 1001, 100), isNull, reason: 'más de 3 decimales');
    expect(productDisplayName({'nombre': 'Coca', 'nombre_completo': 'Coca 2 L'}), 'Coca 2 L');
  });

  testWidgets('cost comes from the purchase price, survives edits and totals update',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final posts = <Map<String, dynamic>>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        if (r.method == 'POST') {
          posts.add(Map<String, dynamic>.from(r.data as Map));
          return h.resolve(Response(requestOptions: r, statusCode: 201, data: {'data': {}}));
        }
        if (r.path == '/proveedores') {
          return h.resolve(Response(requestOptions: r, statusCode: 200, data: {'data': []}));
        }
        final search = '${r.queryParameters['search'] ?? ''}'.toLowerCase();
        final found = [_soda, _rice]
            .where((p) => (p['nombre'] as String).toLowerCase().contains(search))
            .toList();
        h.resolve(Response(requestOptions: r, statusCode: 200, data: {'data': found}));
      }));
    addTearDown(dio.close);
    await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: MaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () => showDialog(
                            context: context, builder: (_) => const PurchaseDialog()),
                        child: const Text('Abrir')))))));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    Future<void> pick(String query, String name) async {
      await tester.enterText(find.byKey(const Key('purchase-product')), query);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(ListView), matching: find.text(name)));
      await tester.pumpAndSettle();
    }

    String cost() =>
        tester.widget<TextFormField>(find.byKey(const Key('purchase-cost'))).controller!.text;

    await pick('gas', 'Gaseosa 2L');
    expect(cost(), '5,00', reason: 'precio de compra, nunca el de venta');
    await tester.enterText(find.byKey(const Key('purchase-quantity')), '3');
    await tester.pump();
    expect(find.text('Subtotal: Bs. 15,00'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('purchase-cost')), '6,5');
    await tester.pump();
    expect(find.text('Subtotal: Bs. 19,50'), findsOneWidget);
    await pick('gas', 'Gaseosa 2L');
    expect(cost(), '6,5', reason: 'mismo producto: se respeta el costo editado');

    await pick('arr', 'Arroz a granel');
    expect(cost(), isEmpty, reason: 'sin precio de compra no se inventa 0');
    expect(find.textContaining('no tiene costo registrado'), findsOneWidget);

    await pick('gas', 'Gaseosa 2L');
    expect(cost(), '5,00', reason: 'al cambiar de producto se usa su costo');
    await tester.enterText(find.byKey(const Key('purchase-quantity')), '1,5');
    await tester.tap(find.text('Agregar producto'));
    await tester.pumpAndSettle();
    expect(find.text('Este producto se compra por unidades enteras'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('purchase-quantity')), '3');
    await tester.tap(find.text('Agregar producto'));
    await tester.pumpAndSettle();
    expect(find.text('Total: Bs. 15,00'), findsOneWidget);

    await pick('arr', 'Arroz a granel');
    await tester.enterText(find.byKey(const Key('purchase-quantity')), '1,5');
    await tester.enterText(find.byKey(const Key('purchase-cost')), '12.35');
    await tester.pump();
    expect(find.text('Subtotal: Bs. 18,53'), findsOneWidget);
    await tester.tap(find.text('Agregar producto'));
    await tester.pumpAndSettle();
    expect(find.text('Total: Bs. 33,53'), findsOneWidget);

    await pick('gas', 'Gaseosa 2L');
    await tester.tap(find.text('Agregar producto'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ya está en la compra'), findsOneWidget);

    await tester.tap(find.text('Guardar borrador'));
    await tester.pumpAndSettle();
    final body = posts.single;
    expect(body.containsKey('total'), isFalse);
    final items = body['items'] as List;
    expect(items.map((i) => (i as Map).containsKey('subtotal')), [false, false]);
    expect(items[0], {'producto_id': 'soda', 'cantidad': 3.0, 'precio_unitario': 5.0});
    expect(items[1], {'producto_id': 'rice', 'cantidad': 1.5, 'precio_unitario': 12.35});
    expect(tester.takeException(), isNull);
  });

  testWidgets('purchase by pack shows incoming units and unit cost and sends the presentation',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final posts = <Map<String, dynamic>>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        if (r.method == 'POST') {
          posts.add(Map<String, dynamic>.from(r.data as Map));
          return h.resolve(Response(requestOptions: r, statusCode: 201, data: {'data': {}}));
        }
        if (r.path.contains('ultima-presentacion')) {
          return h.resolve(Response(requestOptions: r, statusCode: 200, data: {'data': null}));
        }
        if (r.path == '/proveedores') {
          return h.resolve(Response(requestOptions: r, statusCode: 200, data: {'data': []}));
        }
        h.resolve(Response(requestOptions: r, statusCode: 200, data: {'data': [_soda]}));
      }));
    addTearDown(dio.close);
    await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: MaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () => showDialog(
                            context: context, builder: (_) => const PurchaseDialog()),
                        child: const Text('Abrir')))))));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('purchase-product')), 'gas');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(ListView), matching: find.text('Gaseosa 2L')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Por paquete o caja'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('purchase-quantity')), findsNothing);
    await tester.enterText(find.byKey(const Key('purchase-pack-count')), '2');
    await tester.enterText(find.byKey(const Key('purchase-pack-units')), '12');
    await tester.enterText(find.byKey(const Key('purchase-pack-cost')), '60');
    await tester.pump();
    expect(find.text('Ingresarán 24 und · Costo por unidad: Bs. 5,00'), findsOneWidget);
    expect(find.text('Subtotal: Bs. 120,00'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('purchase-pack-count')), '1,5');
    await tester.tap(find.text('Agregar producto'));
    await tester.pumpAndSettle();
    expect(find.text('Debe ser un número entero'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('purchase-pack-count')), '2');
    await tester.tap(find.text('Agregar producto'));
    await tester.pumpAndSettle();
    expect(find.text('Total: Bs. 120,00'), findsOneWidget);
    expect(find.textContaining('2 Paquete × 12 = 24 und'), findsOneWidget);

    await tester.tap(find.text('Guardar borrador'));
    await tester.pumpAndSettle();
    expect((posts.single['items'] as List).single, {
      'producto_id': 'soda',
      'presentacion_nombre': 'Paquete',
      'presentacion_cantidad': 2.0,
      'unidades_por_presentacion': 12.0,
      'costo_presentacion': 60.0,
    });
    expect(posts.single['estado'], 'BORRADOR');
    expect(tester.takeException(), isNull);
  });
}
