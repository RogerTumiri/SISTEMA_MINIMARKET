import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/products/presentation/screens/products_screen.dart';

class _Admin extends AuthNotifier {
  @override
  AuthState build() => AuthAuthenticated(
      token: 'test',
      user: UsuarioModel(
          id: 'qa', nombreCompleto: 'QA', username: 'qa', email: 'qa@example.invalid', rol: 'ADMINISTRADOR'));
}

void main() {
  testWidgets('photo-pending filter lists illustrative images and marks their cards', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final queries = <Map<String, dynamic>>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        queries.add(Map<String, dynamic>.from(r.queryParameters));
        final pendingOnly = r.queryParameters['fotoPendiente'] == 'true';
        final items = [
          {'id': 'real', 'nombre': 'Coca Cola', 'nombre_completo': 'Coca Cola', 'imagen_url': '/x.webp',
            'imagen_ilustrativa': false, 'precio_venta': 10, 'stock_actual': 5, 'stock_minimo': 1},
          {'id': 'ilus', 'nombre': 'Lix Coco', 'nombre_completo': 'Lix Coco 2,5 L', 'imagen_url': '/y.webp',
            'imagen_ilustrativa': true, 'precio_venta': 9, 'stock_actual': 5, 'stock_minimo': 1},
        ].where((p) => !pendingOnly || p['imagen_ilustrativa'] == true).toList();
        h.resolve(Response(requestOptions: r, statusCode: 200, data: {
          'data': items,
          'meta': {'total': items.length, 'fotosPendientes': 1}
        }));
      }));
    addTearDown(dio.close);
    await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio), authProvider.overrideWith(_Admin.new)],
        child: const MaterialApp(home: Scaffold(body: ProductsScreen()))));
    await tester.pumpAndSettle();

    expect(find.text('Fotos pendientes (1)'), findsOneWidget);
    expect(find.byKey(const Key('photo-pending-badge')), findsOneWidget, reason: 'solo la imagen ilustrativa');
    await tester.tap(find.byKey(const Key('filter-photo-pending')));
    await tester.pumpAndSettle();
    expect(queries.last['fotoPendiente'], 'true');
    expect(find.text('Lix Coco 2,5 L'), findsOneWidget);
    expect(find.text('Coca Cola'), findsNothing);
    await tester.tap(find.byKey(const Key('filter-photo-pending')));
    await tester.pumpAndSettle();
    expect(queries.last.containsKey('fotoPendiente'), isFalse);
    expect(tester.takeException(), isNull);
  });
}
