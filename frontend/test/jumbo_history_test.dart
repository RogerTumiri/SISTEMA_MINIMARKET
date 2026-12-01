import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/features/sales/presentation/screens/jumbo_history_dialog.dart';

void main(){
  for(final width in [390.0,1200.0]){
    testWidgets('Jumbo muestra origen, costos desconocidos y revisión sin acciones POS $width',(tester) async {
      tester.view.physicalSize=Size(width,850);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      final requests=<RequestOptions>[];
      final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(r,h){requests.add(r);h.resolve(Response(requestOptions:r,statusCode:200,data:{'data':[
        {'codigo':'00123','descripcion':'Producto Jumbo','fecha':'2026-11-13','cantidad':2,'fila':24,'precio_unitario':3.5,'importe':7,'costo_unitario':null,'costo_total':null,'ganancia_bruta':null,'validacion':[],'lote_id':'lote-jumbo'}
      ],'meta':{'total':1}}));}));
      addTearDown(dio.close);
      await tester.pumpWidget(ProviderScope(overrides:[dioProvider.overrideWithValue(dio)],child:MaterialApp(home:JumboHistoryDialog(desde:DateTime(2025,1,1),hasta:DateTime(2026,11,16)))));
      await tester.pumpAndSettle();
      expect(find.text('Historial anterior'),findsOneWidget);
      expect(find.textContaining('00123'),findsOneWidget);
      expect(find.textContaining('ganancia bruta: Desconocido'),findsOneWidget);
      expect(find.text('Anular'),findsNothing);expect(find.text('Recibo'),findsNothing);
      await tester.tap(find.text('Pendientes'));await tester.pumpAndSettle();
      expect(requests.last.queryParameters['estado'],'PENDIENTE');
      expect(requests.every((r)=>r.method=='GET'&&r.path=='/ventas/historicas'),isTrue);
      expect(tester.takeException(),isNull);
    });
  }
}
