import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/auth/presentation/screens/login_screen.dart';
import 'package:minimarket_flutter/features/settings/presentation/screens/installation_screen.dart';
import 'package:minimarket_flutter/features/settings/presentation/widgets/business_settings_panel.dart';

const choices = [
  {'id': 'centro', 'nombre': 'Centro'},
  {'id': 'norte', 'nombre': 'Norte'}
];
const user = UsuarioModel(
    id: 'qa',
    nombreCompleto: 'Ana QA',
    username: 'ana',
    email: 'qa@example.com',
    rol: 'ADMINISTRADOR',
    sucursalId: 'centro',
    sucursalNombre: 'Centro');

class AccessAuth extends AuthNotifier {
  AccessAuth({this.initial = const AuthState.unauthenticated()});
  final AuthState initial;
  @override
  AuthState build() => initial;
  @override
  Future<void> reloadUser() async {}
}

Map<String, dynamic> session(
        {String role = 'ADMINISTRADOR', String branch = 'centro'}) =>
    {
      'usuario': {...user.toJson(), 'rol': role, 'sucursal_id': branch},
      'accessToken': 'test-access-$branch',
      'refreshToken': 'test-refresh-$branch',
      'sucursales': role == 'VENDEDOR' ? [choices.first] : choices,
    };
void size(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> enter(WidgetTester tester, String key, String value) async {
  final field = find.byKey(ValueKey('setup-$key'));
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
}

Future<void> press(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('tienda única conserva edición y oculta alta de sucursales', (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      authProvider.overrideWith(() => AccessAuth(initial: AuthAuthenticated(user: user, token: 'test'))),
      businessSettingsProvider.overrideWith((ref) async => {
        'single_store': true,
        'negocio': {'nombre':'Jumbo','direccion':'','telefono':''},
        'sucursales': [{'id':'centro','nombre':'Jumbo','activa':true,'direccion':'','telefono':''}]
      }),
    ], child: MaterialApp(theme: AppTheme.theme, home: Scaffold(body: SingleChildScrollView(
      child: BusinessSettingsPanel(onChanged: () {}))))));
    await tester.pumpAndSettle();
    expect(find.text('Esta instalación administra una sola tienda independiente.'), findsOneWidget);
    expect(find.byKey(const Key('add-branch')), findsNothing);
    expect(find.text('Sucursales'), findsNothing);
    expect(find.byKey(const ValueKey('edit-branch-centro')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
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
  testWidgets(
      'empty installation opens setup instead of requesting credentials',
      (tester) async {
    size(tester, 390);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          authProvider.overrideWith(AccessAuth.new),
          installationStatusProvider.overrideWith((ref) async => true),
        ],
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.theme,
            home: const LoginScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Configura tu negocio'), findsOneWidget);
    expect(find.text('Ingresar al Sistema'), findsNothing);
    expect(find.textContaining('Jumbo'), findsNothing);
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/installation_390.png'));
  });
  testWidgets(
      'setup validates all steps, preserves data after rejection and submits own business',
      (tester) async {
    size(tester, 390);
    var attempts = 0;
    Map<String, dynamic>? sent;
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
        if (r.method == 'GET') {
          h.resolve(Response(requestOptions: r, data: {
            'data': {'pendiente': false}
          }));
          return;
        }
        attempts++;
        sent = Map<String, dynamic>.from(r.data);
        if (attempts == 1) {
          h.reject(DioException(
              requestOptions: r,
              response: Response(requestOptions: r, statusCode: 403, data: {
                'error': {'message': 'Código de instalación rechazado'}
              })));
          return;
        }
        h.resolve(
            Response(requestOptions: r, statusCode: 201, data: {'data': {}}));
      }));
    await tester.pumpWidget(ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: MaterialApp(
            theme: AppTheme.theme, home: const InstallationScreen())));
    await press(tester, 'Continuar');
    expect(find.text('Campo requerido'), findsOneWidget);
    await enter(tester, 'negocio', 'Mercado Horizonte');
    await enter(tester, 'direccion', 'Calle Comercio 10');
    await press(tester, 'Continuar');
    await enter(tester, 'sucursal', 'Centro');
    await press(tester, 'Continuar');
    await enter(tester, 'nombre', 'Ana QA');
    await enter(tester, 'usuario', 'anaqa');
    await enter(tester, 'email', 'ana@example.com');
    await enter(tester, 'password', 'Valid-Password-123');
    await enter(tester, 'confirm', 'diferente');
    await enter(tester, 'codigo', 'a' * 64);
    await press(tester, 'Crear mi negocio');
    expect(attempts, 0);
    expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
    await enter(tester, 'confirm', 'Valid-Password-123');
    await press(tester, 'Crear mi negocio');
    expect(attempts, 1);
    expect(
        find.textContaining('Código de instalación rechazado'), findsOneWidget);
    await press(tester, 'Crear mi negocio');
    expect(attempts, 2);
    expect(sent!['negocio']['nombre'], 'Mercado Horizonte');
    expect(sent!['sucursal']['direccion'], 'Calle Comercio 10');
    expect(find.text('Valid-Password-123'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  test('MFA opens the assigned store directly for both roles',
      () async {
    for (final role in ['ADMINISTRADOR', 'VENDEDOR']) {
      var switches = 0;
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
          if (r.path.endsWith('/login')) {
            h.resolve(Response(requestOptions: r, data: {
              'data': {'mfaRequired': true, 'challengeToken': 'qa'}
            }));
            return;
          }
          if (r.path == '/auth/sucursal') {
            switches++;
            h.resolve(Response(
                requestOptions: r, data: {'data': session(branch: 'norte')}));
            return;
          }
          h.resolve(
              Response(requestOptions: r, data: {'data': session(role: role)}));
        }));
      final container = ProviderContainer(overrides: [
        authProvider.overrideWith(AccessAuth.new),
        dioProvider.overrideWithValue(dio)
      ]);
      final auth = container.read(authProvider.notifier);
      await auth.login('ana', 'test-password');
      expect(container.read(authProvider), isA<AuthMfaRequired>());
      await auth.verifyMfa('123456');
      expect(container.read(authProvider), isA<AuthAuthenticated>());
      expect(switches, 0);
      expect((container.read(authProvider) as AuthAuthenticated).user.sucursalId, 'centro');
      container.dispose();
    }
  });
  for (final width in [390.0, 1440.0]) {
    testWidgets(
        'independent store settings fit $width and allow editing only',
        (tester) async {
      size(tester, width);
      var changed = 0;
      final data = {
        'negocio': {
          'nombre': 'Mercado Horizonte',
          'direccion': 'Calle Comercio 10',
          'telefono': '70000000'
        },
        'sucursales': [
          for (final b in choices.take(1))
            {
              ...b,
              'activa': true,
              'direccion': 'Dirección de ${b['nombre']}',
              'telefono': '70000001'
            },
        ]
      };
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
          expect(r.path, '/negocio/sucursales/centro');
          expect(r.method, 'PUT');
          expect(r.data['nombre'], 'Sur');
          h.resolve(Response(requestOptions: r, statusCode: 201, data: {
            'data': {'id': 'sur'}
          }));
        }));
      await tester.pumpWidget(ProviderScope(
          overrides: [
            authProvider.overrideWith(() => AccessAuth(
                initial: AuthAuthenticated(user: user, token: 'test'))),
            businessSettingsProvider.overrideWith((ref) async => data),
            dioProvider.overrideWithValue(dio),
          ],
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.theme,
              home: Scaffold(
                  body: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: BusinessSettingsPanel(
                          onChanged: () => changed++))))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/business_${width.toInt()}.png'));
      await tester.tap(find.byKey(const ValueKey('edit-branch-centro')));
      await tester.pumpAndSettle();
      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.byKey(const Key('add-branch')), findsNothing);
      await tester.enterText(find.byType(TextFormField).first, 'Sur');
      await press(tester, 'Guardar');
      expect(changed, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);

    });
  }
}
