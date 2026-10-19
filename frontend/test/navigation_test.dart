import 'package:minimarket_flutter/core/widgets/expiry_notifications.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:minimarket_flutter/core/layout/main_layout.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/dashboard/presentation/screens/dashboard_screen.dart';

class _SignedIn extends AuthNotifier {
  _SignedIn(this.admin);
  final bool admin;
  @override
  AuthState build() => AuthAuthenticated(
      token: 'test',
      user: UsuarioModel(
          id: 'test',
          nombreCompleto: 'Administrador',
          username: 'admin',
          email: 'test@example.com',
          rol: admin ? 'ADMINISTRADOR' : 'VENDEDOR'));
}

const _sample = <String, dynamic>{
  'ventas': {
    'resumen': {'monto_total': 0, 'total_ventas': 0, 'ticket_promedio': 0},
    'top_productos': []
  },
  'inventario': {
    'resumen': {'productos_bajo_minimo': 0},
    'productos_criticos': []
  },
  'cajaActiva': {'monto_apertura': 0},
};

Future<GoRouter> _mount(WidgetTester tester, Size size,
    {bool admin = true,
    double textScale = 1,
    bool error = false,
    bool dark = false}) async {
  SharedPreferences.setMockInitialValues({'appearance.mode': dark ? 'dark' : 'light'});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(initialLocation: '/dashboard', routes: [
    ShellRoute(builder: (_, __, child) => MainLayout(child: child), routes: [
      GoRoute(
          path: '/dashboard',
          builder: (_, __) => DashboardScreen(today: DateTime(2026, 10, 16))),
      for (final route in [
        'pos',
        'products',
        'sales',
        'reports',
        'inventory',
        'purchases',
        'ai',
        'users',
        'settings'
      ])
        GoRoute(
            path: '/$route',
            builder: (_, __) => Center(child: Text('page-$route'))),
    ]),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        expiryAlertsProvider.overrideWith((_) async => {'lotes': [], 'sin_fecha': 0}),
        authProvider.overrideWith(() => _SignedIn(admin)),
        dashboardDataProvider.overrideWith((_) async {
          if (error) throw Exception('offline');
          return _sample;
        }),
      ],
      child: RepaintBoundary(
          key: const Key('capture'),
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: dark
                ? AppTheme.darkTheme
                : ThemeData(
                    useMaterial3: true,
                    fontFamily: 'TestRoboto',
                    colorScheme: ColorScheme.fromSeed(
                        seedColor: const Color(0xFF3B6FF0),
                        surface: Colors.white)),
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!),
            routerConfig: router,
          ))));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  setUpAll(() async {
    final font = FontLoader('TestRoboto');
    font.addFont(Future.value(ByteData.sublistView(
        await File('test/fonts/Roboto-Regular.ttf').readAsBytes())));
    await font.load();
    for (final name in ['Roboto', 'Inter']) {
      final themeFont = FontLoader(name)..addFont(Future.value(ByteData.sublistView(await File('test/fonts/Roboto-Regular.ttf').readAsBytes())));
      await themeFont.load();
    }
    final icons = FontLoader('MaterialIcons');
    icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  testWidgets(
      'desktop has one navigation area, compact KPIs and no invented growth',
      (tester) async {
    await _mount(tester, const Size(1440, 900));
    expect(find.byKey(const Key('desktop-sidebar')), findsOneWidget);
    expect(find.byKey(const Key('mobile-navigation')), findsNothing);
    for (final label in [
      'Inventario',
      'Compras',
      'Usuarios',
      'Configuración'
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('+5.2%'), findsNothing);
    expect(find.text('Sin alertas de stock'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(find.byKey(const Key('capture')),
        matchesGoldenFile('goldens/dashboard_desktop.png'));
  });

  testWidgets('dark dashboard and curved navigation remain readable',
      (tester) async {
    await _mount(tester, const Size(390, 844), dark: true);
    expect(tester.takeException(), isNull);
    await expectLater(find.byKey(const Key('capture')),
        matchesGoldenFile('goldens/dashboard_dark_mobile.png'));
  });

  testWidgets(
      'mobile has five destinations and all other modules in the upper menu',
      (tester) async {
    await _mount(tester, const Size(390, 844));
    expect(find.byKey(const Key('desktop-sidebar')), findsNothing);
    final nav = find.byKey(const Key('mobile-navigation'));
    expect(nav, findsOneWidget);
    for (final label in [
      'Inicio',
      'Vender',
      'Productos',
      'Ventas',
      'Inventario'
    ]) {
      expect(
          find.descendant(of: nav, matching: find.text(label)), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    await expectLater(find.byKey(const Key('capture')),
        matchesGoldenFile('goldens/dashboard_mobile.png'));
    await tester.tap(find.byKey(const Key('more-modules')));
    await tester.pumpAndSettle();
    expect(find.text('Predicción de demanda'), findsOneWidget);
    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();
    expect(find.text('page-purchases'), findsOneWidget);
    final selected = find.descendant(
        of: nav,
        matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.selected == true));
    expect(selected, findsNothing);
    await tester
        .tap(find.descendant(of: nav, matching: find.text('Productos')));
    await tester.pumpAndSettle();
    expect(find.text('page-products'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'small screen and enlarged text remain scrollable without overflow',
      (tester) async {
    await _mount(tester, const Size(320, 568), textScale: 1.5);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Sin alertas de stock'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
  });

  testWidgets('seller sees only authorized destinations', (tester) async {
    await _mount(tester, const Size(390, 844), admin: false);
    expect(find.text('Inventario'), findsNothing);
    expect(find.byKey(const Key('more-modules')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('connection failure is not presented as zero sales',
      (tester) async {
    await _mount(tester, const Size(390, 844), error: true);
    expect(find.text('No pudimos cargar el resumen'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.text('Bs. 0.00'), findsNothing);
  });

  for(final width in [360.0,768.0,1024.0,1440.0]) {
    testWidgets('new sale action works at width $width without old banner', (tester) async {
      await _mount(tester,Size(width,900));
      expect(find.text('Tu negocio, al día'),findsNothing);
      expect(find.text('Continúa con tu próxima venta'),findsNothing);
      final action=width>=900?find.text('Nueva venta'):find.byTooltip('Nueva venta');
      expect(action,findsOneWidget);await tester.tap(action);await tester.pumpAndSettle();
      expect(find.text('page-pos'),findsOneWidget);expect(tester.takeException(),isNull);
    });
  }
}
