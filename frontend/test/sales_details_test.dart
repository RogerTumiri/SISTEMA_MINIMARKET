import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/sales/presentation/screens/sales_screen.dart';

class _Auth extends AuthNotifier {
  _Auth(this.role);
  final String role;

  @override
  AuthState build() => AuthAuthenticated(
      token: 'test',
      user: UsuarioModel(
          id: 'user',
          nombreCompleto: 'Vendedor de prueba',
          username: 'demo',
          email: 'demo@example.invalid',
          rol: role));
}

final _sale = <String, dynamic>{
  'id': 'sale',
  'numero_recibo': 'V-20261019-00001',
  'estado': 'COMPLETADA',
  'created_at': '2026-10-19T14:30:00.000Z',
  'total': 1234.50,
  'subtotal': 1234.50,
  'usuario': {'nombre_completo': 'Vendedor con un nombre bastante largo'},
  'items': [
    {
      'nombre_producto': 'Producto de prueba con una descripción larga',
      'cantidad': 1,
      'precio_unitario': 1234.50,
      'subtotal': 1234.50,
    }
  ],
  'pagos': [
    {'metodo_pago': 'EFECTIVO', 'monto': 1234.50}
  ],
};

Future<void> _mount(WidgetTester tester,
    {String role = 'VENDEDOR', double width = 800, bool dark = false}) async {
  tester.view.physicalSize = Size(width, 820);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final dio = Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
        'data': [_sale],
        'meta': {'total': 1}
      }));
    }));
  addTearDown(dio.close);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        authProvider.overrideWith(() => _Auth(role)),
      ],
      child: MaterialApp(
          theme: (dark ? AppTheme.darkTheme : AppTheme.theme).copyWith(
              textTheme: ThemeData(fontFamily: 'TestRoboto').textTheme),
          home: const SalesScreen())));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    final font = FontLoader('TestRoboto');
    font.addFont(Future.value(ByteData.sublistView(
        await File('test/fonts/Roboto-Regular.ttf').readAsBytes())));
    await font.load();
  });

  testWidgets('seller receipt offers PDF but no forbidden cancellation',
      (tester) async {
    await _mount(tester);
    expect(find.text('Productos más vendidos'), findsOneWidget);
    expect(find.text('Producto de prueba con una descripción larga'),
        findsOneWidget);
    await tester.tap(find.text('V-20261019-00001'));
    await tester.pumpAndSettle();
    expect(find.text('Recibo'), findsOneWidget);
    expect(find.text('Anular'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('sale summary and administrator detail fit 320 px dark=$dark',
        (tester) async {
      await _mount(tester, role: 'ADMINISTRADOR', width: 320, dark: dark);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('V-20261019-00001'));
      await tester.pumpAndSettle();
      expect(find.text('Recibo'), findsOneWidget);
      expect(find.text('Anular'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
