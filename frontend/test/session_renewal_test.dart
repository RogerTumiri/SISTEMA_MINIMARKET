import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/session_interceptor.dart';
import 'package:minimarket_flutter/core/storage/session_storage.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  final FutureOr<ResponseBody> Function(RequestOptions) respond;
  @override
  Future<ResponseBody> fetch(RequestOptions options,
          Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      respond(options);
  @override
  void close({bool force = false}) {}
}

ResponseBody jsonBody(Object body, [int status = 200]) =>
    ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: ['application/json']
    });
String token(int seconds) => 'header.${base64Url.encode(utf8.encode(jsonEncode({
          'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + seconds
        })))}.signature';

void main() {
  for (final rejected in [false,true]) {
    test('late refresh cannot overwrite or expire a new branch session (rejected=$rejected)', () async {
      final storage=SessionStorage(persistent:false);
      await storage.write(key:'access_token',value:'old-access');
      await storage.write(key:'refresh_token',value:'old-refresh');
      final started=Completer<void>(), release=Completer<void>();
      final dio=Dio(BaseOptions(baseUrl:'http://test.invalid/api/v1'));
      final refresh=Dio(BaseOptions(baseUrl:dio.options.baseUrl));
      refresh.httpClientAdapter=_Adapter((r) async {
        started.complete();await release.future;
        return rejected ? jsonBody({},401) : jsonBody({'data':{'accessToken':'late-access','refreshToken':'late-refresh'}});
      });
      final interceptor=SessionInterceptor(dio:dio,refreshClient:refresh,storage:storage,
        onExpired:()=>fail('An old request expired the new session'),proactive:false);
      final pending=interceptor.refresh();
      await started.future;
      await storage.write(key:'access_token',value:'new-branch-access');
      await storage.write(key:'refresh_token',value:'new-branch-refresh');
      release.complete();
      if(rejected){await expectLater(pending,throwsA(isA<DioException>()));}
      else{expect(await pending,isNull);}
      expect(await storage.read(key:'access_token'),'new-branch-access');
      expect(await storage.read(key:'refresh_token'),'new-branch-refresh');
      interceptor.dispose();dio.close();
    });
  }
  test('installation status stays public with an expired session and unavailable refresh', () async {
    final storage=SessionStorage(persistent:false);
    await storage.write(key:'access_token',value:token(-30));
    await storage.write(key:'refresh_token',value:'old-refresh');
    final dio=Dio(BaseOptions(baseUrl:'http://test.invalid/api/v1'));
    final refresh=Dio(BaseOptions(baseUrl:dio.options.baseUrl));
    var refreshes=0;
    refresh.httpClientAdapter=_Adapter((r){refreshes++;return jsonBody({},500);});
    dio.httpClientAdapter=_Adapter((r){
      expect(r.headers.containsKey('Authorization'),false);
      return jsonBody({'data':{'pendiente':false}});
    });
    final interceptor=SessionInterceptor(dio:dio,refreshClient:refresh,storage:storage,onExpired:()=>fail('Public request expired session'),proactive:false);
    dio.interceptors.add(interceptor);
    expect((await dio.get('/instalacion')).statusCode,200);
    expect(refreshes,0);
    interceptor.dispose();dio.close();
  });
  test(
      'three concurrent 401s renew once and all requests retry, including auth/me',
      () async {
    final storage = SessionStorage(persistent: false);
    await storage.write(key: 'access_token', value: 'old');
    await storage.write(key: 'refresh_token', value: 'refresh');
    var refreshes = 0, ended = 0, accepted = 0;
    final gate = Completer<void>();
    final dio = Dio(BaseOptions(baseUrl: 'http://test.invalid/api/v1'));
    final refresh = Dio(BaseOptions(baseUrl: dio.options.baseUrl));
    refresh.httpClientAdapter = _Adapter((r) async {
      refreshes++;
      await gate.future;
      return jsonBody({
        'data': {'accessToken': token(900), 'refreshToken': 'rotated'}
      });
    });
    dio.httpClientAdapter = _Adapter((r) {
      if (r.headers['Authorization'] == 'Bearer old') {
        return jsonBody({
          'error': {'code': 'TOKEN_INVALIDO'}
        }, 401);
      }
      accepted++;
      return jsonBody({'ok': true});
    });
    final interceptor = SessionInterceptor(
        dio: dio,
        refreshClient: refresh,
        storage: storage,
        onExpired: () => ended++,
        proactive: false);
    dio.interceptors.add(interceptor);
    final requests =
        Future.wait(['/ventas', '/cajas/activa', '/auth/me'].map(dio.get));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    gate.complete();
    await requests;
    expect(refreshes, 1);
    expect(accepted, 3);
    expect(ended, 0);
    expect(await storage.read(key: 'refresh_token'), 'rotated');
    interceptor.dispose();
    dio.close();
  });
  test('expired access token renews before request', () async {
    final storage = SessionStorage(persistent: false);
    await storage.write(key: 'access_token', value: token(-30));
    await storage.write(key: 'refresh_token', value: 'refresh');
    var refreshed = false;
    final dio = Dio(BaseOptions(baseUrl: 'http://test.invalid/api/v1'));
    final refresh = Dio(BaseOptions(baseUrl: dio.options.baseUrl));
    refresh.httpClientAdapter = _Adapter((r) {
      refreshed = true;
      return jsonBody({
        'data': {'accessToken': token(900), 'refreshToken': 'new'}
      });
    });
    dio.httpClientAdapter = _Adapter((r) {
      expect(refreshed, true);
      return jsonBody({'ok': true});
    });
    final interceptor = SessionInterceptor(
        dio: dio,
        refreshClient: refresh,
        storage: storage,
        onExpired: () => fail('Unexpected logout'),
        proactive: false);
    dio.interceptors.add(interceptor);
    await dio.get('/ventas');
    interceptor.dispose();
    dio.close();
  });
  test('multipart photo is replayed after access token renewal', () async {
    final storage = SessionStorage(persistent: false);
    await storage.write(key: 'access_token', value: 'old');
    await storage.write(key: 'refresh_token', value: 'refresh');
    final dio = Dio(BaseOptions(baseUrl: 'http://test.invalid/api/v1'));
    final refresh = Dio(BaseOptions(baseUrl: dio.options.baseUrl));
    refresh.httpClientAdapter = _Adapter((_) => jsonBody({
          'data': {'accessToken': token(900), 'refreshToken': 'new'}
        }));
    var requests = 0;
    dio.httpClientAdapter = _Adapter((r) {
      requests++;
      return r.headers['Authorization'] == 'Bearer old'
          ? jsonBody({
              'error': {'code': 'TOKEN_INVALIDO'}
            }, 401)
          : jsonBody({'ok': true});
    });
    final interceptor = SessionInterceptor(
        dio: dio,
        refreshClient: refresh,
        storage: storage,
        onExpired: () => fail('Unexpected logout'),
        proactive: false);
    dio.interceptors.add(interceptor);
    await dio.post('/productos/id/imagen',
        data: FormData.fromMap({
          'imagen': MultipartFile.fromBytes([1, 2, 3], filename: 'x.jpg')
        }));
    expect(requests, 2);
    interceptor.dispose();
    dio.close();
  });
  for (final status in [503, 401]) {
    test('refresh $status ${status == 503 ? 'preserves' : 'ends'} session',
        () async {
      final storage = SessionStorage(persistent: false);
      await storage.write(key: 'access_token', value: token(-30));
      await storage.write(key: 'refresh_token', value: 'refresh');
      var ended = 0;
      final dio = Dio(BaseOptions(baseUrl: 'http://test.invalid/api/v1'));
      final refresh = Dio(BaseOptions(baseUrl: dio.options.baseUrl));
      refresh.httpClientAdapter = _Adapter((r) => jsonBody({
            'error': {'code': 'TOKEN_INVALIDO'}
          }, status));
      final interceptor = SessionInterceptor(
          dio: dio,
          refreshClient: refresh,
          storage: storage,
          onExpired: () => ended++,
          proactive: false);
      dio.interceptors.add(interceptor);
      await expectLater(dio.get('/ventas'), throwsA(isA<DioException>()));
      expect(ended, status == 401 ? 1 : 0);
      expect(await storage.read(key: 'refresh_token'),
          status == 401 ? null : 'refresh');
      interceptor.dispose();
      dio.close();
    });
  }
}
