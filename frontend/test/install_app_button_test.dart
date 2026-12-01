import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/core/widgets/install_app_button.dart';

void main() {
  testWidgets('availability changes reveal help and hide an installed app',
      (tester) async {
    late ValueChanged<bool> notify;
    var opened = 0;
    var disposed = false;
    bool? requestedDark;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appInstallBridgeProvider.overrideWithValue(AppInstallBridge(
          observeAvailability: (callback) {
            notify = callback;
            callback(true);
            return () => disposed = true;
          },
          showHelp: ({required dark}) {
            opened++;
            requestedDark = dark;
          },
        )),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: InstallAppButton(compact: true)),
      ),
    ));
    expect(find.text(installShortcutLabel), findsOneWidget);
    await tester.tap(find.byKey(const Key('install-app-action')));
    expect(opened, 1);
    expect(requestedDark, isTrue);
    notify(false);
    await tester.pump();
    expect(find.text(installShortcutLabel), findsNothing);
    notify(true);
    await tester.pump();
    expect(find.text(installShortcutLabel), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(disposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('native platform does not offer browser installation',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      theme: AppTheme.theme,
      home: const Scaffold(body: InstallAppButton()),
    )));
    expect(find.byKey(const Key('install-app-action')), findsNothing);
  });
}
