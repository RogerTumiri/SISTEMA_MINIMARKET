import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/core/theme/theme_mode_provider.dart';
import 'package:minimarket_flutter/core/widgets/theme_mode_button.dart';
import 'package:minimarket_flutter/core/widgets/barcode_scanner_screen.dart';
import 'package:minimarket_flutter/features/users/presentation/screens/users_screen.dart';
import 'package:minimarket_flutter/features/pos/presentation/screens/pos_screen.dart';

class _Camera extends MobileScannerPlatform {
  final captures = StreamController<BarcodeCapture?>.broadcast();
  bool stopped = false, disposed = false;
  @override
  Stream<BarcodeCapture?> get barcodesStream => captures.stream;
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Widget buildCameraView() => const ColoredBox(color: Colors.black);
  @override
  Future<MobileScannerViewAttributes> start(StartOptions options) async =>
      const MobileScannerViewAttributes(
          cameraDirection: CameraFacing.back,
          currentTorchMode: TorchState.off,
          size: Size(640, 480));
  @override
  Future<void> stop() async {
    stopped = true;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }

  @override
  Future<void> updateScanWindow(Rect? window) async {}
}

class _TestApp extends ConsumerWidget {
  const _TestApp(this.screen);
  final Widget screen;
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.theme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ref.watch(themeModeProvider),
        themeAnimationDuration: Duration.zero,
        home: RepaintBoundary(
            key: const Key('capture'),
            child: Scaffold(
                appBar: AppBar(
                    title: const Text('PredictStock'),
                    actions: const [ThemeModeButton()]),
                body: screen)),
      );
}

void main() {
  setUpAll(() async {
    for (final name in ['Roboto', 'Inter']) {
      final font = FontLoader(name)
        ..addFont(Future.value(ByteData.sublistView(
            await File('test/fonts/Roboto-Regular.ttf').readAsBytes())));
      await font.load();
    }
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(ProviderContainer, List<RequestOptions>)> mount(
      WidgetTester tester, Widget screen,
      {bool camera = false,
      bool dark = false,
      Size size = const Size(390, 844)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (dark) {
      SharedPreferences.setMockInitialValues({'appearance.mode': 'dark'});
    }
    final requests = <RequestOptions>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        requests.add(options);
        dynamic data = <dynamic>[];
        if (options.path == '/cajas/activa') {
          data = {'id': 'cash', 'monto_apertura': 0};
        }
        if (options.path == '/configuracion') data = <String, dynamic>{};
        if (options.path == '/usuarios') {
          data = [
            for (final role in ['ADMINISTRADOR', 'AUDITOR_GENERAL', 'VENDEDOR'])
              {
                'id': role,
                'username': role,
                'nombre_completo': role == 'VENDEDOR' ? 'David' : role,
                'email': 'prueba@example.invalid',
                'rol': role,
                'activo': true
              },
          ];
        }
        if (options.path.contains('/barcode/')) {
          if (options.path.endsWith('missing')) {
            handler.reject(DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response(requestOptions: options, statusCode: 404)));
            return;
          }
          data = {
            'id': 'product',
            'nombre': 'Arroz',
            'codigo_barras': '0012345678905',
            'precio_venta': 12,
            'precio_costo': 8,
            'stock_actual': 10
          };
        }
        handler
            .resolve(Response(requestOptions: options, statusCode: 200, data: {
          'data': data,
          'meta': {'total': 3}
        }));
      }));
    final container = ProviderContainer(overrides: [
      dioProvider.overrideWithValue(dio),
      cameraAccessProvider.overrideWithValue(camera)
    ]);
    addTearDown(container.dispose);
    addTearDown(dio.close);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: _TestApp(screen)));
    await tester.pumpAndSettle();
    return (container, requests);
  }

  testWidgets('real role names display accurately; auditor has no edit menu',
      (tester) async {
    await mount(tester, const UsersScreen(), dark: true);
    expect(find.text('Administrador'), findsOneWidget);
    expect(find.text('Auditor general'), findsOneWidget);
    expect(find.text('Vendedor'), findsOneWidget);
    expect(find.byType(PopupMenuButton<String>), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await expectLater(find.byKey(const Key('capture')),
        matchesGoldenFile('goldens/users_dark_mobile.png'));
  });

  testWidgets('theme palette applies immediately, persists and handles rapid taps',
      (tester) async {
    final (container, _) = await mount(tester, const UsersScreen());
    final screen = tester.element(find.byType(UsersScreen));
    await tester.tap(find.byKey(const Key('theme-toggle')));
    await tester.pump();
    expect(Theme.of(screen).brightness, Brightness.dark);
    await tester.pump(const Duration(milliseconds: 140));
    final transition = Theme.of(screen).extension<AppPalette>()!;
    expect(transition.progress, 1);
    await tester.pumpAndSettle();
    expect(identical(screen, tester.element(find.byType(UsersScreen))), isTrue);
    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(Theme.of(tester.element(find.byType(UsersScreen))).brightness,
        Brightness.dark);
    expect((await SharedPreferences.getInstance()).getString('appearance.mode'),
        'dark');
    final reopened = ProviderContainer();
    addTearDown(reopened.dispose);
    reopened.read(themeModeProvider);
    await tester.pumpAndSettle();
    expect(reopened.read(themeModeProvider), ThemeMode.dark);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('theme-toggle')));
      await tester.pump(const Duration(milliseconds: 35));
    }
    await tester.pumpAndSettle();
    expect(container.read(themeModeProvider), ThemeMode.light);
    expect((await SharedPreferences.getInstance()).getString('appearance.mode'),
        'light');
    expect(Theme.of(tester.element(find.byType(UsersScreen))).brightness,
        Brightness.light);
  });

  testWidgets(
      'external scanner preserves leading zeroes and repeated scans add units',
      (tester) async {
    final (container, requests) =
        await mount(tester, const PosScreen(), dark: true);
    final field = find.widgetWithText(TextField, 'Escanear código de barras');
    for (var i = 0; i < 2; i++) {
      await tester.enterText(field, ' 0012345678905 ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }
    expect(
        requests.where((r) => r.path.endsWith('/barcode/0012345678905')).length,
        2);
    expect(container.read(cartProvider).single.cantidad, 2);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await tester.enterText(field, 'missing');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('No hay un producto activo con el código missing.'),
        findsOneWidget);
    expect(container.read(cartProvider).single.cantidad, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tab suffix submits once and keeps the scanner ready', (tester) async {
    final (container, requests) = await mount(tester, const PosScreen());
    final field = find.widgetWithText(TextField, 'Escanear código de barras');
    await tester.enterText(field, ']E00012345678905');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(container.read(cartProvider).single.cantidad, 1);
    expect(requests.where((r)=>r.path.endsWith('/barcode/0012345678905')).length,1);
    expect(tester.widget<TextField>(field).controller!.text,isEmpty);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus,true);
    expect(tester.takeException(),isNull);
  });

  testWidgets('camera detection adds once and releases the camera on exit',
      (tester) async {
    final previous = MobileScannerPlatform.instance;
    final camera = _Camera();
    MobileScannerPlatform.instance = camera;
    addTearDown(() async {
      MobileScannerPlatform.instance = previous;
      await camera.captures.close();
    });
    final (container, _) = await mount(tester, const PosScreen(), camera: true);
    await tester.tap(find.byTooltip('Escanear con cámara'));
    await tester.pumpAndSettle();
    final capture =
        BarcodeCapture(barcodes: [const Barcode(rawValue: '0012345678905')]);
    camera.captures.add(capture);
    camera.captures.add(capture);
    await tester.pumpAndSettle();
    await tester
        .pump(); // La liberación del controlador termina después de dispose.
    expect(find.byType(BarcodeScannerScreen), findsNothing);
    expect(container.read(cartProvider).single.cantidad, 1);
    expect(camera.stopped, isTrue,
        reason:
            'disposed=${camera.disposed}, remaining=${find.byType(MobileScanner, skipOffstage: false).evaluate().length}');
    expect(camera.disposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unavailable camera explains the external scanner alternative',
      (tester) async {
    await mount(tester, const PosScreen());
    await tester.tap(find.byTooltip('Escanear con cámara'));
    await tester.pumpAndSettle();
    expect(find.byType(MobileScanner), findsNothing);
    expect(find.textContaining('lector USB o Bluetooth'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
