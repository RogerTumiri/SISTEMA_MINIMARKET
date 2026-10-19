import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/storage/session_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('local HTTP keeps tokens in this tab only and clears them on logout',
      () async {
    const secure = FlutterSecureStorage();
    await secure.write(key: 'access_token', value: 'secure-session');
    final local = SessionStorage(persistent: false);
    await local.write(key: 'access_token', value: 'local-session');
    await local.write(key: 'refresh_token', value: 'local-refresh');
    expect(await local.read(key: 'access_token'), 'local-session');
    expect(await secure.read(key: 'access_token'), 'secure-session');
    expect(await secure.read(key: 'refresh_token'), isNull);
    // Another tab or page reload starts without the in-memory session.
    expect(await SessionStorage(persistent: false).read(key: 'access_token'),
        isNull);
    await local.delete(key: 'refresh_token');
    expect(await local.read(key: 'refresh_token'), isNull);
    await local.deleteAll();
    expect(await local.read(key: 'access_token'), isNull);
    expect(await secure.read(key: 'access_token'), 'secure-session');
  });

  test('HTTPS/native sessions continue using the secure storage implementation',
      () async {
    final first = SessionStorage(persistent: true);
    await first.write(key: 'access_token', value: 'secure-session');
    final next = SessionStorage(persistent: true);
    expect(await next.read(key: 'access_token'), 'secure-session');
    await next.deleteAll();
    expect(await first.read(key: 'access_token'), isNull);
  });
}
