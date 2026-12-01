import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:minimarket_flutter/main.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/settings/presentation/screens/installation_screen.dart';
import 'package:minimarket_flutter/core/network/business_events.dart';
import 'package:minimarket_flutter/core/widgets/expiry_notifications.dart';
import 'package:minimarket_flutter/features/dashboard/presentation/screens/dashboard_screen.dart';
import 'branch_switch_test.dart' show BranchAuth, branches;

void main() {
  for (final width in [390.0, 1440.0]) {
    testWidgets(
        'independent store has no selector at width $width even with legacy choices',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = Size(width, 1000);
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
      if (width < 900) {
        await tester.tap(find.byKey(const Key('module-menu')));
        await tester.pumpAndSettle();
      }
      final store = find.byKey(const Key('active-branch'));
      expect(store, findsOneWidget);
      expect(tester.widget<Text>(store).data, isNotEmpty);
      expect(
          find.descendant(of: store, matching: find.byIcon(Icons.expand_more)),
          findsNothing);
      await tester.tap(store);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(auth.logouts, 0);
      expect(tester.takeException(), isNull);
    });
  }
}
