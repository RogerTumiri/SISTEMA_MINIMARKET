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
import 'package:minimarket_flutter/features/settings/presentation/screens/settings_screen.dart';
import 'package:minimarket_flutter/features/settings/presentation/widgets/business_settings_panel.dart';

const _user = UsuarioModel(
    id: 'qa', nombreCompleto: 'Ana QA', username: 'ana', email: 'qa@example.com',
    rol: 'ADMINISTRADOR', sucursalId: 'centro', sucursalNombre: 'Centro');

class _Auth extends AuthNotifier {
  @override
  AuthState build() => AuthAuthenticated(user: _user, token: 'test');
  @override
  Future<void> reloadUser() async {}
}

/// Every option that existed before the redesign must still be on screen.
/// "Mi negocio" y "Mi tienda" se unificaron y "Sistema" ya no se muestra.
const _inventory = [
  'Información de la tienda', 'Editar datos', 'Av. Central 123', '70000000',
  'Perfil de recibo', 'Tamaño de papel predeterminado',
  'Mensaje del recibo', 'El comprobante es un recibo de venta, no una factura.',
  'Ajustes avanzados de impresión', 'Guardar perfil', 'Prueba',
  'QR de pago', 'No hay QR configurado', 'Subir QR', 'Sin configurar',
  'Usuario y seguridad', '2FA obligatorio',
];
const _advanced = [
  'Margen lateral (mm)', 'Espacio final adicional (mm)',
  'Abrir directamente el selector de impresora',
];
const _removed = ['Sistema', 'Versión', 'Backend API', 'Mi negocio', 'Mi tienda'];

void main() {
  setUpAll(() async {
    for (final name in ['Roboto', 'Inter']) {
      await (FontLoader(name)
            ..addFont(Future.value(ByteData.sublistView(
                await File('test/fonts/Roboto-Regular.ttf').readAsBytes()))))
          .load();
    }
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
  });

  for (final width in [375.0, 800.0, 1366.0]) {
    testWidgets('configuración completa y sin desbordes a ${width.toInt()} px',
        (tester) async {
      tester.view.physicalSize = Size(width, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final puts = <Map<String, dynamic>>[];
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
          if (r.method == 'PUT') puts.add(Map<String, dynamic>.from(r.data as Map));
          h.resolve(Response(requestOptions: r, statusCode: 200, data: {
            'data': {
              'recibo_papel': '58mm', 'recibo_margen_mm': '4', 'recibo_avance_mm': '1',
              'recibo_dialogo_directo': 'true', 'mensaje_recibo': 'Vuelva pronto'
            }
          }));
        }));
      addTearDown(dio.close);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            dioProvider.overrideWithValue(dio),
            authProvider.overrideWith(_Auth.new),
            businessSettingsProvider.overrideWith((ref) async => {
                  'negocio': {'nombre': 'Minimarket Ana', 'direccion': 'Av. Central 123', 'telefono': '70000000'},
                  'sucursales': [
                    {'id': 'centro', 'nombre': 'Minimarket Ana', 'activa': true, 'direccion': 'Av. Central 123', 'telefono': ''}
                  ],
                }),
          ],
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.theme,
              home: const SettingsScreen())));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final text in _inventory) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      for (final text in _removed) {
        expect(find.text(text), findsNothing, reason: text);
      }
      // La dirección se muestra una sola vez aunque negocio y tienda la repitan.
      expect(find.text('Av. Central 123'), findsOneWidget);
      expect(find.byKey(const Key('edit-business')), findsOneWidget);
      expect(find.byKey(const ValueKey('edit-branch-centro')), findsOneWidget);
      expect(find.text('Ana QA'), findsOneWidget);
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/settings_${width.toInt()}.png'));

      // Las opciones avanzadas siguen disponibles en el desplegable.
      await tester.ensureVisible(find.text('Ajustes avanzados de impresión'));
      await tester.tap(find.text('Ajustes avanzados de impresión'));
      await tester.pumpAndSettle();
      for (final text in _advanced) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      expect(tester.takeException(), isNull);

      // Same save action and payload as before the redesign.
      await tester.ensureVisible(find.text('Guardar perfil'));
      await tester.tap(find.text('Guardar perfil'));
      await tester.pumpAndSettle();
      expect(puts.single, {
        'recibo_papel': '58mm', 'recibo_dialogo_directo': 'true',
        'recibo_margen_mm': '4.0', 'recibo_avance_mm': '1.0',
        'mensaje_recibo': 'Vuelva pronto'
      });
    });
  }
}
