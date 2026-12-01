import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/session_storage.dart';
import 'package:dio/dio.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/constants/api_constants.dart';
import '../models/auth_state.dart';
import '../models/usuario_model.dart';

final _storage = sessionStorage;

class BranchChoice extends Notifier<String?> {
  @override
  String? build() => null;
  void select(String? id) => state = id;
}

final branchChoiceProvider =
    NotifierProvider<BranchChoice, String?>(BranchChoice.new);
final sessionScopeProvider = Provider<String?>((ref) {
  final auth = ref.watch(authProvider);
  return auth is AuthAuthenticated
      ? '${auth.user.id}:${auth.user.sucursalId}:${auth.user.rol}'
      : null;
});

final branchesProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(sessionScopeProvider);
  final response = await ref.watch(dioProvider).get('/auth/sucursales');
  return List<Map<String, dynamic>>.from(response.data['data'] as List);
});

class AuthNotifier extends Notifier<AuthState> {
  Map<String, dynamic>? _pendingSession;
  int _operation = 0;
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
    final operation = _operation;
    try {
      final token = await _storage.read(key: 'access_token');
      if (token != null) {
        final resp = await _dio.get(ApiConstants.me);
        if (!ref.mounted || operation != _operation) return;
        final user =
            UsuarioModel.fromJson(resp.data['data'] as Map<String, dynamic>);
        if (user.sucursalId != null) {
          _dio.options.headers['X-Sucursal-Id'] = user.sucursalId;
        }
        state = AuthState.authenticated(
            user: user,
            token: await _storage.read(key: 'access_token') ?? token);
      } else {
        if (!ref.mounted || operation != _operation) return;
        state = const AuthState.unauthenticated();
      }
    } catch (_) {
      if (!ref.mounted || operation != _operation) return;
      // El interceptor elimina tokens únicamente si la renovación fue rechazada.
      final token = await _storage.read(key: 'access_token');
      state = AuthState.error(token == null
          ? 'Su sesión expiró, inicie sesión nuevamente'
          : 'No se pudo conectar al servidor. Tu sesión se conserva; intenta nuevamente cuando vuelva la conexión.');
    }
  }

  Future<void> login(String username, String password,
      {String? sucursalId}) async {
    ++_operation;
    // A new login must not reuse refresh timers or requests from the old session.
    ref.invalidate(dioProvider);
    state = const AuthState.loading();
    try {
      final resp = await _dio.post(ApiConstants.login, data: {
        'username': username,
        'password': password,
        if (sucursalId != null) 'sucursalId': sucursalId,
      });
      final data = resp.data['data'] as Map<String, dynamic>;
      if (data['mfaRequired'] == true) {
        state = AuthMfaRequired(
            challengeToken: data['challengeToken'] as String,
            otpauthUri: data['otpauthUri'] as String?);
      } else {
        await _acceptSession(data);
      }
    } on DioException catch (e) {
      final msg = e.response?.data?['error']?['message'] as String? ??
          'Error al iniciar sesión';
      state = AuthState.error(msg);
    } catch (_) {
      state = AuthState.error(
          'No se pudo completar el acceso. Intenta nuevamente.');
    }
  }

  Future<void> _acceptSession(Map<String, dynamic> data,
      {bool allowChoice = true}) async {
    final user = UsuarioModel.fromJson(data['usuario'] as Map<String, dynamic>);
    if (user.sucursalId != null) {
      _dio.options.headers['X-Sucursal-Id'] = user.sucursalId;
    }
    await _storage.write(
        key: 'access_token', value: data['accessToken'] as String);
    await _storage.write(
        key: 'refresh_token', value: data['refreshToken'] as String);
    ref.read(branchChoiceProvider.notifier).select(null);
    state = AuthState.authenticated(
        user: user, token: data['accessToken'] as String);
  }

  Future<void> selectLoginBranch(String id) async {
    final current = state;
    if (current is! AuthBranchRequired ||
        current.busy ||
        !current.branches.any((b) => b['id'] == id)) {
      return;
    }
    state = AuthBranchRequired(
        user: current.user,
        token: current.token,
        branches: current.branches,
        busy: true);
    try {
      if (id == current.user.sucursalId) {
        state =
            AuthState.authenticated(user: current.user, token: current.token);
      } else {
        final response =
            await _dio.post('/auth/sucursal', data: {'sucursalId': id});
        await _acceptSession(Map<String, dynamic>.from(response.data['data']),
            allowChoice: false);
      }
    } catch (e) {
      state = AuthBranchRequired(
          user: current.user,
          token: current.token,
          branches: current.branches,
          error: e is DioException
              ? e.response?.data?['error']?['message'] as String? ??
                  'No se pudo abrir la sucursal.'
              : 'No se pudo abrir la sucursal.');
    }
  }

  Future<void> reloadUser() async {
    final current = state;
    if (current is! AuthAuthenticated) return;
    final response = await _dio.get(ApiConstants.me);
    if (state == current) {
      state = AuthState.authenticated(
          user: UsuarioModel.fromJson(
              Map<String, dynamic>.from(response.data['data'])),
          token: current.token);
    }
  }

  Future<void> verifyMfa(String code) async {
    final current = state;
    if (current is! AuthMfaRequired || current.busy) return;
    state = AuthMfaRequired(
        challengeToken: current.challengeToken,
        otpauthUri: current.otpauthUri,
        busy: true);
    try {
      final response = await _dio.post('/auth/mfa/verify',
          data: {'challengeToken': current.challengeToken, 'code': code});
      final data = response.data['data'] as Map<String, dynamic>;
      if (data['recoveryCodes'] is List) {
        _pendingSession = data;
        state =
            AuthRecoveryCodes(List<String>.from(data['recoveryCodes'] as List));
      } else {
        try {
          await _acceptSession(data);
        } catch (_) {
          state = AuthState.error(
              'El código fue aceptado, pero no se pudo guardar la sesión. Vuelve a iniciar sesión.');
        }
      }
    } catch (e) {
      final message = e is DioException
          ? e.response?.data?['error']?['message'] as String?
          : null;
      final code = e is DioException
          ? e.response?.data?['error']?['code'] as String?
          : null;
      if (['MFA_DESAFIO_VENCIDO', 'ACCESO_BLOQUEADO'].contains(code)) {
        state = AuthState.error(message ?? 'Vuelve a iniciar sesión.');
        return;
      }
      state = AuthMfaRequired(
          challengeToken: current.challengeToken,
          otpauthUri: current.otpauthUri,
          error:
              message ?? 'No se pudo validar el código. Intenta nuevamente.');
    }
  }

  void cancelMfa() {
    _pendingSession = null;
    state = const AuthState.unauthenticated();
  }

  Future<void> confirmRecoverySaved() async {
    final pending = _pendingSession;
    if (pending == null) return;
    try {
      await _acceptSession(pending);
      _pendingSession = null;
    } catch (_) {
      state = AuthState.error(
          'No se pudo guardar la sesión. Inicia sesión nuevamente.');
    }
  }

  Future<void> logout() async {
    ++_operation;
    _pendingSession = null;
    ref.read(branchChoiceProvider.notifier).select(null);
    try {
      await _dio.post(ApiConstants.logout);
    } catch (_) {}
    await _storage.deleteAll();
    _dio.options.headers.remove('X-Sucursal-Id');
    ref.invalidate(dioProvider);
    state = const AuthState.unauthenticated();
  }

  Future<void> prepareBranchLogin(String branchId) async {
    final current = state;
    if (current is! AuthAuthenticated ||
        !current.user.isAdmin ||
        current.user.sucursalId == branchId) {
      return;
    }
    await logout();
    ref.read(branchChoiceProvider.notifier).select(branchId);
  }
}

final authProvider =
    NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);
