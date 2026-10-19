import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';
import 'package:minimarket_flutter/core/widgets/compact_date_picker.dart';
import 'package:minimarket_flutter/core/widgets/expiry_notifications.dart';
import 'package:minimarket_flutter/features/purchases/presentation/screens/supplier_dialog.dart';
import 'package:minimarket_flutter/features/purchases/presentation/screens/receive_purchase_dialog.dart';

void main(){
  setUpAll(()async{
    for(final name in ['Roboto','Inter']){
      await (FontLoader(name)..addFont(Future.value(ByteData.sublistView(await File('test/fonts/Roboto-Regular.ttf').readAsBytes())))).load();
    }
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  for(final dark in [false,true]){
    testWidgets('calendar compact and legible ${dark?'dark':'light'}',(tester)async{
      tester.view.physicalSize=const Size(1200,850);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner:false,theme:dark?AppTheme.darkTheme:AppTheme.theme,
        home:Scaffold(body:Builder(builder:(context)=>TextButton(onPressed:()=>showCompactDateRangePicker(context,DateTimeRange(start:DateTime(2026,10,1),end:DateTime(2026,10,18)),currentDate:DateTime(2026,10,18)),child:const Text('Personalizado'))))));
      await tester.tap(find.text('Personalizado'));await tester.pumpAndSettle();
      expect(find.text('Aplicar'),findsOneWidget);expect(find.textContaining('octubre'),findsWidgets);
      expect(tester.getSize(find.byType(DateRangePickerDialog)).width,lessThanOrEqualTo(480));
      expect(Theme.of(tester.element(find.byType(DateRangePickerDialog))).brightness,dark?Brightness.dark:Brightness.light);
      expect(tester.takeException(),isNull);
      await expectLater(find.byType(MaterialApp),matchesGoldenFile('goldens/calendar_${dark?'dark':'light'}.png'));
    });
  }
  testWidgets('supplier form validates then returns the saved provider',(tester)async{
    Map<String,dynamic>? saved;final requests=<RequestOptions>[];
    final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(r,h){requests.add(r);h.resolve(Response(requestOptions:r,statusCode:201,data:{'data':{'id':'new-supplier',...r.data as Map}}));}));
    addTearDown(dio.close);
    await tester.pumpWidget(ProviderScope(overrides:[dioProvider.overrideWithValue(dio)],child:MaterialApp(theme:AppTheme.theme,home:Scaffold(body:Builder(builder:(context)=>TextButton(onPressed:()async{saved=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>const SupplierDialog());},child:const Text('Abrir')))))));
    await tester.tap(find.text('Abrir'));await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar proveedor'));await tester.pumpAndSettle();expect(requests,isEmpty);
    await tester.enterText(find.widgetWithText(TextFormField,'Nombre del proveedor *'),'Proveedor Nuevo');
    await tester.tap(find.text('Guardar proveedor'));await tester.pumpAndSettle();
    expect(saved?['nombre_empresa'],'Proveedor Nuevo');expect(requests.single.path,'/proveedores');expect(tester.takeException(),isNull);
  });
  testWidgets('receipt keeps separate expiry dates for different lots on a phone',(tester)async{
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    List<Map<String,dynamic>>? result;
    await tester.pumpWidget(MaterialApp(theme:AppTheme.darkTheme,home:Scaffold(body:Builder(builder:(context)=>TextButton(onPressed:()async{
      result=await showDialog<List<Map<String,dynamic>>>(context:context,builder:(_)=>const ReceivePurchaseDialog(items:[
        {'id':'12345678','producto':{'nombre':'Leche'},'cantidad':5,'lote_codigo':'A','fecha_vencimiento':'2026-11-01'},
        {'id':'87654321','producto':{'nombre':'Leche'},'cantidad':4,'lote_codigo':'B','fecha_vencimiento':'2026-12-01'}]));
    },child:const Text('Recibir'))))));
    await tester.tap(find.text('Recibir'));await tester.pumpAndSettle();expect(tester.takeException(),isNull);
    await tester.tap(find.text('Confirmar recepción'));await tester.pumpAndSettle();
    expect(result?.map((l)=>l['fecha_vencimiento']),['2026-11-01','2026-12-01']);expect(tester.takeException(),isNull);
  });
  testWidgets('expiry notice distinguishes expired, due today and missing dates',(tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[expiryAlertsProvider.overrideWith((_)async=>{'sin_fecha':2,'lotes':[
      {'producto_nombre':'Leche','codigo':'A','cantidad_disponible':3,'fecha_vencimiento':'2026-10-17','dias_restantes':-1},
      {'producto_nombre':'Yogur','codigo':'B','cantidad_disponible':2,'fecha_vencimiento':'2026-10-18','dias_restantes':0},
    ]})],child:MaterialApp(theme:AppTheme.darkTheme,home:const Scaffold(body:ExpiryAlertsList()))));
    await tester.pumpAndSettle();expect(find.textContaining('Vencido'),findsOneWidget);expect(find.textContaining('Vence hoy'),findsOneWidget);expect(find.textContaining('2 lotes con saldo'),findsOneWidget);expect(tester.takeException(),isNull);
  });
}
