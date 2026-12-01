import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/features/products/presentation/screens/product_form_screen.dart';

void main(){
 testWidgets('name check debounces, shows existing barcode and disables creation', (tester)async{
  final lookups=<String>[];
  final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(r,h){
   dynamic data=[];
   if(r.path=='/productos/duplicado'){
     lookups.add(r.queryParameters['nombre']);
     data={'id':'product','nombre':'Arroz Grano de Oro','codigo_barras':'777','activo':true};
   }
   h.resolve(Response(requestOptions:r,statusCode:200,data:{'data':data}));
  }));
  await tester.pumpWidget(ProviderScope(overrides:[dioProvider.overrideWithValue(dio)],child:const MaterialApp(home:ProductFormScreen())));
  await tester.pumpAndSettle();
  final name=find.widgetWithText(TextFormField,'Nombre *');
  await tester.enterText(name,'Arro');await tester.pump(const Duration(milliseconds:200));
  await tester.enterText(name,'Arroz  Grano de Oro');await tester.pump(const Duration(milliseconds:399));expect(lookups,isEmpty);
  await tester.pump(const Duration(milliseconds:2));await tester.pumpAndSettle();
  expect(lookups,['Arroz  Grano de Oro']);expect(find.text('Este producto ya existe. Si es otro tamaño, indícalo abajo.'),findsOneWidget);
  expect(find.text('Arroz Grano de Oro · Código: 777'),findsOneWidget);
  expect(tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton,'Crear')).onPressed,isNull);
  await tester.pumpWidget(const SizedBox());dio.close();
 });
}
