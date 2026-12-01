import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../storage/session_storage.dart';

/// Renueva una sola vez y nunca interpreta una caída de red como revocación.
class SessionInterceptor extends Interceptor {
  SessionInterceptor({required this.dio,required this.refreshClient,required this.storage,
    required this.onExpired,this.proactive=true});
  final Dio dio,refreshClient;
  final SessionStorage storage;
  final VoidCallback onExpired;
  final bool proactive;
  Future<String?>? _pending;
  Timer? _timer;
  bool _disposed=false, _notified=false;
  bool _sameOrigin(RequestOptions o)=>o.uri.origin==Uri.parse(dio.options.baseUrl).origin;
  bool _public(RequestOptions o)=>o.uri.path.endsWith('/instalacion') || RegExp(r'/auth/(login|refresh|mfa(?:/|$)|forgot-password|reset-password)').hasMatch(o.uri.path);
  bool _due(String token) {
    try { final data=jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1]))));
      return (data['exp'] as num)*1000-DateTime.now().millisecondsSinceEpoch<=60000;
    }catch(_){return false;}
  }
  Future<void> _expire(String reason) async {
    if(_notified || _disposed)return;
    _notified=true;_timer?.cancel();_timer=null;
    await storage.delete(key:'access_token');await storage.delete(key:'refresh_token');
    debugPrint('session_ended: $reason');
    if(!_disposed)onExpired();
  }
  Future<String?> refresh() {
    if(_pending!=null)return _pending!;
    final pending=_refresh();_pending=pending;
    return pending.whenComplete(() {if(identical(_pending,pending))_pending=null;});
  }
  Future<String?> _refresh() async {
    final refreshToken=await storage.read(key:'refresh_token');
    if(refreshToken==null){await _expire('missing_refresh_token');return null;}
    try {
      final result=await refreshClient.post('/auth/refresh',data:{'refreshToken':refreshToken});
      final data=result.data['data'] as Map;
      final access=data['accessToken'] as String, refresh=data['refreshToken'] as String;
      if(_disposed || await storage.read(key:'refresh_token') != refreshToken)return null;
      await storage.write(key:'access_token',value:access);
      await storage.write(key:'refresh_token',value:refresh);
      _notified=false;return access;
    } on DioException catch(e) {
      if(e.response?.statusCode==401){
        if(await storage.read(key:'refresh_token') == refreshToken)await _expire('refresh_rejected');
      }
      else {debugPrint('session_refresh_deferred: ${e.type.name}');}
      rethrow;
    }
  }
  Future<String?> ensureFresh() async {
    final token=await storage.read(key:'access_token');
    if(token==null)return null;
    if(!_due(token))return token;
    return refresh();
  }
  @override void onRequest(RequestOptions options,RequestInterceptorHandler handler) async {
    if(!_sameOrigin(options)||_public(options)){handler.next(options);return;}
    try {
      final token=await ensureFresh();
      if(token!=null) {
        options.headers['Authorization']='Bearer $token';
        if(proactive&&!_disposed)_timer??=Timer.periodic(const Duration(seconds:30),(_){unawaited(ensureFresh().catchError((Object _)=>null));});
      }
      handler.next(options);
    }catch(e){handler.reject(e is DioException?DioException(requestOptions:options,type:e.type,response:e.response,error:e.error):DioException(requestOptions:options,error:e));}
  }
  @override void onError(DioException err,ErrorInterceptorHandler handler) async {
    final error=err;
    final o=error.requestOptions;final body=error.response?.data;
    final code=body is Map&&body['error'] is Map?body['error']['code']:null;
    if (_disposed || (o.headers['X-Sucursal-Id'] != null &&
        o.headers['X-Sucursal-Id'] != dio.options.headers['X-Sucursal-Id'])) {
      handler.next(error);return;
    }
    final invalid=['TOKEN_INVALIDO','TOKEN_EXPIRADO','TOKEN_REVOCADO','TOKEN_REQUERIDO'].contains(code);
    if(error.response?.statusCode!=401||!invalid||!_sameOrigin(o)||_public(o)){handler.next(error);return;}
    if(o.extra['sessionRetried']==true){await _expire('access_rejected_after_refresh');handler.next(error);return;}
    try{
      final current=await storage.read(key:'access_token');
      // Otra petición pudo renovar mientras esta respuesta 401 estaba en tránsito.
      final token=current!=null&&o.headers['Authorization']!='Bearer $current'?current:await refresh();
      if(token==null){handler.next(error);return;}
      o.extra['sessionRetried']=true;o.headers['Authorization']='Bearer $token';
      if(o.data is FormData)o.data=(o.data as FormData).clone();
      handler.resolve(await dio.fetch(o));
    } on DioException catch(e){handler.next(e);}catch(_){handler.next(error);}
  }
  void dispose(){_disposed=true;_timer?.cancel();refreshClient.close();}
}
