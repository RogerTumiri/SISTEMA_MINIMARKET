import 'package:flutter/foundation.dart';

class ApiConstants {
  ApiConstants._();

  // En web se usa el mismo origen: funciona con HTTPS y desde el teléfono.
  static const String _configuredUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );
  static String? runtimeUrl;
  static String get baseUrl => !kIsWeb && runtimeUrl != null ? runtimeUrl! : _configuredUrl.isNotEmpty
      ? _configuredUrl
      : kIsWeb
          ? '${Uri.base.origin}/api/v1'
          : 'http://localhost:3001/api/v1';

  // Auth
  static const String login = '/auth/login';
  static const String logout = '/auth/logout';
  static const String refresh = '/auth/refresh';
  static const String me = '/auth/me';
  static const String forgotPassword = '/auth/forgot-password';
  static const String resetPassword = '/auth/reset-password';
  static const String changePassword = '/auth/change-password';

  // Recursos
  static const String productos = '/productos';
  static const String categorias = '/categorias';
  static const String proveedores = '/proveedores';
  static const String ventas = '/ventas';
  static const String cajas = '/cajas';
  static const String compras = '/compras';
  static const String inventario = '/inventario';
  static const String reportes = '/reportes';
  static const String usuarios = '/usuarios';
  static const String configuracion = '/configuracion';
  static const String unidades = '/unidades-medida';
}
