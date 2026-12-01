import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/business_events.dart';
import 'package:minimarket_flutter/core/network/business_revision.dart';
import 'package:minimarket_flutter/core/network/dio_client.dart';
import 'package:minimarket_flutter/core/widgets/product_card.dart';
import 'package:minimarket_flutter/features/auth/models/auth_state.dart';
import 'package:minimarket_flutter/features/auth/models/usuario_model.dart';
import 'package:minimarket_flutter/features/auth/providers/auth_provider.dart';
import 'package:minimarket_flutter/features/products/presentation/screens/products_screen.dart';
import 'package:minimarket_flutter/features/pos/presentation/screens/pos_screen.dart';

class _User extends AuthNotifier {
  _User(this.role);
  final String role;
  @override AuthState build()=>AuthAuthenticated(token:'test',user:UsuarioModel(
    id:'qa',nombreCompleto:'QA',username:'qa',email:'qa@example.invalid',rol:role));
}

void main() {
  for(final role in ['ADMINISTRADOR','VENDEDOR']) {
    testWidgets('$role catalog retains persisted photo on reload and live changes', (tester) async {
      final events=StreamController<String>();
      String? photo;
      final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(r,h)=>h.resolve(
        Response(requestOptions:r,statusCode:200,data:{'data':[{'id':'p','nombre':'Pepsi QA',
          'imagen_url':photo,'precio_venta':10,'stock_actual':7,'stock_minimo':2}],'meta':{'total':1}}))));
      final container=ProviderContainer(overrides:[dioProvider.overrideWithValue(dio),
        authProvider.overrideWith(()=>_User(role)),businessEventsProvider.overrideWith((_)=>events.stream)]);
      final live=container.listen(businessLiveUpdatesProvider,(_,__){});
      Widget screen()=>UncontrolledProviderScope(container:container,child:MaterialApp(home:Consumer(builder:(_,ref,__) {
        final items=ref.watch(productsListProvider).items;
        return Text(items.isEmpty?'loading':'${items.single['imagen_url']}');
      })));
      await tester.pumpWidget(screen());await tester.pumpAndSettle();
      expect(find.text('null'),findsOneWidget);
      photo='/uploads/img/productos/company/new.webp';
      events.add('producto.actualizado');await tester.pumpAndSettle();
      expect(find.text(photo),findsOneWidget);
      await tester.pumpWidget(const SizedBox());await tester.pumpAndSettle();
      await tester.pumpWidget(screen());await tester.pumpAndSettle();
      expect(find.text(photo),findsOneWidget);
      photo=null;container.read(businessRevisionProvider.notifier).changed();await tester.pumpAndSettle();
      expect(find.text('null'),findsOneWidget);
      await tester.pumpWidget(const SizedBox());live.close();container.dispose();dio.close();unawaited(events.close());
    });
  }
  testWidgets('seller POS refreshes searched photo and stock without losing cart', (tester) async {
    String? photo;
    final dio=Dio()..interceptors.add(InterceptorsWrapper(onRequest:(r,h)=>h.resolve(Response(
      requestOptions:r,statusCode:200,data:{'data':r.path=='/cajas/activa'?{'id':'cash','monto_apertura':0}:
        r.path=='/productos/catalogo'?[{'id':'p','nombre':'Pepsi QA','imagen_url':photo,'precio_venta':10,'stock_actual':7}]:{}}))));
    final container=ProviderContainer(overrides:[dioProvider.overrideWithValue(dio),authProvider.overrideWith(()=>_User('VENDEDOR'))]);
    await tester.pumpWidget(UncontrolledProviderScope(container:container,child:const MaterialApp(home:Scaffold(body:PosScreen()))));
    await tester.pumpAndSettle();
    final search=find.widgetWithText(TextField,'Buscar producto por nombre');
    expect(search,findsOneWidget);
    await tester.enterText(search,'Pepsi');await tester.pump(const Duration(milliseconds:300));await tester.pumpAndSettle();
    expect(tester.widget<ProductPhoto>(find.byType(ProductPhoto)).url,isNull);
    container.read(cartProvider.notifier).addOrUpdate(CartItem(productoId:'p',nombre:'Pepsi QA',precioBase:10));
    photo='/uploads/img/productos/company/new.webp';
    container.read(businessRevisionProvider.notifier).changed();await tester.pump();await tester.pump(const Duration(milliseconds:300));
    expect(tester.widget<ProductCard>(find.byType(ProductCard)).product['imagen_url'],photo);
    expect(container.read(cartProvider).single.cantidad,1);
    await tester.pumpWidget(const SizedBox());container.dispose();dio.close();
  });
}
