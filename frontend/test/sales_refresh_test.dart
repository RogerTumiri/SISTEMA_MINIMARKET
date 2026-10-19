import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/business_events.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/sales/presentation/screens/sales_screen.dart';

class _Seller extends AuthNotifier {
  @override AuthState build() => AuthAuthenticated(token:'test',user:UsuarioModel(
    id:'seller',nombreCompleto:'Vendedor',username:'seller',email:'test@example.invalid',rol:'VENDEDOR'));
}
void main() {
  testWidgets('live sale refreshes seller history and errors remain visible', (tester) async {
    final events=StreamController<String>();
    var calls=0; var fail=false;
    final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(r,h){
      calls++;
      if(fail){h.reject(DioException(requestOptions:r));return;}
      h.resolve(Response(requestOptions:r,statusCode:200,data:{'data':[],'meta':{'total':0}}));
    }));
    final container=ProviderContainer(overrides:[
      dioProvider.overrideWithValue(dio),authProvider.overrideWith(_Seller.new),
      businessEventsProvider.overrideWith((_)=>events.stream),
    ]);
    final live=container.listen(businessLiveUpdatesProvider,(_,__){});
    await tester.pumpWidget(UncontrolledProviderScope(container:container,child:const MaterialApp(home:SalesScreen())));
    await tester.pumpAndSettle();expect(calls,1);
    events.add('venta.nueva');await tester.pumpAndSettle();expect(calls,2);
    fail=true;events.add('venta.anulada');await tester.pumpAndSettle();
    expect(find.text('No se pudo cargar el historial. Intenta nuevamente.'),findsOneWidget);
    expect(find.text('Reintentar'),findsOneWidget);
    await tester.pumpWidget(const SizedBox());live.close();container.dispose();dio.close();unawaited(events.close());
  });
}
