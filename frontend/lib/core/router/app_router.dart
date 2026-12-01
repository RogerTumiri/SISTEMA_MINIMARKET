import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/password_recovery_screen.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/models/auth_state.dart';
import '../../features/audit/presentation/screens/audit_screen.dart';
import '../../features/purchases/presentation/screens/purchases_screen.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../../features/pos/presentation/screens/pos_screen.dart';
import '../../features/products/presentation/screens/products_screen.dart';
import '../../features/products/presentation/screens/product_form_screen.dart';
import '../../features/inventory/presentation/screens/inventory_screen.dart';
import '../../features/sales/presentation/screens/sales_screen.dart';
import '../../features/users/presentation/screens/users_screen.dart';
import '../../features/help/presentation/screens/help_center_screen.dart';
// ReportsScreen merged into SalesScreen — import removed
import '../../features/ai/presentation/screens/ai_screen.dart';
import '../../features/settings/presentation/screens/settings_screen.dart';
import '../layout/main_layout.dart';
import '../navigation/app_modules.dart';

final routerProvider = Provider<GoRouter>((ref) {
  // Dispose all module navigators and unsaved forms when the session changes.
  ref.watch(sessionScopeProvider);
  final router = GoRouter(
    initialLocation: '/login',
    redirect: (context, state) {
      final authState = ref.read(authProvider);
      final isAuditor = authState is AuthAuthenticated &&
          authState.user.rol == 'AUDITOR_GENERAL';
      if (isAuditor && state.matchedLocation != '/auditoria') {
        return '/auditoria';
      }
      if (authState.isAuthenticated &&
          !isAuditor &&
          state.matchedLocation == '/auditoria') {
        return '/dashboard';
      }
      final isLoggedIn = authState.isAuthenticated;
      final isLoginPage = state.matchedLocation == '/login';
      final isRecoveryPage = ['/forgot-password', '/reset-password']
          .contains(state.matchedLocation);
      if (!isLoggedIn && !isLoginPage && !isRecoveryPage) return '/login';
      if (isLoggedIn && isLoginPage) return '/dashboard';
      if (authState is AuthAuthenticated &&
          !isRecoveryPage &&
          !canOpenRoute(authState.user.rol, state.uri.path)) {
        return '/dashboard';
      }
      return null;
    },
    routes: [
      GoRoute(
          path: '/forgot-password',
          builder: (_, __) => const PasswordRecoveryScreen()),
      GoRoute(
          path: '/reset-password',
          builder: (_, state) => PasswordRecoveryScreen(
              reset: true, email: state.uri.queryParameters['email'])),
      GoRoute(path: '/auditoria', builder: (_, __) => const AuditScreen()),
      GoRoute(
        path: '/login',
        name: 'login',
        pageBuilder: (context, state) =>
            NoTransitionPage(key: state.pageKey, child: const LoginScreen()),
      ),
      // Cada módulo se crea al visitarlo por primera vez. IndexedStack conserva
      // carrito, filtros y desplazamiento sin reconstruirlos al cambiar de pestaña.
      StatefulShellRoute.indexedStack(
        pageBuilder: (context, state, shell) => NoTransitionPage(
            key: state.pageKey,
            child: MainLayout(
                child: shell,
                onNavigate: (route) {
                  final index =
                      appModules.indexWhere((module) => module.route == route);
                  if (index >= 0) shell.goBranch(index);
                })),
        branches: [
          for (final module in appModules)
            StatefulShellBranch(routes: [
              GoRoute(
                  path: module.route,
                  name: module.route.substring(1),
                  pageBuilder: (_, state) => NoTransitionPage(
                      key: state.pageKey,
                      child: switch (module.route) {
                        '/dashboard' => const DashboardScreen(),
                        '/pos' => const PosScreen(),
                        '/products' => const ProductsScreen(),
                        '/sales' => const SalesScreen(),
                        '/reports' => const SalesScreen(reportsOnly: true),
                        '/inventory' => const InventoryScreen(),
                        '/purchases' => const PurchasesScreen(),
                        '/ai' => const AiScreen(),
                        '/users' => const UsersScreen(),
                        '/ayuda' => const HelpCenterScreen(),
                        _ => const SettingsScreen(),
                      }),
                  routes: module.route == '/products'
                      ? [
                          GoRoute(
                            path: 'new',
                            name: 'product-new',
                            builder: (_, __) => const ProductFormScreen(),
                          ),
                          GoRoute(
                            path: ':id/edit',
                            name: 'product-edit',
                            builder: (_, state) => ProductFormScreen(
                                productId: state.pathParameters['id']),
                          ),
                        ]
                      : []),
            ]),
        ],
      ),

    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline, color: Colors.red, size: 64),
          const SizedBox(height: 16),
          Text('Página no encontrada: ${state.uri}'),
          TextButton(
            onPressed: () => context.go('/dashboard'),
            child: const Text('Ir al inicio'),
          ),
        ]),
      ),
    ),
  );
  ref.onDispose(() {
    router.dispose();
  });
  return router;
});
