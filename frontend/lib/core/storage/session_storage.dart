import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../platform/secure_context_stub.dart'
    if (dart.library.js_interop) '../platform/secure_context_web.dart'
    as platform;

/// HTTP en la red local no dispone de Web Crypto. Conserva la sesión solamente
/// en memoria; nunca guarda tokens sin cifrar en localStorage/sessionStorage.
class SessionStorage {
  SessionStorage({bool? persistent, FlutterSecureStorage? secureStorage})
      : persistent = persistent ?? platform.canPersistSession,
        _secure = secureStorage ?? const FlutterSecureStorage();

  final bool persistent;
  final FlutterSecureStorage _secure;
  final Map<String, String> _memory = {};

  Future<String?> read({required String key}) async =>
      persistent ? await _secure.read(key: key) : _memory[key];

  Future<void> write({required String key, required String value}) async {
    if (persistent) {
      await _secure.write(key: key, value: value);
    } else {
      _memory[key] = value;
    }
  }

  Future<void> delete({required String key}) async {
    if (persistent) {
      await _secure.delete(key: key);
    } else {
      _memory.remove(key);
    }
  }

  Future<void> deleteAll() async {
    _memory.clear();
    if (persistent) await _secure.deleteAll();
  }
}

final sessionStorage = SessionStorage();
