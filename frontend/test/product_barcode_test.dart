import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/features/products/presentation/screens/product_form_screen.dart';

void main() {
  for (final tab in [false, true]) {
    testWidgets('product scanner ${tab ? "Tab" : "Enter"} saves and reloads the exact string', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? stored;
      final dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest: (r,h) {
        dynamic data = [];
        if (r.path == '/productos/duplicado') data = null;
        if (r.path == '/unidades-medida') data = [{'id':1,'nombre':'Unidad','simbolo':'ud'}];
        if (r.path == '/productos' && r.method == 'POST') {
          stored = Map<String, dynamic>.from(r.data);
          data = {'id':'saved'};
        }
        if (r.path == '/productos/saved') data = {...stored!, 'id':'saved','unidad_medida':{'id':1},'stock_actual':0};
        h.resolve(Response(requestOptions:r,statusCode:200,data:{'data':data}));
      }));
      final router = GoRouter(initialLocation:'/new',routes:[
        GoRoute(path:'/new',builder:(_,__)=>const ProductFormScreen()),
        GoRoute(path:'/products',builder:(_,__)=>const Scaffold(body:Text('Catálogo'))),
        GoRoute(path:'/edit',builder:(_,__)=>const ProductFormScreen(productId:'saved')),
      ]);
      await tester.pumpWidget(ProviderScope(overrides:[dioProvider.overrideWithValue(dio)],
        child:MaterialApp.router(routerConfig:router)));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField,'Nombre *'),'QA escáner');
      await tester.pump(const Duration(milliseconds:450)); await tester.pumpAndSettle();
      final barcode = find.widgetWithText(TextFormField,'Código de barras');
      await tester.enterText(barcode,']E00012345678905');
      if (tab) { await tester.sendKeyEvent(LogicalKeyboardKey.tab); }
      else { await tester.testTextInput.receiveAction(TextInputAction.done); }
      await tester.pumpAndSettle();
      expect(stored,isNull,reason:'Scanning does not submit the product form');
      expect(tester.widget<TextFormField>(barcode).controller!.text,'0012345678905');
      await tester.enterText(find.widgetWithText(TextFormField,'Precio de venta *'),'10');
      await tester.tap(find.text('Crear')); await tester.pumpAndSettle();
      expect(stored?['codigo_barras'],'0012345678905');
      router.go('/edit'); await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(barcode).controller!.text,'0012345678905');
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox()); router.dispose(); dio.close();
    });
  }
}
