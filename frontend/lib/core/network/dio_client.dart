import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../storage/session_storage.dart';
import '../constants/api_constants.dart';
import 'business_revision.dart';
import 'session_interceptor.dart';

class SessionExpiryNotifier extends Notifier<int> {
  @override int build()=>0;
  void expire()=>state++;
}
final sessionExpiryProvider=NotifierProvider<SessionExpiryNotifier,int>(SessionExpiryNotifier.new);

final dioProvider=Provider<Dio>((ref){
  final dio=Dio(BaseOptions(baseUrl:ApiConstants.baseUrl,
    connectTimeout:const Duration(seconds:20),receiveTimeout:const Duration(seconds:30),
    headers:{'Content-Type':'application/json','Accept':'application/json'}));
  final session=SessionInterceptor(dio:dio,storage:sessionStorage,
    refreshClient:Dio(BaseOptions(baseUrl:ApiConstants.baseUrl,
      connectTimeout:const Duration(seconds:10),receiveTimeout:const Duration(seconds:20))),
    onExpired:()=>ref.read(sessionExpiryProvider.notifier).expire());
  dio.interceptors.add(session);
  dio.interceptors.add(InterceptorsWrapper(onResponse:(response,handler){
    final r=response.requestOptions;
    if(['POST','PUT','PATCH','DELETE'].contains(r.method)&&
      r.uri.origin==Uri.parse(ApiConstants.baseUrl).origin&&
      RegExp(r'/api/v1/(productos|inventario|ventas|compras|cajas|configuracion)(/|$)').hasMatch(r.uri.path)&&
      (response.statusCode??500)<300){ref.read(businessRevisionProvider.notifier).changed();}
    handler.next(response);
  }));
  ref.onDispose((){session.dispose();dio.close();});
  return dio;
});
