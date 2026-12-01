import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/users/presentation/screens/users_screen.dart';

class _Auth extends AuthNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

Future<void> _open(WidgetTester t, Dio dio, Size size, {bool mail = true}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(dio.close);
  await t.pumpWidget(ProviderScope(overrides: [
    dioProvider.overrideWithValue(dio),
    authProvider.overrideWith(_Auth.new),
    usersListProvider.overrideWith((ref) async => []),
    emailDeliveryProvider.overrideWith((ref) async => mail),
  ], child: MaterialApp(theme: AppTheme.theme, home: const UsersScreen())));
  await t.pumpAndSettle();
  await t.tap(find.text('Nuevo Usuario'));
  await t.pumpAndSettle();
  for (final field in {'user-name':'David Prueba','user-username':'david',
    'user-email':'DAVID@example.com','user-password':'ClaveSegura2026','user-confirmation':'ClaveSegura2026'}.entries) {
    await _fill(t, field.key, field.value);
  }
}

Future<void> _fill(WidgetTester t, String key, String value) async {
  final field = find.byKey(Key(key));
  await t.ensureVisible(field);
  await t.enterText(field, value);
  await t.pumpAndSettle();
}

void main() {
  for (final size in [const Size(1200, 900), const Size(375, 812)]) {
    testWidgets('matching password, code and email are required before saving at $size', (t) async {
      final requests = <RequestOptions>[];
      final dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest: (r,h) {
        requests.add(r);
        h.resolve(Response(requestOptions:r,statusCode:200,data:{'success':true}));
      }));
      await _open(t,dio,size);
      await _fill(t,'user-confirmation','OtraClave2026');
      await t.tap(find.text('Enviar código al correo'));
      await t.pumpAndSettle();
      expect(find.text('Las contraseñas no coinciden'),findsOneWidget);
      expect(requests,isEmpty);
      await _fill(t,'user-confirmation','ClaveSegura2026');
      await t.tap(find.text('Enviar código al correo'));
      await t.pumpAndSettle();
      expect(requests.single.path,'/usuarios/email-verification');
      expect(requests.single.data,{'email':'david@example.com'});
      expect(find.byKey(const Key('user-email-code')),findsOneWidget);
      await t.tap(find.text('Verificar y crear usuario'));
      await t.pumpAndSettle();
      expect(requests.length,1,reason:'no creates account without code');
      await _fill(t,'user-email-code','123456');
      await _fill(t,'user-email','corregido@example.com');
      expect(find.byKey(const Key('user-email-code')),findsNothing,reason:'changing email discards previous verification');
      await t.tap(find.text('Enviar código al correo'));
      await t.pumpAndSettle();
      await _fill(t,'user-email-code','654321');
      await t.tap(find.text('Verificar y crear usuario'));
      await t.pumpAndSettle();
      expect(requests.last.path,'/usuarios');
      expect(requests.last.data['email'],'corregido@example.com');
      expect(requests.last.data['email_verification_code'],'654321');
      expect(requests.last.data['password_confirmation'],'ClaveSegura2026');
      expect(find.byType(AlertDialog),findsNothing);
      expect(t.takeException(),isNull);
    });
  }

  testWidgets('SMTP failure preserves the form and never claims code delivery', (t) async {
    const message='El servicio de correo no está disponible; configura la cuenta remitente.';
    final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(r,h)=>h.reject(DioException(
      requestOptions:r,type:DioExceptionType.badResponse,response:Response(requestOptions:r,statusCode:503,
        data:{'error':{'code':'CORREO_NO_DISPONIBLE','message':message}})))));
    await _open(t,dio,const Size(375,812));
    await t.tap(find.text('Enviar código al correo'));
    await t.pumpAndSettle();
    expect(find.text(message),findsOneWidget);
    expect(find.byKey(const Key('user-email-code')),findsNothing);
    expect(find.text('Enviar código al correo'),findsOneWidget);
    expect(find.byType(AlertDialog),findsOneWidget);
    expect(t.widget<TextFormField>(find.byKey(const Key('user-password'))).controller!.text,'ClaveSegura2026');
    expect(t.takeException(),isNull);
  });

  testWidgets('without a sender account the screen warns first and never sends', (t) async {
    final requests = <RequestOptions>[];
    final dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest: (r,h) {
      requests.add(r);
      h.resolve(Response(requestOptions:r,statusCode:200,data:{'success':true}));
    }));
    await _open(t,dio,const Size(375,812),mail:false);
    expect(find.byKey(const Key('email-setup-notice')),findsWidgets);
    expect(find.text('El envío de correos no está configurado'),findsWidgets);
    final save=t.widget<ElevatedButton>(find.byKey(const Key('user-save')));
    expect(save.onPressed,isNull);
    expect(requests,isEmpty);
    expect(t.takeException(),isNull);
  });
}
