import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/router/app_router.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/dashboard/presentation/screens/dashboard_screen.dart';
import 'package:minimarket_flutter/features/pos/presentation/screens/pos_screen.dart';

class _Auth extends AuthNotifier {
  _Auth(this.admin);
  final bool admin;
  AuthState signedIn() => AuthAuthenticated(
      token: 'isolated',
      user: UsuarioModel(
          id: 'isolated',
          nombreCompleto: 'Prueba',
          username: 'prueba',
          email: 'test@example.invalid',
          rol: admin ? 'ADMINISTRADOR' : 'VENDEDOR'));
  @override
  AuthState build() => signedIn();
  void signOut() => state = const AuthUnauthenticated();
  void expire() => state = AuthError('Su sesión expiró, inicie sesión nuevamente');
  void signIn() => state = signedIn();
}

void main() {
  setUpAll(() async {
    final font = FontLoader('TestRoboto');
    font.addFont(Future.value(ByteData.sublistView(
        await File('test/fonts/Roboto-Regular.ttf').readAsBytes())));
    await font.load();
  });

  Future<(ProviderContainer, List<String>)> mount(WidgetTester tester,
      {bool admin = true, void Function(RequestOptions)? inspectRequest}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <String>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        requests.add(request.path);
        inspectRequest?.call(request);
        dynamic data = <dynamic>[];
        if (request.path == '/cajas/activa') {
          data = {'id': 'isolated-cash', 'monto_apertura': 0};
        }
        if (request.path == '/configuracion' ||
            request.path.startsWith('/reportes')) {
          data = <String, dynamic>{};
        }
        if (request.path == '/productos') {
          data = [
            {
              'id': 'product',
              'nombre': 'Arroz',
              'stock_actual': 10,
              'stock_minimo': 2,
              'precio_venta': 12,
              'precio_costo': 8
            }
          ];
        }
        if (request.path == '/ventas' && request.method == 'POST') {
          data = {'id': 'sale-test', 'numero_recibo': 'REC-TEST', 'total': 100, 'vuelto': 0};
        }
        handler
            .resolve(Response(requestOptions: request, statusCode: 200, data: {
          'data': data,
          'meta': {'total': 1}
        }));
      }));
    final container = ProviderContainer(overrides: [
      authProvider.overrideWith(() => _Auth(admin)),
      dioProvider.overrideWithValue(dio),
      dashboardDataProvider.overrideWith((_) async => {'cajaActiva': null}),
    ]);
    addTearDown(container.dispose);
    addTearDown(dio.close);
    final router = container.read(routerProvider);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
            theme: ThemeData(fontFamily: 'TestRoboto'), routerConfig: router)));
    await tester.pumpAndSettle();
    return (container, requests);
  }

  testWidgets(
      'exact payment starts empty and closing receipt preserves the POS navigator',
      (tester) async {
    final submissions = <RequestOptions>[];
    final (container, _) = await mount(tester, inspectRequest: (r) {
      if (r.path == '/ventas' && r.method == 'POST') submissions.add(r);
    });
    container.read(routerProvider).go('/pos');
    await tester.pumpAndSettle();
    container.read(cartProvider.notifier).addOrUpdate(CartItem(
        productoId: 'product', nombre: 'Compra de prueba', precioUnitario: 100, precioCosto: 60));
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, 'Monto entregado');
    await tester.ensureVisible(field);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(tester.widget<TextField>(field).decoration!.hintText, '0.00');
    await tester.enterText(field, '100');
    final pay = find.text('Cobrar Bs. 100.00');
    await tester.ensureVisible(pay);
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(submissions, hasLength(1));
    expect(submissions.single.data['pagos'][0]['monto'], 100);
    expect(find.text('Venta Registrada'), findsOneWidget);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(PosScreen), findsOneWidget);
    expect(container.read(routerProvider).routeInformationProvider.value.uri.path, '/pos');
    expect(container.read(cartProvider), isEmpty);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('module-/products')));
    await tester.pumpAndSettle();
    expect(container.read(routerProvider).routeInformationProvider.value.uri.path, '/products');
  });

  testWidgets('sales filters send complete local days with an explicit UTC zone',
      (tester) async {
    final queries = <RequestOptions>[];
    final (container, _) = await mount(tester, inspectRequest: (r) {
      if (r.queryParameters.containsKey('desde')) queries.add(r);
    });
    container.read(routerProvider).go('/sales');
    await tester.pumpAndSettle();
    container.read(routerProvider).go('/reports');
    await tester.pumpAndSettle();
    expect(queries.map((q) => q.path), containsAll(['/ventas', '/reportes/ventas']));
    for (final request in queries) {
      final start = request.queryParameters['desde'] as String;
      final end = request.queryParameters['hasta'] as String;
      expect(start.endsWith('Z'), isTrue);
      expect(end.endsWith('Z'), isTrue);
      expect(DateTime.parse(start).toLocal().hour, 0);
      expect(DateTime.parse(end).toLocal().hour, 23);
      expect(DateTime.parse(end).toLocal().microsecond, 999);
    }
  });

  testWidgets(
      'module changes preserve POS, cart and filters without repeating startup requests',
      (tester) async {
    final (container, requests) = await mount(tester);
    final router = container.read(routerProvider);
    await tester.tap(find.byKey(const ValueKey('module-/pos')));
    await tester.pumpAndSettle();
    final pos = tester.state(find.byType(PosScreen));
    container.read(cartProvider.notifier).addOrUpdate(CartItem(
        productoId: 'product',
        nombre: 'Arroz',
        precioUnitario: 12,
        precioCosto: 8));
    await tester.tap(find.byKey(const ValueKey('module-/products')));
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, 'Buscar productos...');
    await tester.enterText(search, 'Arroz');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('module-/pos')));
    await tester.pumpAndSettle();
    expect(identical(pos, tester.state(find.byType(PosScreen))), isTrue);
    expect(container.read(cartProvider).single.nombre, 'Arroz');
    expect(requests.where((p) => p == '/cajas/activa').length, 1);
    expect(requests.where((p) => p == '/configuracion').length, 1);
    await tester.tap(find.byKey(const ValueKey('module-/products')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, 'Arroz');
    expect(router.routeInformationProvider.value.uri.path, '/products');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'rapid taps accept the latest destination while the curve is moving',
      (tester) async {
    final (container, _) = await mount(tester);
    for (final route in ['pos', 'products', 'sales', 'pos']) {
      await tester.tap(find.byKey(ValueKey('module-/$route')));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/pos');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'seller routes and sales reports respect the role, including direct URLs',
      (tester) async {
    final (container, requests) = await mount(tester, admin: false);
    final router = container.read(routerProvider);
    expect(find.byKey(const ValueKey('module-/inventory')), findsNothing);
    expect(find.byKey(const Key('more-modules')), findsNothing);
    for (final route in [
      '/inventory',
      '/purchases',
      '/users',
      '/settings',
      '/ai',
      '/reports',
      '/products/new',
      '/products/123/edit',
      '/auditoria'
    ]) {
      router.go(route);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/dashboard');
    }
    router.go('/sales');
    await tester.pumpAndSettle();
    expect(find.text('Reportes'), findsNothing);
    expect(
        requests.any((path) =>
            path.startsWith('/reportes') ||
            path == '/usuarios' ||
            path == '/compras'),
        isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('logging out discards retained screens and the previous cart',
      (tester) async {
    final (container, _) = await mount(tester);
    final router = container.read(routerProvider);
    router.go('/pos');
    await tester.pumpAndSettle();
    container.read(cartProvider.notifier).addOrUpdate(CartItem(
        productoId: 'product',
        nombre: 'Arroz',
        precioUnitario: 12,
        precioCosto: 8));
    (container.read(authProvider.notifier) as _Auth).signOut();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(router.routeInformationProvider.value.uri.path, '/login');
    (container.read(authProvider.notifier) as _Auth).signIn();
    await tester.pumpAndSettle();
    router.go('/pos');
    await tester.pumpAndSettle();
    expect(container.read(cartProvider), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('session expiry retains the cart for the same account', (tester) async {
    final (container, _) = await mount(tester);
    final router=container.read(routerProvider);router.go('/pos');await tester.pumpAndSettle();
    container.read(cartProvider.notifier).addOrUpdate(CartItem(productoId:'product',nombre:'Arroz',precioUnitario:12,precioCosto:8));
    final auth=container.read(authProvider.notifier) as _Auth;
    auth.expire();await tester.pump();await tester.pump(const Duration(milliseconds:300));
    expect(router.routeInformationProvider.value.uri.path,'/login');
    auth.signIn();await tester.pumpAndSettle();router.go('/pos');await tester.pumpAndSettle();
    expect(container.read(cartProvider).single.nombre,'Arroz');
  });
}
