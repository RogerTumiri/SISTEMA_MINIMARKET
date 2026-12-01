import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/core/widgets/product_ranking_chart.dart';
import 'package:minimarket_flutter/features/reports/presentation/widgets/sales_report_panel.dart';

final data = <String, dynamic>{
  'resumen': {
    'monto_total': 558.2,
    'total_ventas': 4,
    'ticket_promedio': 139.55,
    'total_anuladas': 1,
    'total_impuestos': 18.2,
    'por_metodo_pago': {'EFECTIVO': 358.2, 'QR': 200},
    'cobrado_pos': 558.2,
    'importe_historico': 0,
    'distribucion_pagos': [
      {'metodo': 'EFECTIVO', 'origen': 'POS', 'etiqueta': 'Efectivo', 'monto': 358.2, 'porcentaje': 64.17},
      {'metodo': 'QR', 'origen': 'POS', 'etiqueta': 'QR', 'monto': 200, 'porcentaje': 35.83},
    ]
  },
  'ganancias': {
    'ganancia_bruta': 280,
    'costo_total': 260,
    'margen_porcentaje': 51.85
  },
  'agrupacion': 'día',
  'serie': List.generate(
      7,
      (i) => {
            'etiqueta': '${i + 11} oct',
            'monto': [0, 113, 45.2, 0, 100, 0, 300][i]
          }),
  'top_productos': [
    {'producto_id': 'a', 'nombre': 'Coca Cola', 'cantidad': 20, 'monto': 400},
    {'producto_id': 'b', 'nombre': 'Galleta', 'cantidad': 14, 'monto': 140},
  ],
};

void main() {
  setUpAll(() async {
    for (final name in ['Roboto', 'Inter']) {
      final font = FontLoader(name)
        ..addFont(Future.value(ByteData.sublistView(
            await File('test/fonts/Roboto-Regular.ttf').readAsBytes())));
      await font.load();
    }
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
  });
  for (final dark in [false, true]) {
    testWidgets(
        'report compact cards and readable chart ${dark ? 'mobile' : 'desktop'}',
        (tester) async {
      tester.view.physicalSize =
          dark ? const Size(390, 1100) : const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: dark ? AppTheme.darkTheme : AppTheme.theme,
              home: Scaffold(
                  body: SalesReportPanel(
                      data: data,
                      profits: const {},
                      desde: DateTime(2026, 10, 11),
                      hasta: DateTime(2026, 10, 17))))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
          tester.getSize(find.byType(ReportCard).first).height, lessThan(180));
      await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile(
              'goldens/report_${dark ? 'mobile_dark' : 'desktop'}.png'));
      await tester.scrollUntilVisible(find.text('Top 10 productos'), 350,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Coca Cola'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
      'ranking animates once, preserves fractional units and respects reduced motion',
      (tester) async {
    Future<void> mount(bool reduced) async => tester.pumpWidget(MaterialApp(
        theme: AppTheme.theme,
        home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Scaffold(
                body: ProductRankingChart(products: const [
              {'nombre': 'Arroz integral', 'cantidad': 2.5, 'monto': 50},
              {'nombre': 'Azúcar', 'cantidad': 1, 'monto': 100},
            ])))));
    await mount(false);
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator).first)
            .value,
        0);
    await tester.pump(const Duration(milliseconds: 200));
    final middle = tester
        .widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator).first)
        .value!;
    expect(middle, greaterThan(0));
    expect(middle, lessThan(1));
    await tester.pumpAndSettle();
    expect(find.text('2.5 unidades'), findsOneWidget);
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator).first)
            .value,
        1);
    await tester.pumpWidget(const SizedBox());
    await mount(true);
    await tester.pump();
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator).first)
            .value,
        1);
    expect(tester.takeException(), isNull);
  });
}

