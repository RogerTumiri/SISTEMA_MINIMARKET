import 'package:dio/dio.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/products/presentation/screens/products_screen.dart';
import 'package:minimarket_flutter/features/pos/presentation/screens/pos_screen.dart';
import 'package:minimarket_flutter/features/sales/presentation/screens/sales_screen.dart';
import 'package:minimarket_flutter/features/inventory/presentation/screens/inventory_screen.dart';
import 'package:minimarket_flutter/features/purchases/presentation/screens/purchases_screen.dart';
import 'package:minimarket_flutter/features/ai/presentation/screens/ai_screen.dart';
import 'package:minimarket_flutter/features/users/presentation/screens/users_screen.dart';
import 'package:minimarket_flutter/features/settings/presentation/screens/settings_screen.dart';

class _Auth extends AuthNotifier {
  @override
  AuthState build() => AuthAuthenticated(
      token: 'test',
      user: const UsuarioModel(
          id: 'test',
          nombreCompleto: 'Demo',
          username: 'demo',
          email: 'test@example.com',
          rol: 'ADMINISTRADOR'));
}

Future<void> mount(WidgetTester tester, Widget screen,
    {bool dark = false, bool compact = false, Size size = const Size(320, 568)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final dio = Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      dynamic data = <dynamic>[];
      if (options.path.startsWith('/reportes') ||
          options.path == '/configuracion') {
        data = <String, dynamic>{};
      }
      if (options.path == '/negocio') { data = {'negocio': {'id':'qa','nombre':'Negocio QA','direccion':'','telefono':''},'sucursales':<Map<String,dynamic>>[]}; }
      if (options.path == '/cajas/activa') {
        data = {'id': 'demo', 'monto_apertura': 0};
      }
      if (options.path == '/productos') {
        data = [
          {
            'id': 'demo',
            'nombre': 'Arroz de grano largo',
            'stock_actual': 10,
            'stock_minimo': 5,
            'precio_venta': 12,
            'categoria': {'nombre': 'Abarrotes'},
            'codigo_barras': '123'
          }
        ];
      }
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: {
        'data': data,
        'meta': {'total': 1}
      }));
    }));
  addTearDown(dio.close);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        authProvider.overrideWith(_Auth.new),
      ],
      child: MaterialApp(
          theme: compact
              ? AppTheme.compact(AppTheme.theme.copyWith(
                  textTheme: AppTheme.theme.textTheme
                      .apply(fontFamily: 'TestRoboto')))
              : dark
                  ? AppTheme.darkTheme
                  : ThemeData(fontFamily: 'TestRoboto'),
          home: Scaffold(
            appBar: AppBar(toolbarHeight: 68, title: const Text('MiniMarket')),
            body: screen,
            bottomNavigationBar: const SizedBox(height: 74),
          ))));
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    final font = FontLoader('TestRoboto');
    font.addFont(Future.value(ByteData.sublistView(
        await File('test/fonts/Roboto-Regular.ttf').readAsBytes())));
    await font.load();
  });
  final screens = <String, Widget>{
    'Productos': const ProductsScreen(),
    'Punto de venta': const PosScreen(),
    'Ventas': const SalesScreen(),
    'Inventario': const InventoryScreen(),
    'Compras': const PurchasesScreen(),
    'IA': const AiScreen(),
    'Usuarios': const UsersScreen(),
    'Configuración': const SettingsScreen(),
  };
  for (final entry in screens.entries) {
    testWidgets('${entry.key} fits a small phone', (tester) async {
      await mount(tester, entry.value);
      expect(tester.takeException(), isNull);
    });
    testWidgets('${entry.key} supports the dark theme on a small phone',
        (tester) async {
      await mount(tester, entry.value, dark: true);
      expect(Theme.of(tester.element(find.byWidget(entry.value))).brightness,
          Brightness.dark);
      expect(tester.takeException(), isNull);
    });
  }
  // Tema compacto del celular (el mismo que aplica la app bajo 600 px).
  for (final entry in screens.entries) {
    testWidgets('${entry.key} fits a 360 px phone with the compact theme',
        (tester) async {
      await mount(tester, entry.value,
          compact: true, size: const Size(360, 740));
      expect(tester.takeException(), isNull);
      const previews = {
        'Productos': 'products',
        'Punto de venta': 'pos',
        'Ventas': 'sales'
      };
      if (previews.containsKey(entry.key)) {
        await expectLater(find.byType(MaterialApp),
            matchesGoldenFile('goldens/compact_${previews[entry.key]}_360.png'));
      }
    });
  }

  testWidgets('inventory keeps corrections separate from purchases', (tester) async {
    await mount(tester, const InventoryScreen());
    expect(find.text('Registrar compra'), findsOneWidget);
    expect(find.text('Registro de Compras'), findsNothing);
    await tester.tap(find.text('Nuevo ajuste'));
    await tester.pumpAndSettle();
    expect(find.text('Corregir inventario'), findsOneWidget);
    expect(find.text('Motivo obligatorio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'checkout remains reachable when a mobile keyboard reduces the viewport',
      (tester) async {
    await mount(tester, const PosScreen());
    await tester.ensureVisible(find.text('Efectivo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Efectivo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('QR').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('pos-qr-note')));
    expect(tester.takeException(), isNull);
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
  });
}
