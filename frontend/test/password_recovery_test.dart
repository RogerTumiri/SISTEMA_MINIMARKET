import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/features/auth/presentation/screens/password_recovery_screen.dart';

Widget _app(Dio dio, {bool reset = false}) => ProviderScope(
    overrides: [dioProvider.overrideWithValue(dio)],
    child: MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: PasswordRecoveryScreen(reset: reset))));

Response _error(RequestOptions r, int status, String code, String message) =>
    Response(requestOptions: r, statusCode: status, data: {'error': {'code': code, 'message': message}});

void main() {
  testWidgets('SMTP failure stays visible and does not claim a code was sent', (tester) async {
    const message = 'No se pudo enviar el código. El servicio de correo no está disponible.';
    final dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
      h.reject(DioException(requestOptions: r, type: DioExceptionType.badResponse,
          response: _error(r, 503, 'CORREO_NO_DISPONIBLE', message)));
    }));
    addTearDown(dio.close);
    await tester.pumpWidget(_app(dio));
    await tester.enterText(find.byKey(const Key('recovery-email')), 'edited@example.com');
    await tester.tap(find.text('Enviar código'));
    await tester.pumpAndSettle();
    expect(find.text(message), findsOneWidget);
    expect(find.text('Enviar código'), findsOneWidget);
    expect(find.byKey(const Key('recovery-code')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('code step validates input, shows API errors and resets the password', (tester) async {
    final requests = <RequestOptions>[];
    var codeOk = false;
    final dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
      requests.add(r);
      if (r.path == '/auth/forgot-password') {
        return h.resolve(Response(requestOptions: r, statusCode: 200, data: {
          'success': true, 'message': 'Si el correo está registrado, recibirás un código de 6 dígitos en unos minutos.'}));
      }
      if (!codeOk) {
        return h.reject(DioException(requestOptions: r, type: DioExceptionType.badResponse,
            response: _error(r, 400, 'CODIGO_INVALIDO', 'El código no es válido o ya venció.')));
      }
      h.resolve(Response(requestOptions: r, statusCode: 200, data: {'success': true}));
    }));
    addTearDown(dio.close);
    await tester.pumpWidget(_app(dio));
    await tester.enterText(find.byKey(const Key('recovery-email')), 'ana@example.com');
    await tester.tap(find.text('Enviar código'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Si el correo está registrado'), findsOneWidget);
    expect(find.byKey(const Key('recovery-code')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('recovery-code')), '12ab3');
    await tester.enterText(find.byKey(const Key('recovery-password')), 'Nueva-Clave-2026');
    await tester.enterText(find.byKey(const Key('recovery-confirmation')), 'Otra-Clave-2026');
    await tester.tap(find.text('Guardar contraseña'));
    await tester.pumpAndSettle();
    expect(find.text('El código tiene 6 dígitos'), findsOneWidget, reason: 'solo acepta dígitos');
    expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
    expect(requests.length, 1);

    await tester.enterText(find.byKey(const Key('recovery-code')), '123456');
    await tester.enterText(find.byKey(const Key('recovery-confirmation')), 'Nueva-Clave-2026');
    await tester.tap(find.text('Guardar contraseña'));
    await tester.pumpAndSettle();
    expect(find.text('El código no es válido o ya venció.'), findsOneWidget);

    codeOk = true;
    await tester.tap(find.text('Guardar contraseña'));
    await tester.pumpAndSettle();
    expect(requests.last.data, {'email': 'ana@example.com', 'code': '123456', 'newPassword': 'Nueva-Clave-2026'});
    expect(find.textContaining('Contraseña actualizada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reset route opens directly on the code step', (tester) async {
    final dio = Dio();
    addTearDown(dio.close);
    await tester.pumpWidget(_app(dio, reset: true));
    expect(find.byKey(const Key('recovery-code')), findsOneWidget);
    expect(find.text('Reenviar código'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
