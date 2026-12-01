import 'package:minimarket_flutter/features/settings/presentation/screens/installation_screen.dart';
import 'package:flutter/material.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/widgets/animated_blue_background.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/features/auth/presentation/screens/login_screen.dart';
import 'package:minimarket_flutter/features/auth/presentation/screens/password_recovery_screen.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';

class FakeAuth extends AuthNotifier {
  int calls = 0;
  @override
  AuthState build() => const AuthState.unauthenticated();
  @override
  Future<void> login(String username, String password, {String? sucursalId}) async {
    calls++;
    state = const AuthMfaRequired(
        challengeToken: 'test',
        otpauthUri:
            'otpauth://totp/MiniMarket:demo?secret=JBSWY3DPEHPK3PXP&issuer=MiniMarket&digits=6&period=30');
  }
}

Widget login(FakeAuth auth, {bool reduced = true, bool dark = false}) =>
    ProviderScope(
      overrides: [installationStatusProvider.overrideWith((ref) async => false), authProvider.overrideWith(() => auth), branchesProvider.overrideWith((ref) async => [{'id':'jumbo','nombre':'Jumbo'},{'id':'lider','nombre':'Líder'}])],
      child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme:
              dark ? AppTheme.darkTheme : ThemeData(fontFamily: 'TestRoboto'),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: const LoginScreen(),
          )),
    );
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
  testWidgets('login preserves validation, focus and MFA transition',
      (tester) async {
    final auth = FakeAuth();
    await tester.pumpWidget(login(auth));
    await tester.pump();
    expect(find.byKey(const Key('theme-toggle')), findsNothing);
    await tester.ensureVisible(find.text('Ingresar al Sistema'));
    await tester.tap(find.text('Ingresar al Sistema'));
    await tester.pump();
    expect(find.text('Campo requerido'), findsNWidgets(2));
    expect(auth.calls, 0);
    await tester.enterText(find.byType(TextFormField).first, 'demo');
    await tester.enterText(find.byType(TextFormField).last, 'Password123');
    await tester.ensureVisible(find.text('Ingresar al Sistema'));
    await tester.tap(find.text('Ingresar al Sistema'));
    await tester.pump();
    expect(auth.calls, 1);
    expect(find.text('Vincula tu autenticador'), findsOneWidget);
    expect(find.text('Código de 6 dígitos'), findsOneWidget);
    expect(find.text('Ingresar al Sistema'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('recovery validates email and code step fields',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: PasswordRecoveryScreen())));
    await tester.tap(find.text('Enviar código'));
    await tester.pump();
    expect(find.text('Escribe un correo válido'), findsOneWidget);
    await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: PasswordRecoveryScreen(reset: true))));
    await tester.pump();
    await tester.tap(find.text('Guardar contraseña'));
    await tester.pump();
    expect(find.text('Escribe un correo válido'), findsOneWidget);
    expect(find.text('El código tiene 6 dígitos'), findsOneWidget);
    expect(find.text('Revisa los requisitos de la contraseña'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final size in [
    const Size(1440, 900),
    const Size(390, 844),
    const Size(320, 568)
  ]) {
    testWidgets('login fits ${size.width}x${size.height}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(login(FakeAuth()));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Ingresar al Sistema'));
      await tester.ensureVisible(find.text('Ingresar al Sistema'));
      await tester.tap(find.text('Ingresar al Sistema'));
      await tester.pump();
      expect(find.text('Campo requerido'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
      'waves repaint without rebuilding child and preserve pointer input',
      (tester) async {
    var builds = 0, taps = 0;
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: AnimatedBlueBackground(
      child: Builder(builder: (context) {
        builds++;
        return Center(
            child: FilledButton(
                onPressed: () => taps++, child: const Text('Press')));
      }),
    ))));
    final initial = builds;
    await tester.pump(const Duration(seconds: 2));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(50, 50));
    await mouse.moveTo(const Offset(200, 150));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Press'));
    expect(taps, 1);
    expect(builds, initial);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
  testWidgets('reduced motion stops automatic animation', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: MediaQuery(
      data: MediaQueryData(disableAnimations: true),
      child: AnimatedBlueBackground(child: SizedBox()),
    )));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(seconds: 30));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
  testWidgets('desktop login visual snapshot', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
        RepaintBoundary(key: const Key('capture'), child: login(FakeAuth())));
    await tester.pumpAndSettle();
    await expectLater(find.byKey(const Key('capture')),
        matchesGoldenFile('goldens/login_desktop.png'));
  });
  testWidgets('mobile MFA visual snapshot', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = FakeAuth();
    await tester.pumpWidget(
        RepaintBoundary(key: const Key('capture'), child: login(auth)));
    await auth.login('demo', 'test');
    await tester.pumpAndSettle();
    await expectLater(find.byKey(const Key('capture')),
        matchesGoldenFile('goldens/login_mfa_mobile.png'));
    expect(tester.takeException(), isNull);
  });
  testWidgets('MFA QR and instructions remain readable in the dark theme',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = FakeAuth();
    await tester.pumpWidget(RepaintBoundary(
        key: const Key('capture'), child: login(auth, dark: true)));
    await auth.login('demo', 'test');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Vincula tu autenticador'));
    await tester.pumpAndSettle();
    await expectLater(find.byKey(const Key('capture')),
        matchesGoldenFile('goldens/login_mfa_dark_mobile.png'));
    expect(tester.takeException(), isNull);
  });
}
