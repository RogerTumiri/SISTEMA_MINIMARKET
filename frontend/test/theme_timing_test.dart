import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:minimarket_flutter/main.dart';
import 'package:minimarket_flutter/core/router/app_router.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/core/theme/theme_mode_provider.dart';

void main(){
 testWidgets('theme reaches final colors within 200 ms', (tester) async {
  SharedPreferences.setMockInitialValues({'appearance.mode':'light'});
  Color? color;
  final router=GoRouter(routes:[GoRoute(path:'/',builder:(_,__)=>Builder(builder:(context){
    color=context.colors.background;
    return Scaffold(body:GridView.count(crossAxisCount:4,children:List.generate(24,(i)=>Card(child:Text('Producto $i')))));
  }))]);
  final container=ProviderContainer(overrides:[routerProvider.overrideWithValue(router)]);
  await tester.pumpWidget(UncontrolledProviderScope(container:container,child:const MiniMarketApp()));
  await tester.pumpAndSettle();
  await container.read(themeModeProvider.notifier).select(ThemeMode.dark);await tester.pump();
  var elapsed=0;
  while(color!=const AppPalette(true).background&&elapsed<1000){await tester.pump(const Duration(milliseconds:16));elapsed+=16;}
  // Medición del reloj de animación; no equivale a FPS de un teléfono físico.
  debugPrint('THEME_TRANSITION_MS=$elapsed');
  await tester.pumpWidget(const SizedBox());container.dispose();router.dispose();
  expect(elapsed,lessThanOrEqualTo(200));
 });
}
