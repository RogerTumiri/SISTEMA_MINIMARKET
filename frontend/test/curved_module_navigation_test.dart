import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/navigation/app_modules.dart';
import 'package:minimarket_flutter/core/widgets/curved_module_navigation.dart';

const _bubbleKey = Key('navigation-bubble');
const _iconKey = Key('navigation-bubble-icon');

Future<(ValueNotifier<int>, List<int>)> _mount(
  WidgetTester tester, {
  int selected = 0,
  List<AppModule> destinations = primaryModules,
  bool disableAnimations = false,
  TextDirection direction = TextDirection.ltr,
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final selection = ValueNotifier(selected);
  final taps = <int>[];
  addTearDown(selection.dispose);
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: disableAnimations,
      ),
      child: Directionality(textDirection: direction, child: child!),
    ),
    home: Scaffold(
      body: const SizedBox.expand(),
      bottomNavigationBar: ValueListenableBuilder<int>(
        valueListenable: selection,
        builder: (context, index, child) => RepaintBoundary(
          key: const Key('bar-preview'),
          child: CurvedModuleNavigation(
            destinations: destinations,
            selected: index,
            onSelected: (next) {
              taps.add(next);
              selection.value = next;
            },
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return (selection, taps);
}

Finder _module(String route) => find.byKey(ValueKey('module-$route'));

void main() {
  setUpAll(() async {
    final font = FontLoader('Roboto');
    font.addFont(Future.value(ByteData.sublistView(
        await File('test/fonts/Roboto-Regular.ttf').readAsBytes())));
    await font.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  testWidgets('bubble descends, changes its icon while hidden, and rises',
      (tester) async {
    final (_, taps) = await _mount(tester);
    final bubble = find.byKey(_bubbleKey);
    final raised = tester.getTopLeft(bubble);
    final circle = tester.widget<DecoratedBox>(
        find.descendant(of: bubble, matching: find.byType(DecoratedBox)));
    expect((circle.decoration as BoxDecoration).color, AppColors.primary);
    await expectLater(find.byKey(const Key('bar-preview')),
        matchesGoldenFile('goldens/navigation_raised.png'));
    expect(tester.widget<Icon>(find.byKey(_iconKey)).icon,
        primaryModules.first.icon);

    await tester.tap(_module('/pos'));
    // Navigation responds to the tap, before the decorative animation ends.
    expect(taps, [1]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final descending = tester.getTopLeft(bubble);
    await expectLater(find.byKey(const Key('bar-preview')),
        matchesGoldenFile('goldens/navigation_descending.png'));
    expect(descending.dy, greaterThan(raised.dy));
    expect(tester.widget<Icon>(find.byKey(_iconKey)).icon,
        primaryModules.first.icon);

    await tester.pump(const Duration(milliseconds: 110));
    final submerged = tester.getTopLeft(bubble);
    await expectLater(find.byKey(const Key('bar-preview')),
        matchesGoldenFile('goldens/navigation_submerged.png'));
    expect(submerged.dy, greaterThan(raised.dy + 30));
    await tester.pump(const Duration(milliseconds: 60));
    await expectLater(find.byKey(const Key('bar-preview')),
        matchesGoldenFile('goldens/navigation_rising.png'));
    expect(
        tester.widget<Icon>(find.byKey(_iconKey)).icon, primaryModules[1].icon);

    await tester.pumpAndSettle();
    expect(tester.getTopLeft(bubble).dy, closeTo(raised.dy, .01));
    expect(tester.getCenter(bubble).dx,
        closeTo(tester.getCenter(_module('/pos')).dx, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('rapid taps retarget from the visible bubble position',
      (tester) async {
    final (_, taps) = await _mount(tester);
    final bubble = find.byKey(_bubbleKey);
    final raisedY = tester.getTopLeft(bubble).dy;
    await tester.tap(_module('/inventory'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final beforeRetarget = tester.getTopLeft(bubble);

    await tester.tap(_module('/pos'));
    expect(taps, [4, 1]);
    await tester.pump();
    final afterRetarget = tester.getTopLeft(bubble);
    expect(afterRetarget.dx, closeTo(beforeRetarget.dx, .01));
    expect(afterRetarget.dy, closeTo(beforeRetarget.dy, .01));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tap(_module('/sales'));
    expect(taps, [4, 1, 3]);
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(bubble).dy, closeTo(raisedY, .01));
    expect(tester.getCenter(bubble).dx,
        closeTo(tester.getCenter(_module('/sales')).dx, .01));
    expect(
        tester.widget<Icon>(find.byKey(_iconKey)).icon, primaryModules[3].icon);
    expect(tester.takeException(), isNull);
  });

  testWidgets('secondary modules have no false primary selection',
      (tester) async {
    final (selection, _) = await _mount(tester);
    selection.value = -1;
    await tester.pumpAndSettle();
    expect(find.byKey(_bubbleKey), findsNothing);
    expect(
        find.byWidgetPredicate((widget) =>
            widget is Semantics && widget.properties.selected == true),
        findsNothing);

    await tester.tap(_module('/products'));
    await tester.pumpAndSettle();
    expect(find.byKey(_bubbleKey), findsOneWidget);
    expect(tester.getCenter(find.byKey(_bubbleKey)).dx,
        closeTo(tester.getCenter(_module('/products')).dx, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion selects immediately without a dip',
      (tester) async {
    await _mount(tester, disableAnimations: true);
    final bubble = find.byKey(_bubbleKey);
    final raisedY = tester.getTopLeft(bubble).dy;
    await tester.tap(_module('/sales'));
    await tester.pump();

    expect(tester.getTopLeft(bubble).dy, closeTo(raisedY, .01));
    expect(tester.getCenter(bubble).dx,
        closeTo(tester.getCenter(_module('/sales')).dx, .01));
    expect(
        tester.widget<Icon>(find.byKey(_iconKey)).icon, primaryModules[3].icon);
    expect(tester.takeException(), isNull);
  });

  testWidgets('four seller destinations also align in right-to-left layouts',
      (tester) async {
    final sellerModules = primaryModules.where((m) => !m.adminOnly).toList();
    await _mount(tester,
        destinations: sellerModules, direction: TextDirection.rtl);
    final bubble = find.byKey(_bubbleKey);
    final initialX = tester.getCenter(bubble).dx;
    expect(initialX, closeTo(tester.getCenter(_module('/dashboard')).dx, .01));
    expect(_module('/inventory'), findsNothing);

    await tester.tap(_module('/sales'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(bubble).dx, lessThan(initialX));
    expect(tester.getCenter(bubble).dx,
        closeTo(tester.getCenter(_module('/sales')).dx, .01));
    expect(tester.takeException(), isNull);
  });
}
