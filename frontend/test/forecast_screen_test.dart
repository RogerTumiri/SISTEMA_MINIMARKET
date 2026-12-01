import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/features/ai/presentation/screens/ai_screen.dart';

void main() {
  setUpAll(() async {
    for (final name in ['Roboto', 'Inter']) {
      final font = FontLoader(name)
        ..addFont(Future.value(ByteData.sublistView(
            await File('test/fonts/Roboto-Regular.ttf').readAsBytes())));
      await font.load();
    }
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  for (final width in [320.0, 1440.0]) {
    testWidgets('whole units and clear weekly charts fit width $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final history = List.generate(
          65,
          (i) => {
                'fecha': DateTime(2026, 9, 1)
                    .add(Duration(days: i))
                    .toIso8601String()
                    .substring(0, 10),
                'cantidad': i % 7
              });
      final future = List.generate(
          30,
          (i) => {
                'fecha': DateTime(2026, 11, 5)
                    .add(Duration(days: i))
                    .toIso8601String()
                    .substring(0, 10),
                'cantidad': i < 28 ? [4, 4, 4, 4, 4, 3, 3][i % 7] : 5
              });
      final product = {
        'producto_id': 'yogurt',
        'nombre_producto': 'Yogurt',
        'stock_actual': 99,
        'stock_minimo': 5,
        'algoritmo': 'Prophet',
        'predicciones': {'7_dias': 26, '14_dias': 52, '30_dias': 114},
        'metricas': {'mae': 2.23},
        'reposicion': {
          'stock_actual': 99,
          'stock_minimo': 5,
          'demanda_30_dias': 114,
          'cantidad_sugerida': 20,
          'dias_cobertura': 26,
          'prioridad': 'planificar',
          'motivo':
              'Cubrir 114 unidades estimadas para 30 días y mantener al menos 5 de reserva.'
        },
        'evaluacion': {
          'dias_historial': 65,
          'dias_validacion': 30,
          'historial_diario': history,
          'pronostico_diario': future,
          'origen': {
            'unidad': 'und',
            'ventas_simuladas': 45,
            'ventas_reales': 0
          },
          'candidatos': {
            'Prophet': {'mae': 2.23},
            'Naive': {'mae': 3.1}
          }
        },
      };
      var approvals = 0;
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
          if (r.method == 'PATCH') {
            approvals++;
            expect(r.data['cantidad_aprobada'], 20);
          }
          h.resolve(Response(requestOptions: r, statusCode: 200, data: {
            'data': r.path.contains('predicciones')
                ? [
                    product,
                    if (width >= 1000)
                      {
                        ...product,
                        'producto_id': 'cracker',
                        'nombre_producto': 'Cracker'
                      }
                  ]
                : r.queryParameters['estado'] == 'APROBADA'
                    ? []
                    : [
                        {
                          'id': 'sug',
                          'producto_id': 'yogurt',
                          'estado': 'PENDIENTE',
                          'proveedor_nombre': 'Distribuidora',
                          'cantidad_sugerida': 20
                        }
                      ]
          }));
        }));
      await tester.pumpWidget(ProviderScope(
          overrides: [dioProvider.overrideWithValue(dio)],
          child:
              MaterialApp(theme: AppTheme.darkTheme, home: const AiScreen())));
      await tester.pumpAndSettle();
      expect(find.text('26'), findsWidgets);
      expect(find.text('114'), findsWidgets);
      expect(find.text('Ventas por semana'), findsWidgets);
      expect(find.textContaining('Origen del historial:'), findsNothing);
      expect(find.textContaining(' L'), findsNothing);
      expect(tester.takeException(), isNull);
      if (width >= 1000) {
        final first =
            tester.getRect(find.byKey(const ValueKey('forecast-yogurt')));
        final second =
            tester.getRect(find.byKey(const ValueKey('forecast-cracker')));
        // Un producto por fila, a todo el ancho del contenido.
        expect(second.top, greaterThan(first.bottom));
        expect(first.left, second.left);
        expect(first.width, greaterThan(1000));
        // En escritorio el gráfico queda a la derecha de los pronósticos.
        final chart = tester.getRect(find.text('Ventas por semana').first);
        final tile = tester.getRect(find.text('EN 7 DÍAS').first);
        expect(chart.left, greaterThan(tile.right));
      }
      await expectLater(find.byType(AiScreen),
          matchesGoldenFile('goldens/forecast_units_${width.toInt()}.png'));
      await tester.ensureVisible(find.text('Cómo se calculó').first);
      await tester.tap(find.text('Cómo se calculó').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('45 registros de prueba'), findsOneWidget);
      await tester.tap(find.text('Recompra'));
      await tester.pumpAndSettle();
      expect(find.text('Comprar 20 unidades'), findsWidgets);
      expect(find.text('Stock para unos 26 días'), findsWidgets);
      expect(tester.takeException(), isNull);
      await expectLater(
          find.byType(AiScreen),
          matchesGoldenFile(
              'goldens/replenishment_units_${width.toInt()}.png'));
      await tester.ensureVisible(find.text('Aprobar sugerencia'));
      await tester.tap(find.text('Aprobar sugerencia'));
      await tester.pumpAndSettle();
      expect(approvals, 1);
      await tester.pumpWidget(const SizedBox());
      dio.close();
    });
  }

  testWidgets(
      'network failure is visible and late responses do not update a disposed screen',
      (tester) async {
    final pending = <RequestInterceptorHandler>[];
    final dio = Dio()
      ..interceptors
          .add(InterceptorsWrapper(onRequest: (r, h) => pending.add(h)));
    await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: const MaterialApp(home: AiScreen())));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    for (final handler in pending) {
      handler.reject(DioException(requestOptions: RequestOptions(path: '/qa')));
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    dio.close();
  });

  testWidgets('background execution polls and renders completed results',
      (tester) async {
    var running = false;
    var complete = false;
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        if (r.method == 'POST') running = true;
        h.resolve(Response(requestOptions: r, statusCode: 200, data: {
          'ejecucion': {
            'estado': running && !complete ? 'calculando' : 'terminado'
          },
          'data': complete && r.path.contains('predicciones')
              ? [
                  {
                    'nombre_producto': 'Resultado actualizado',
                    'algoritmo': 'Naive',
                    'predicciones': {}
                  }
                ]
              : [],
        }));
      }));
    await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: const MaterialApp(home: AiScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calcular'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull);
    complete = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Resultado actualizado'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNotNull);
    await tester.pumpWidget(const SizedBox());
    dio.close();
  });

  testWidgets('a slow poll during a long calculation keeps following it',
      (tester) async {
    var running = false;
    var complete = false;
    var failNext = false;
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        if (r.method == 'POST') running = true;
        if (failNext && r.method == 'GET') {
          h.reject(DioException.receiveTimeout(
              timeout: const Duration(seconds: 30), requestOptions: r));
          return;
        }
        h.resolve(Response(requestOptions: r, statusCode: 200, data: {
          'ejecucion': {
            'estado': running && !complete ? 'calculando' : 'terminado'
          },
          'data': complete && r.path.contains('predicciones')
              ? [
                  {
                    'nombre_producto': 'Resultado tras reintento',
                    'algoritmo': 'TSB',
                    'predicciones': {}
                  }
                ]
              : [],
        }));
      }));
    await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: const MaterialApp(home: AiScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calcular'));
    await tester.pump(const Duration(milliseconds: 100));
    failNext = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.textContaining('No se pudieron cargar'), findsNothing);
    failNext = false;
    complete = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Resultado tras reintento'), findsOneWidget);
    expect(find.textContaining('No se pudieron cargar'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    dio.close();
  });
}
