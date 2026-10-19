import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../storage/session_storage.dart';
import '../../core/constants/api_constants.dart';
import 'business_revision.dart';

final _storage = sessionStorage;

class SessionExpiryNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void expire() => state++;
}
final sessionExpiryProvider = NotifierProvider<SessionExpiryNotifier, int>(SessionExpiryNotifier.new);

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(
    baseUrl: ApiConstants.baseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 30),
    headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
  ));
  Future<String?>? refreshInFlight;
  Future<String?> refresh() async {
    final token = await _storage.read(key: 'refresh_token');
    if (token == null) return null;
    final client = Dio(BaseOptions(baseUrl: ApiConstants.baseUrl,
      connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 15)));
    try {
      final response = await client.post('/auth/refresh', data: {'refreshToken': token});
      final data = response.data['data'] as Map<String, dynamic>;
      await _storage.write(key: 'access_token', value: data['accessToken'] as String);
      await _storage.write(key: 'refresh_token', value: data['refreshToken'] as String);
      return data['accessToken'] as String;
    } finally { client.close(); }
  }
  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) async {
      final target = options.uri;
      final base = Uri.parse(ApiConstants.baseUrl);
      // Never send the login token to an unrelated service or absolute URL.
      if (target.origin == base.origin && !options.path.startsWith('/auth/login') && !options.path.startsWith('/auth/mfa')) {
        final token = await _storage.read(key: 'access_token');
        if (token != null) options.headers['Authorization'] = 'Bearer $token';
      }
      handler.next(options);
    },
    onResponse: (response, handler) {
      final request = response.requestOptions;
      if (['POST', 'PUT', 'PATCH', 'DELETE'].contains(request.method) &&
          request.uri.origin == Uri.parse(ApiConstants.baseUrl).origin &&
          RegExp(r'/api/v1/(productos|inventario|ventas|compras|cajas|configuracion)(/|$)').hasMatch(request.uri.path) &&
          (response.statusCode ?? 500) < 300) {
        ref.read(businessRevisionProvider.notifier).changed();
      }
      handler.next(response);
    },
    onError: (error, handler) async {
      final options = error.requestOptions;
      final isAuth = options.uri.path.contains('/auth/');
      final sameOrigin = options.uri.origin == Uri.parse(ApiConstants.baseUrl).origin;
      final responseData = error.response?.data;
      final details = responseData is Map ? responseData['error'] : null;
      final errorCode = details is Map ? details['code'] : null;
      final sessionError = ['TOKEN_INVALIDO', 'TOKEN_EXPIRADO', 'TOKEN_REVOCADO', 'TOKEN_REQUERIDO'].contains(errorCode);
      if (error.response?.statusCode == 401 && sessionError && !isAuth && sameOrigin && options.extra['retried'] != true) {
        try {
          final pending = refreshInFlight ??= refresh();
          String? token;
          try { token = await pending; } finally { if (identical(refreshInFlight, pending)) refreshInFlight = null; }
          if (token != null) {
            options.extra['retried'] = true;
            options.headers['Authorization'] = 'Bearer $token';
            return handler.resolve(await dio.fetch(options));
          }
        } catch (_) {
          await _storage.delete(key: 'access_token');
          await _storage.delete(key: 'refresh_token');
          ref.read(sessionExpiryProvider.notifier).expire();
        }
      }
      handler.next(error);
    },
  ));
  ref.onDispose(() => dio.close());
  return dio;
});
