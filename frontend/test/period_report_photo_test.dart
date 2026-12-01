import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/core/widgets/period_picker.dart';
import 'package:minimarket_flutter/features/ai/presentation/screens/ai_screen.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/reports/presentation/widgets/sales_report_panel.dart';
import 'package:minimarket_flutter/features/sales/presentation/screens/sales_screen.dart';

class _Admin extends AuthNotifier {
  @override
  AuthState build() => AuthAuthenticated(
      token: 'test',
      user: UsuarioModel(
          id: 'admin', nombreCompleto: 'Admin', username: 'admin', email: 'a@example.invalid', rol: 'ADMINISTRADOR'));
}

Map<String, dynamic> report(double total) => {
      'resumen': {'monto_total': total, 'total_ventas': 10, 'ticket_promedio': total / 10, 'total_anuladas': 0},
      'ganancias': {'ventas_total': total, 'costo_total': total * .8, 'ganancia_bruta': total * .2, 'margen_porcentaje': 20},
      'serie': [
        for (var i = 0; i < 5; i++) {'etiqueta': '${i + 1} nov', 'monto': total / 5, 'ventas': 2}
      ],
      'ventas_por_producto': [
        for (final n in ['Coca Cola 2 L', 'Galleta Mabel', 'Leche Pil'])
          {'codigo': n.substring(0, 3), 'nombre': n, 'unidades': 3, 'ingresos': 30, 'costo': 20, 'ganancia_bruta': 10, 'margen': 33.3}
      ],
    };

void main() {
  final today = DateTime(2026, 11, 25);
  Future<DateTimeRange?> apply(WidgetTester tester, Future<DateTimeRange?> Function() read) async {
    await tester.tap(find.byKey(const Key('period-apply')));
    await tester.pumpAndSettle();
    return read();
  }

  testWidgets('period picker selects a month of another year, a whole year and a day', (tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    DateTimeRange? result;
    Future<void> openWith(DateTimeRange current) async {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
              body: Builder(
                  builder: (context) => TextButton(
                      onPressed: () async => result = await showPeriodPicker(context, current, today: today),
                      child: const Text('Abrir'))))));
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
    }

    // Mes en curso: abre en la pestaña Mes.
    await openWith(DateTimeRange(start: DateTime(2026, 11, 1), end: today));
    expect(find.text('noviembre de 2026  ·  01/11/2026 al 25/11/2026'), findsOneWidget);
    // Un mes futuro no se puede elegir.
    await tester.tap(find.byKey(const Key('period-month-Dic')));
    await tester.pump();
    expect(find.textContaining('noviembre de 2026'), findsOneWidget);
    await tester.tap(find.byKey(const Key('period-year-back')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('period-month-Mar')));
    await tester.pump();
    await apply(tester, () async => result);
    expect(result, DateTimeRange(start: DateTime(2025, 3, 1), end: DateTime(2025, 3, 31)));

    // Año completo pasado y año en curso (recortado a hoy).
    await openWith(DateTimeRange(start: DateTime(2026, 11, 1), end: today));
    await tester.tap(find.text('Año'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('period-year-2025')));
    await tester.pump();
    await apply(tester, () async => result);
    expect(result, DateTimeRange(start: DateTime(2025, 1, 1), end: DateTime(2025, 12, 31)));
    expect(periodLabel(result!, today: today), 'Año 2025');

    // Un día: el calendario permite cambiar de día (y de año desde su encabezado).
    await openWith(DateTimeRange(start: DateTime(2026, 11, 1), end: today));
    await tester.tap(find.text('Día'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('18'));
    await tester.pump();
    await apply(tester, () async => result);
    expect(result, DateTimeRange(start: DateTime(2026, 11, 18), end: DateTime(2026, 11, 18)));
    expect(periodLabel(result!, today: today), '18/11/2026');
    expect(tester.takeException(), isNull);
  });

  test('period labels recognise months and years in progress', () {
    expect(periodLabel(DateTimeRange(start: DateTime(2026, 11, 1), end: today), today: today), 'noviembre de 2026');
    expect(periodLabel(DateTimeRange(start: DateTime(2026, 1, 1), end: today), today: today), 'Año 2026');
    expect(periodLabel(DateTimeRange(start: DateTime(2026, 10, 3), end: DateTime(2026, 10, 9)), today: today),
        '03/10/2026 — 09/10/2026');
  });

  testWidgets('report compares with the previous period and filters the product table', (tester) async {
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
                body: SalesReportPanel(
                    data: report(1200),
                    previous: report(1000),
                    comparisonLabel: 'vs. mes anterior',
                    profits: const {},
                    desde: DateTime(2026, 11, 1),
                    hasta: today)))));
    await tester.pumpAndSettle();
    expect(find.textContaining('20.0% vs. mes anterior'), findsWidgets);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsWidgets);
    expect(find.text('Galleta Mabel'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('report-product-search')), 'leche');
    await tester.pump();
    expect(find.text('Galleta Mabel'), findsNothing);
    expect(find.text('Leche Pil'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sales and reports only offer real sales', (tester) async {
    final origins = <dynamic>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        origins.add(r.queryParameters['origen']);
        h.resolve(Response(
            requestOptions: r,
            statusCode: 200,
            data: r.path.contains('reportes') ? {'data': report(500)} : {'data': [], 'meta': {'total': 0}}));
      }));
    addTearDown(dio.close);
    for (final reportsOnly in [true, false]) {
      await tester.pumpWidget(ProviderScope(
          overrides: [dioProvider.overrideWithValue(dio), authProvider.overrideWith(_Admin.new)],
          child: MaterialApp(
              theme: AppTheme.theme, home: SalesScreen(key: ValueKey(reportsOnly), reportsOnly: reportsOnly))));
      await tester.pumpAndSettle();
      expect(find.text('Demostración'), findsNothing);
      expect(find.text('Todas'), findsNothing);
      expect(find.text('Historial anterior'), findsOneWidget);
    }
    expect(origins, isNotEmpty);
    expect(origins.every((o) => o == 'real'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('forecast and replenishment cards show the product photo', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        h.resolve(Response(requestOptions: r, statusCode: 200, data: {
          'data': r.path.contains('predicciones')
              ? [
                  {
                    'producto_id': 'chiqui',
                    'nombre_producto': 'Chiquidrink',
                    'imagen_url': '/uploads/img/productos/chiqui.webp',
                    'stock_actual': 7,
                    'stock_minimo': 13,
                    'algoritmo': 'CrostonSBA',
                    'predicciones': {'7_dias': 21, '14_dias': 41, '30_dias': 87},
                    'metricas': {'mae': 1.07},
                    'reposicion': {
                      'stock_actual': 7,
                      'stock_minimo': 13,
                      'demanda_30_dias': 87,
                      'cantidad_sugerida': 95,
                      'dias_cobertura': 2,
                      'prioridad': 'urgente',
                      'motivo': 'Cubrir 87 unidades.'
                    },
                    'evaluacion': {'version': 3, 'historial_diario': [], 'pronostico_diario': [], 'candidatos': {}},
                  },
                  {
                    'producto_id': 'sin-foto',
                    'nombre_producto': 'Sin foto',
                    'predicciones': {'7_dias': 1, '14_dias': 2, '30_dias': 4},
                    'reposicion': {'prioridad': 'suficiente', 'cantidad_sugerida': 0},
                    'evaluacion': {'version': 3, 'historial_diario': [], 'pronostico_diario': [], 'candidatos': {}},
                  }
                ]
              : []
        }));
      }));
    addTearDown(dio.close);
    await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)], child: MaterialApp(theme: AppTheme.theme, home: const AiScreen())));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('forecast-product-photo')), findsOneWidget, reason: 'solo el producto con foto');
    expect(find.byIcon(Icons.shopping_basket_outlined), findsWidgets, reason: 'sin foto se conserva el ícono');
    await tester.tap(find.text('Recompra'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('forecast-product-photo')), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
