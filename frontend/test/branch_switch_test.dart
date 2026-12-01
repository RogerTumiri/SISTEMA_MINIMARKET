import 'package:minimarket_flutter/features/settings/presentation/screens/installation_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/presentation/widgets/branch_selector.dart';
import 'package:minimarket_flutter/features/pos/presentation/screens/pos_screen.dart';
import 'package:minimarket_flutter/core/router/app_router.dart';
import 'package:minimarket_flutter/main.dart';
import 'package:minimarket_flutter/core/network/business_events.dart';
import 'package:minimarket_flutter/core/widgets/expiry_notifications.dart';
import 'package:minimarket_flutter/features/dashboard/presentation/screens/dashboard_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dio/dio.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';

class LoginWithoutRestore extends AuthNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class BranchAuth extends AuthNotifier {
  BranchAuth({this.admin = true});
  final bool admin;
  int logouts = 0;
  AuthState signed(String branch) => AuthAuthenticated(
      token: 'token-$branch',
      user: UsuarioModel(
          id: 'same-user',
          username: 'admin',
          nombreCompleto: 'Usuario QA',
          email: 'qa@test.invalid',
          rol: admin ? 'ADMINISTRADOR' : 'VENDEDOR',
          sucursalId: branch,
          sucursalNombre: branch));
  @override
  AuthState build() => signed('jumbo');
  void enter(String branch) => state = signed(branch);
  @override
  Future<void> logout() async {
    logouts++;
    state = const AuthState.unauthenticated();
  }
}

const branches = [
  {'id': 'jumbo', 'nombre': 'Jumbo'},
  {'id': 'lider', 'nombre': 'Líder'}
];

void main() {
  test('new login replaces the old HTTP session and submits the chosen branch',
      () async {
    var clients = 0, disposed = 0;
    final container = ProviderContainer(overrides: [
      authProvider.overrideWith(LoginWithoutRestore.new),
      dioProvider.overrideWith((ref) {
        clients++;
        final dio = Dio()
          ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
            expect(r.data['sucursalId'], 'lider');
            h.resolve(Response(requestOptions: r, data: {
              'data': {'mfaRequired': true, 'challengeToken': 'challenge'}
            }));
          }));
        ref.onDispose(() {
          disposed++;
          dio.close();
        });
        return dio;
      }),
    ]);
    container.read(dioProvider);
    await container
        .read(authProvider.notifier)
        .login('admin', 'test-password', sucursalId: 'lider');
    expect(clients, 2);
    expect(disposed, 1);
    expect(container.read(authProvider), isA<AuthMfaRequired>());
    container.dispose();
  });
  testWidgets(
      'real router keeps the independent store when its label is tapped',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = BranchAuth();
    await tester.pumpWidget(ProviderScope(overrides: [
      installationStatusProvider.overrideWith((ref) async => false),
      authProvider.overrideWith(() => auth),
      branchesProvider.overrideWith((ref) async => branches),
      businessLiveUpdatesProvider.overrideWith((ref) {}),
      expiryAlertsProvider.overrideWith((ref) async => {'lotes': []}),
      dashboardDataProvider.overrideWith((ref) async => {'cajaActiva': null}),
    ], child: const PredictStockApp()));
    await tester.pumpAndSettle();
    if (find.byKey(const Key('module-menu')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('module-menu')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const Key('active-branch')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(auth.logouts, 0);
    expect(find.byKey(const Key('active-branch')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test(
      'only admin can prepare another branch, preserving the chosen destination',
      () async {
    for (final admin in [true, false]) {
      final auth = BranchAuth(admin: admin);
      final container =
          ProviderContainer(overrides: [authProvider.overrideWith(() => auth)]);
      container.read(authProvider);
      await auth.prepareBranchLogin('jumbo');
      expect(auth.logouts, 0);
      await auth.prepareBranchLogin('lider');
      expect(auth.logouts, admin ? 1 : 0);
      expect(container.read(branchChoiceProvider), admin ? 'lider' : null);
      container.dispose();
    }
  });
  test('same administrator changing branch gets a fresh router and empty cart',
      () {
    final auth = BranchAuth();
    final container =
        ProviderContainer(overrides: [authProvider.overrideWith(() => auth)]);
    final router = container.read(routerProvider);
    final cart = container.read(cartProvider.notifier);
    cart.addOrUpdate(CartItem(
        productoId: 'product',
        nombre: 'Solo Jumbo',
        precioBase: 10));
    expect(container.read(cartProvider), isNotEmpty);
    auth.enter('lider');
    expect(container.read(cartProvider), isEmpty);
    expect(identical(router, container.read(routerProvider)), false);
    container.dispose();
  });
  for (final width in [320.0, 900.0]) {
    testWidgets('branch dialog selects destination and fits width $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = BranchAuth();
      await tester.pumpWidget(ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            branchesProvider.overrideWith((ref) async => branches)
          ],
          child: MaterialApp(
              home: Builder(
                  builder: (context) => TextButton(
                      onPressed: () => showBranchSwitcher(context, 'jumbo'),
                      child: const Text('Cambiar'))))));
      await tester.tap(find.text('Cambiar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull);
      await tester.ensureVisible(find.byKey(const ValueKey('branch-lider')));
      await tester.tap(find.byKey(const ValueKey('branch-lider')));
      await tester.pumpAndSettle();
      expect(find.text('Continuar en Líder'), findsOneWidget);
      await tester.tap(find.text('Continuar en Líder'));
      await tester.pumpAndSettle();
      expect(auth.logouts, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
