import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/core/widgets/install_app_button.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/help/presentation/screens/help_center_screen.dart';

class _SignedIn extends AuthNotifier {
  @override
  AuthState build() => AuthAuthenticated(
      token: 'test',
      user: UsuarioModel(
          id: 'u1',
          nombreCompleto: 'Ana Pérez',
          username: 'ana',
          email: 'ana@example.com',
          rol: 'VENDEDOR',
          sucursalNombre: 'Minimarket JUMBO'));
}

Map<String, dynamic> _contact({bool email = true}) => {
      'success': true,
      'data': {
        'responsable': 'Roger Tumiri Quispe',
        'correo': 'rogertumiri8@gmail.com',
        'telefono': '71936088',
        'whatsapp': '59171936088',
        'envio_correo_disponible': email,
        'manual': {
          'disponible': true,
          'bytes': 2916578,
          'actualizado': '2026-11-27T22:00:00.000Z'
        },
      }
    };

class _Harness {
  final requests = <RequestOptions>[];
  final links = <String>[];
  var installHelp = 0;
  Uint8List? saved;
}

Future<_Harness> _mount(WidgetTester t, Size size, {bool email = true}) async {
  final h = _Harness();
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final dio = Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (r, handler) {
      h.requests.add(r);
      if (r.path == '/soporte/contacto') {
        return handler.resolve(Response(
            requestOptions: r, statusCode: 200, data: _contact(email: email)));
      }
      if (r.path == '/soporte/manual') {
        return handler.resolve(Response(
            requestOptions: r,
            statusCode: 200,
            data: Uint8List.fromList('%PDF-1.7'.codeUnits)));
      }
      if (r.path == '/soporte/solicitudes') {
        return handler.resolve(Response(requestOptions: r, statusCode: 201, data: {
          'success': true,
          'data': {
            'ticket': 'SOP-20261127-ABC123',
            'acuse': true,
            'correo_respuesta': 'ana@example.com'
          }
        }));
      }
      handler.reject(DioException(requestOptions: r));
    }));
  addTearDown(dio.close);
  await t.pumpWidget(ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        authProvider.overrideWith(_SignedIn.new),
        externalLinkProvider.overrideWithValue((url) {
          h.links.add(url);
          return true;
        }),
        browserDescriptionProvider.overrideWithValue(() => 'Chrome · Android'),
        systemAddressProvider.overrideWithValue('https://pc-servidor.tailnet.ts.net'),
        manualSaverProvider.overrideWithValue((bytes) async => h.saved = bytes),
        appInstallBridgeProvider.overrideWithValue(AppInstallBridge(
            observeAvailability: (callback) {
              callback(true);
              return () {};
            },
            showHelp: ({required dark}) => h.installHelp++)),
      ],
      child: RepaintBoundary(
          key: const Key('capture'),
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.theme.copyWith(
                  textTheme: AppTheme.theme.textTheme
                      .apply(fontFamily: 'TestRoboto')),
              home: const Scaffold(body: HelpCenterScreen())))));
  await t.pumpAndSettle();
  return h;
}

void main() {
  setUpAll(() async {
    final font = FontLoader('TestRoboto')
      ..addFont(Future.value(ByteData.sublistView(
          await File('test/fonts/Roboto-Regular.ttf').readAsBytes())));
    await font.load();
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

  for (final size in [
    const Size(320, 640),
    const Size(390, 844),
    const Size(1440, 900)
  ]) {
    testWidgets('el centro de ayuda se adapta sin desbordes a $size',
        (t) async {
      await _mount(t, size);
      expect(t.takeException(), isNull);
      for (final key in [
        'help-manual',
        'help-faq',
        'help-shortcut',
        'help-support',
        'help-system'
      ]) {
        await t.scrollUntilVisible(find.byKey(Key(key)), 300,
            scrollable: find.byType(Scrollable).first);
        expect(find.byKey(Key(key)), findsOneWidget, reason: key);
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('vista en celular para el manual', (t) async {
    await _mount(t, const Size(390, 844));
    await expectLater(
        find.byKey(const Key('capture')), matchesGoldenFile('goldens/help_center_390.png'));
  });

  testWidgets('vista de escritorio para el manual', (t) async {
    await _mount(t, const Size(1440, 1000));
    await expectLater(
        find.byKey(const Key('capture')), matchesGoldenFile('goldens/help_center_1440.png'));
  });

  testWidgets('descarga el manual en PDF', (t) async {
    final h = await _mount(t, const Size(390, 844));
    await t.tap(find.byKey(const Key('help-download-manual')));
    await t.pumpAndSettle();
    expect(h.requests.last.path, '/soporte/manual');
    expect(h.requests.last.responseType, ResponseType.bytes);
    expect(String.fromCharCodes(h.saved!), startsWith('%PDF'));
    expect(find.textContaining('Manual descargado'), findsOneWidget);
  });

  testWidgets('los botones de contacto abren WhatsApp, llamada y correo',
      (t) async {
    final h = await _mount(t, const Size(390, 844));
    for (final key in ['help-whatsapp', 'help-call', 'help-email']) {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.tap(find.byKey(Key(key)));
      await t.pumpAndSettle();
    }
    expect(h.links[0], startsWith('https://wa.me/59171936088?text='));
    expect(h.links[1], 'tel:+59171936088');
    expect(h.links[2], startsWith('mailto:rogertumiri8@gmail.com'));
  });

  testWidgets('envía la solicitud validada y muestra el número de solicitud',
      (t) async {
    final h = await _mount(t, const Size(390, 844));
    final send = find.byKey(const Key('help-send'));
    await t.drag(find.byKey(const Key('help-center')), const Offset(0, -850));
    await t.pumpAndSettle();
    await t.tap(send);
    await t.pumpAndSettle();
    expect(find.text('Escribe un asunto de al menos 5 caracteres'),
        findsOneWidget);
    expect(h.requests.where((r) => r.method == 'POST'), isEmpty);
    await t.enterText(find.byKey(const Key('help-subject')), 'No carga productos');
    await t.enterText(find.byKey(const Key('help-description')),
        'Al abrir Productos desde el celular aparece un error de espera.');
    await t.drag(find.byKey(const Key('help-center')), const Offset(0, -850));
    await t.pumpAndSettle();
    await t.tap(send);
    await t.pumpAndSettle();
    final post = h.requests.singleWhere((r) => r.method == 'POST');
    expect(post.path, '/soporte/solicitudes');
    expect(post.data['categoria'], 'PROBLEMA_TECNICO');
    expect(post.data['prioridad'], 'MEDIA');
    expect(post.data['tecnico']['navegador'], 'Chrome · Android');
    expect(find.byKey(const Key('help-ticket-dialog')), findsOneWidget);
    expect(find.text('SOP-20261127-ABC123'), findsOneWidget);
  });

  testWidgets('el acceso directo abre la ayuda de instalación', (t) async {
    final h = await _mount(t, const Size(390, 844));
    final install = find.byKey(const Key('help-install'));
    await t.drag(find.byKey(const Key('help-center')), const Offset(0, -1757));
    await t.pumpAndSettle();
    expect(find.text(installShortcutLabel), findsOneWidget);
    await t.tap(install);
    await t.pumpAndSettle();
    expect(h.installHelp, 1);
  });

  testWidgets('sin correo configurado ofrece los otros canales', (t) async {
    await _mount(t, const Size(390, 844), email: false);
    await t.scrollUntilVisible(find.byKey(const Key('help-email-disabled')), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('help-email-disabled')), findsOneWidget);
    final button = t.widget<FilledButton>(find.byKey(const Key('help-send')));
    expect(button.onPressed, isNull);
    expect(find.byKey(const Key('help-whatsapp')), findsOneWidget);
  });
}
