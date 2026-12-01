import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/features/ai/domain/inventory_need.dart';
import 'package:minimarket_flutter/features/ai/presentation/screens/ai_screen.dart';

/// Un producto por cada `prioridad` que devuelve replenishment_plan.
Map<String, dynamic> product(String id, String name, String? priority,
        {int quantity = 0, Map<String, dynamic>? predictions}) =>
    {
      'producto_id': id,
      'nombre_producto': name,
      'codigo': 'COD-$id',
      'stock_actual': 10,
      'stock_minimo': 5,
      'algoritmo': 'Naive',
      'predicciones': predictions ?? {'7_dias': 7, '14_dias': 14, '30_dias': 30},
      'evaluacion': {},
      'reposicion': {
        'stock_actual': 10,
        'stock_minimo': 5,
        'demanda_30_dias': 30,
        'cantidad_sugerida': quantity,
        'dias_cobertura': 9,
        'prioridad': priority,
        'motivo': 'Motivo de $name',
      },
    };

final products = [
  product('a', 'Leche', 'urgente', quantity: 25),
  product('b', 'Gaseosa', 'planificar', quantity: 12),
  product('c', 'Galleta', 'suficiente'),
  product('d', 'Arroz', 'requiere_revision'),
  product('e', 'Fideo', 'suficiente', predictions: {}),
  product('f', 'Leche chocolatada', 'suficiente'),
];

Future<void> mount(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final dio = Dio()
    ..interceptors.add(InterceptorsWrapper(
        onRequest: (r, h) => h.resolve(Response(
            requestOptions: r,
            statusCode: 200,
            data: {
              'data': r.path.contains('predicciones') ? products : [],
            }))));
  addTearDown(dio.close);
  await tester.pumpWidget(ProviderScope(
      overrides: [dioProvider.overrideWithValue(dio)],
      child: MaterialApp(
          theme: AppTheme.theme,
          home: const MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: AiScreen()))));
  await tester.pumpAndSettle();
}

Set<String> visible(String tab) => find
    .byWidgetPredicate((w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith(
            tab == 'demand' ? 'forecast-' : 'replenishment-'))
    .evaluate()
    .map((e) => (e.widget.key as ValueKey<String>)
        .value
        .replaceFirst(RegExp(r'^(forecast|replenishment)-'), ''))
    .where((id) => id != 'empty')
    .toSet();

Future<void> choose(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  test('la clasificación solo traduce la prioridad del servicio', () {
    expect(products.map(inventoryNeed).toList(), [
      InventoryNeed.reponer,
      InventoryNeed.planificar,
      InventoryNeed.suficiente,
      InventoryNeed.sinDatos,
      InventoryNeed.sinDatos, // sin pronóstico no puede ser "suficiente"
      InventoryNeed.suficiente,
    ]);
    expect(InventoryNeed.suficiente.purchaseLabel, 'Sin necesidad de recompra');
  });

  testWidgets('filtros de Demanda, búsqueda combinada y estado vacío',
      (tester) async {
    await mount(tester);
    expect(visible('demand'), {'a', 'b', 'c', 'd', 'e', 'f'});
    // Contadores por filtro.
    String count(String key) => (tester
            .widgetList<Text>(find.descendant(
                of: find.byKey(Key(key)), matching: find.byType(Text)))
            .last)
        .data!;
    expect(count('demand-filter-null'), '6');
    expect(count('demand-filter-InventoryNeed.reponer'), '1');
    expect(count('demand-filter-InventoryNeed.planificar'), '1');
    expect(count('demand-filter-InventoryNeed.suficiente'), '2');
    expect(count('demand-filter-InventoryNeed.sinDatos'), '2');

    await choose(tester, 'demand-filter-InventoryNeed.reponer');
    expect(visible('demand'), {'a'});
    expect(find.byKey(const Key('demand-rule')), findsOneWidget);
    await choose(tester, 'demand-filter-InventoryNeed.planificar');
    expect(visible('demand'), {'b'});
    await choose(tester, 'demand-filter-InventoryNeed.suficiente');
    expect(visible('demand'), {'c', 'f'});
    await choose(tester, 'demand-filter-InventoryNeed.sinDatos');
    expect(visible('demand'), {'d', 'e'});

    // Filtro + búsqueda: "leche" dentro de Stock suficiente.
    await choose(tester, 'demand-filter-InventoryNeed.suficiente');
    await tester.enterText(find.byKey(const Key('demand-search')), 'leche');
    await tester.pumpAndSettle();
    expect(visible('demand'), {'f'});
    expect(count('demand-filter-null'), '2');
    // Sin coincidencias: estado vacío con acción para ver todos.
    await choose(tester, 'demand-filter-InventoryNeed.planificar');
    expect(visible('demand'), isEmpty);
    expect(find.byKey(const Key('forecast-empty')), findsOneWidget);
    await tester.tap(find.text('Ver todos'));
    await tester.pumpAndSettle();
    expect(visible('demand'), {'a', 'f'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('Recompra usa la misma clasificación que Demanda',
      (tester) async {
    await mount(tester);
    await tester.tap(find.text('Recompra'));
    await tester.pumpAndSettle();
    expect(find.text('2 productos por reponer'), findsOneWidget);
    expect(find.text('Sin necesidad de recompra'), findsWidgets);
    final expected = {
      'InventoryNeed.reponer': {'a'},
      'InventoryNeed.planificar': {'b'},
      'InventoryNeed.suficiente': {'c', 'f'},
      'InventoryNeed.sinDatos': {'d', 'e'},
    };
    for (final entry in expected.entries) {
      await choose(tester, 'purchase-filter-${entry.key}');
      expect(visible('purchase'), entry.value, reason: entry.key);
    }
    await choose(tester, 'purchase-filter-InventoryNeed.reponer');
    expect(find.text('Comprar 25 unidades'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('purchase-search')), 'COD-b');
    await tester.pumpAndSettle();
    expect(visible('purchase'), isEmpty);
    await choose(tester, 'purchase-filter-null');
    expect(visible('purchase'), {'b'});
    expect(tester.takeException(), isNull);
  });
}
