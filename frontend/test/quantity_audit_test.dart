import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/utils/parsers.dart';
import 'package:minimarket_flutter/features/audit/presentation/screens/audit_screen.dart';

void main() {
  test('stock NUMERIC strings hide trailing zeroes without losing fractions', () {
    expect(fmtQuantity('5.000'),'5');
    expect(fmtQuantity('5000.000'),'5000');
    expect(fmtQuantity('0.125'),'0.125');
    expect(fmtQuantity('1.500'),'1.5');
    expect(fmtQuantity(0),'0');
  });
  for(final width in [320.0,1440.0]) {
    testWidgets('audit unlocks, filters and opens sale detail at $width', (tester) async {
      tester.view.physicalSize=Size(width,900);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(r,h){
        dynamic data;
        if(r.path.endsWith('acceso')) {data={'unlocked':false};}
        else if(r.path.endsWith('desbloquear')) {data={'expiresIn':300};}
        else if(r.path.endsWith('opciones')) {data={'usuarios':[{'id':'david','username':'david','nombre_completo':'David'}]};}
        else if(r.path.contains('/evento/')) {data={'detalle':{'recibo':'QA-123','productos':[{'producto':'Leche','cantidad':2,'precio':10,'subtotal':20}],'pagos':[{'metodo':'EFECTIVO','monto':20}]},'relacionados':[]};}
        else {data=[{'secuencia':'12','sucursal':'Jumbo','actor':{'nombre_completo':'David','username':'david','rol':'VENDEDOR'},'event':{'accion':'VENTAS_INSERT','recurso':'ventas','recurso_id':'sale','ocurrido_en':'2026-10-21T12:00:00Z','payload':{'resultado':'ACEPTADO','importe':'20.00'}}}];}
        h.resolve(Response(requestOptions:r,data:{'data':data},statusCode:200));
      }));
      await tester.pumpWidget(ProviderScope(overrides:[dioProvider.overrideWithValue(dio)],child:const MaterialApp(home:AuditScreen())));
      await tester.pumpAndSettle();
      expect((tester.getCenter(find.byType(Card).first).dx - width / 2).abs(), lessThan(2));
      await tester.enterText(find.byType(TextField),'123456');
      await tester.tap(find.text('Acceder a auditoría'));await tester.pumpAndSettle();
      expect(find.text('Sucursal'),findsNothing);
      expect(find.textContaining('Jumbo'),findsNothing);
      expect(find.text('Resultado'),findsOneWidget);
      await tester.ensureVisible(find.text('ventas insert'));await tester.tap(find.text('ventas insert'));await tester.pumpAndSettle();
      expect(find.text('QA-123'),findsOneWidget);expect(find.text('Leche'),findsOneWidget);
      expect(tester.takeException(),isNull);
      dio.close();
    });
    testWidgets('audit identifies actor without legacy branch at width $width', (tester) async {
      tester.view.physicalSize=Size(width,800);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:AuditEventCard(row:{
        'secuencia':'12','sucursal':'Jumbo','actor':{'nombre_completo':'David Vendedor','username':'david','rol':'VENDEDOR'},
        'event':{'accion':'VENTAS_INSERT','ocurrido_en':'2026-10-21T12:00:00Z','payload':{'resultado':'ACEPTADO','importe':'20.00','moneda':'BOB'}},
      }))));
      expect(find.text('David Vendedor · @david'),findsOneWidget);
      expect(find.textContaining('Jumbo'),findsNothing);
      expect(find.text('BOB 20.00'),findsOneWidget);
      expect(tester.takeException(),isNull);
    });
  }
  testWidgets('audit resumes an unlocked session after page reload', (tester) async {
    final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(r,h){
      dynamic data;
      if(r.path.endsWith('acceso')) {data={'unlocked':true,'expiresIn':300};}
      else if(r.path.endsWith('opciones')) {data={'usuarios':[]};}
      else {data=[{'secuencia':'12','sucursal':'Jumbo','actor':{'nombre_completo':'David','username':'david'},'event':{'accion':'VENTAS_INSERT','recurso':'ventas','ocurrido_en':'2026-10-21T12:00:00Z','payload':{'resultado':'ACEPTADO'}}}];}
      h.resolve(Response(requestOptions:r,data:{'data':data},statusCode:200));
    }));
    await tester.pumpWidget(ProviderScope(overrides:[dioProvider.overrideWithValue(dio)],child:const MaterialApp(home:AuditScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Acceder a auditoría'),findsNothing);
    expect(find.text('ventas insert'),findsOneWidget);
    dio.close();
  });
}
