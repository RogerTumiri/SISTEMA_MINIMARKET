import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:minimarket_flutter/core/printing/receipt_printer.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final paper in ReceiptPaper.values) {
    testWidgets(
        'prints ${paper.value} through chooser using document dimensions',
        (tester) async {
      SharedPreferences.setMockInitialValues({'receipt_paper': paper.value});
      var outputs = 0;
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
          if (r.path == '/configuracion') {
            h.resolve(Response(requestOptions: r, data: {
              'data': {'recibo_papel': paper.value}
            }));
            return;
          }
          expect(r.path, '/ventas/sale/recibo');
          expect(r.queryParameters, {'format': 'pdf', 'paper': paper.value});
          h.resolve(Response(
              requestOptions: r,
              data: Uint8List.fromList([37, 80, 68, 70]),
              headers: Headers.fromMap({
                'x-receipt-width': ['164.4'],
                'x-receipt-height': ['180.5']
              }),
              statusCode: 200));
        }));
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (context) => TextButton(
                  onPressed: () => printReceipt(
                          context, dio, {'id': 'sale', 'numero_recibo': 'QA'},
                          output: (bytes, format, name) async {
                        outputs++;
                        expect(bytes, [37, 80, 68, 70]);
                        expect(format.width, 164.4);
                        expect(format.height, 180.5);
                        expect(name, 'recibo-QA');
                        return true;
                      }),
                  child: const Text('Recibo')))));
      await tester.tap(find.text('Recibo'));
      await tester.pumpAndSettle();
      expect(find.text(paper.label), findsOneWidget);
      await tester.tap(find.text('Imprimir'));
      await tester.pumpAndSettle();
      expect(outputs, 1);
      expect((await SharedPreferences.getInstance()).getString('receipt_paper'),
          paper.value);
      dio.close();
    });
  }
  testWidgets('cancel does not download a receipt or print', (tester) async {
    var requests = 0;
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        if (r.path == '/configuracion') {
          h.resolve(Response(requestOptions: r, data: {'data': {}}));
          return;
        }
        requests++;
        h.reject(DioException(requestOptions: r));
      }));
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => printReceipt(context, dio, {'id': 'sale'},
                        output: (_, __, ___) async {
                      fail('Printed after cancel');
                    }),
                child: const Text('Recibo')))));
    await tester.tap(find.text('Recibo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(requests, 0);
    dio.close();
  });
  testWidgets('thermal paper chooser fits a 320 pixel phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(
          onRequest: (r, h) =>
              h.resolve(Response(requestOptions: r, data: {'data': {}}))));
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => printReceipt(context, dio, {'id': 'qa'}),
                child: const Text('Recibo')))));
    await tester.tap(find.text('Recibo'));
    await tester.pumpAndSettle();
    expect(find.text('Imprimir'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    dio.close();
  });
  testWidgets(
      'remembered direct print skips paper chooser and opens output once',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'receipt_paper': '58mm', 'receipt_auto_print': true});
    var prints = 0;
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        if (r.path == '/configuracion') {
          h.resolve(Response(requestOptions: r, data: {
            'data': {'recibo_papel': '58mm', 'recibo_dialogo_directo': 'true'}
          }));
          return;
        }
        expect(r.queryParameters['paper'], '58mm');
        h.resolve(Response(
            requestOptions: r,
            data: Uint8List.fromList([37, 80, 68, 70]),
            headers: Headers.fromMap({
              'x-receipt-width': ['164.4'],
              'x-receipt-height': ['180']
            })));
      }));
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => printReceipt(context, dio, {'id': 'qa'},
                        output: (_, __, ___) async {
                      prints++;
                      return true;
                    }),
                child: const Text('Recibo')))));
    await tester.tap(find.text('Recibo'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(prints, 1);
    dio.close();
  });
  testWidgets(
      'branch changes fetch a fresh profile and ignore global legacy preferences',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'receipt_paper': 'a4', 'receipt_auto_print': true});
    var branch = 'jumbo';
    final papers = <String>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        if (r.path == '/configuracion') {
          h.resolve(Response(requestOptions: r, data: {
            'data': {
              'recibo_papel': branch == 'jumbo' ? '58mm' : '80mm',
              'recibo_dialogo_directo': 'true'
            }
          }));
          return;
        }
        papers.add(r.queryParameters['paper']);
        h.resolve(Response(
            requestOptions: r,
            data: Uint8List.fromList([37, 80, 68, 70]),
            headers: Headers.fromMap({
              'x-receipt-width': ['164.4'],
              'x-receipt-height': ['180']
            })));
      }));
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => printReceipt(context, dio, {'id': 'qa'},
                    output: (_, __, ___) async => true),
                child: const Text('Recibo')))));
    await tester.tap(find.text('Recibo'));
    await tester.pumpAndSettle();
    branch = 'lider';
    await tester.tap(find.text('Recibo'));
    await tester.pumpAndSettle();
    expect(papers, ['58mm', '80mm']);
    dio.close();
  });
}
