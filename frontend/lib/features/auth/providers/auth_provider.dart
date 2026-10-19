import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/session_storage.dart';
import 'package:dio/dio.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/constants/api_constants.dart';
import '../models/auth_state.dart';
import '../models/usuario_model.dart';

final _storage = sessionStorage;

class AuthNotifier extends Notifier<AuthState> {
  Map<String, dynamic>? _pendingSession;
  @override
  AuthState build() {
    ref.listen(sessionExpiryProvider, (_, next) {
      _pendingSession = null;
      state = AuthState.error('Su sesión expiró, inicie sesión nuevamente');
    });
    Future.microtask(_initFromStorage);
    return const AuthState.initial();
  }

  Dio get _dio => ref.read(dioProvider);

  Future<void> _initFromStorage() async {
    try {
      final token = await _storage.read(key: 'access_token');
      if (token != null) {
        final resp = await _dio.get(ApiConstants.me);
        final user = UsuarioModel.fromJson(resp.data['data'] as Map<String, dynamic>);
        state = AuthState.authenticated(user: user, token: await _storage.read(key: 'access_token') ?? token);
      } else {
        state = const AuthState.unauthenticated();
      }
    } catch (_) {
      // El interceptor elimina tokens únicamente si la renovación fue rechazada.
      final token = await _storage.read(key: 'access_token');
      state = AuthState.error(token == null
        ? 'Su sesión expiró, inicie sesión nuevamente'
        : 'No se pudo conectar al servidor. Tu sesión se conserva; intenta nuevamente cuando vuelva la conexión.');
    }
  }

  Future<void> login(String username, String password) async {
    state = const AuthState.loading();
    try {
      final resp = await _dio.post(ApiConstants.login, data: {
        'username': username,
        'password': password,
      });
      final data = resp.data['data'] as Map<String, dynamic>;
      if (data['mfaRequired'] == true) {
        state = AuthMfaRequired(challengeToken: data['challengeToken'] as String, otpauthUri: data['otpauthUri'] as String?);
      } else {
        await _acceptSession(data);
      }
    } on DioException catch (e) {
      final msg = e.response?.data?['error']?['message'] as String? ?? 'Error al iniciar sesión';
      state = AuthState.error(msg);
    } catch (_) {
      state = AuthState.error('No se pudo completar el acceso. Intenta nuevamente.');
    }
  }

  Future<void> _acceptSession(Map<String, dynamic> data) async {
    final user = UsuarioModel.fromJson(data['usuario'] as Map<String, dynamic>);
    await _storage.write(key: 'access_token', value: data['accessToken'] as String);
    await _storage.write(key: 'refresh_token', value: data['refreshToken'] as String);
    state = AuthState.authenticated(user: user, token: data['accessToken'] as String);
  }

  Future<void> verifyMfa(String code) async {
    final current = state;
    if (current is! AuthMfaRequired || current.busy) return;
    state = AuthMfaRequired(challengeToken: current.challengeToken, otpauthUri: current.otpauthUri, busy: true);
    try {
      final response = await _dio.post('/auth/mfa/verify', data: {'challengeToken': current.challengeToken, 'code': code});
      final data = response.data['data'] as Map<String, dynamic>;
      if (data['recoveryCodes'] is List) {
        _pendingSession = data;
        state = AuthRecoveryCodes(List<String>.from(data['recoveryCodes'] as List));
      } else {
        try {
          await _acceptSession(data);
        } catch (_) {
          state = AuthState.error('El código fue aceptado, pero no se pudo guardar la sesión. Vuelve a iniciar sesión.');
        }
      }
    } catch (e) {
      final message = e is DioException ? e.response?.data?['error']?['message'] as String? : null;
      final code = e is DioException ? e.response?.data?['error']?['code'] as String? : null;
      if (['MFA_DESAFIO_VENCIDO', 'ACCESO_BLOQUEADO'].contains(code)) {
        state = AuthState.error(message ?? 'Vuelve a iniciar sesión.');
        return;
      }
      state = AuthMfaRequired(challengeToken: current.challengeToken, otpauthUri: current.otpauthUri,
        error: message ?? 'No se pudo validar el código. Intenta nuevamente.');
    }
  }

  void cancelMfa() { _pendingSession = null; state = const AuthState.unauthenticated(); }

  Future<void> confirmRecoverySaved() async {
    final pending = _pendingSession;
    if (pending == null) return;
    try {
      await _acceptSession(pending);
      _pendingSession = null;
    } catch (_) {
      state = AuthState.error('No se pudo guardar la sesión. Inicia sesión nuevamente.');
    }
  }

  Future<void> logout() async {
    try { await _dio.post(ApiConstants.logout); } catch (_) {}
    await _storage.deleteAll();
    state = const AuthState.unauthenticated();
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);
