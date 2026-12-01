import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/network/server_connection.dart';

void main() {
  test('Acepta LAN y Tailscale sin fijar una IP durante compilación', () {
    expect(normalizeServer('http://192.168.1.5:8080/'),'http://192.168.1.5:8080/api/v1');
    expect(normalizeServer('https://negocio.example.ts.net/api/v1'),'https://negocio.example.ts.net/api/v1');
    expect(normalizeServer('http://100.64.1.2:8080'),'http://100.64.1.2:8080/api/v1');
  });
  test('Rechaza credenciales incrustadas, HTTP público y localhost del móvil', () {
    for(final value in ['http://localhost:3001','http://8.8.8.8','https://user:secret@host','https://host/otra','https://host?token=x','http://100.128.1.1']) {
      expect(()=>normalizeServer(value),throwsFormatException,reason:value);
    }
  });
}
