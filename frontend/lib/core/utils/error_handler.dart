import 'package:dio/dio.dart';

/// Traduce errores de backend/sistema a mensajes amigables para el usuario.
String friendlyError(dynamic error) {
  if (error is DioException) {
    // Sin conexión al servidor
    if (error.type == DioExceptionType.connectionTimeout) {
      return 'El servidor tardó en responder. Comprueba la conexión (Wi-Fi o Tailscale) y vuelve a intentar.';
    }
    if (error.type == DioExceptionType.connectionError) {
      return 'No se pudo conectar al servidor. Verifique su conexión a internet.';
    }
    if (error.type == DioExceptionType.receiveTimeout) {
      return 'El servidor tardó demasiado en responder. Intente de nuevo.';
    }

    final data = error.response?.data;
    final statusCode = error.response?.statusCode ?? 0;

    // Extraer mensaje del backend
    String? backendMsg;
    if (data is Map) {
      backendMsg = data['error']?['message']?.toString()
          ?? data['message']?.toString();
    }

    // Traducir mensajes comunes del backend
    if (backendMsg != null) {
      return _translateBackendMessage(backendMsg);
    }

    // Mensajes genéricos por código HTTP
    switch (statusCode) {
      case 400: return 'Los datos enviados no son válidos. Revise el formulario.';
      case 401: return 'Su sesión ha expirado. Inicie sesión nuevamente.';
      case 403: return 'No tiene permisos para realizar esta acción.';
      case 404: return 'El recurso solicitado no fue encontrado.';
      case 409: return 'Ya existe un registro con esos datos.';
      case 422: return 'Los datos enviados tienen errores de validación.';
      case 500: return 'Error interno del servidor. Intente más tarde.';
      default: return 'Ocurrió un error inesperado (código $statusCode).';
    }
  }

  final msg = error.toString();
  if (msg.contains('SocketException') || msg.contains('Connection refused')) {
    return 'No se pudo conectar al servidor. Verifique que esté en ejecución.';
  }
  if (msg.contains('FormatException')) {
    return 'Error al procesar la respuesta del servidor.';
  }
  return 'Ocurrió un error inesperado. Intente de nuevo.';
}

/// Traduce mensajes específicos del backend Joi/Express a español amigable.
String _translateBackendMessage(String msg) {
  final lower = msg.toLowerCase();

  // Joi validation messages
  if (lower.contains('"password" length must be at least')) {
    return 'La contraseña debe tener al menos 8 caracteres.';
  }
  if (lower.contains('"password"') && lower.contains('required')) {
    return 'La contraseña es obligatoria.';
  }
  if (lower.contains('"email"') && lower.contains('valid email')) {
    return 'Ingrese un correo electrónico válido.';
  }
  if (lower.contains('"email"') && lower.contains('required')) {
    return 'El correo electrónico es obligatorio.';
  }
  if (lower.contains('"username"') && lower.contains('at least')) {
    return 'El nombre de usuario debe tener al menos 3 caracteres.';
  }
  if (lower.contains('"username"') && lower.contains('required')) {
    return 'El nombre de usuario es obligatorio.';
  }
  if (lower.contains('"nombre_completo"') && lower.contains('required')) {
    return 'El nombre completo es obligatorio.';
  }
  if (lower.contains('"rol"') && lower.contains('must be')) {
    return 'Seleccione un rol válido (Administrador o Vendedor).';
  }
  if (lower.contains('"monto_apertura"') && lower.contains('required')) {
    return 'Ingrese el monto de apertura de caja.';
  }
  if (lower.contains('"monto_cierre"') && lower.contains('required')) {
    return 'Ingrese el monto de cierre de caja.';
  }
  if (lower.contains('"producto_id"') && lower.contains('required')) {
    return 'Seleccione un producto.';
  }
  if (lower.contains('"cantidad"') && lower.contains('positive')) {
    return 'La cantidad debe ser mayor a 0.';
  }
  if (lower.contains('"motivo"') && lower.contains('required')) {
    return 'Ingrese el motivo del ajuste.';
  }

  // Custom backend errors
  if (lower.contains('ya tienes una caja abierta')) {
    return 'Ya tiene una caja abierta. Ciérrela antes de abrir otra.';
  }
  if (lower.contains('no tienes una caja abierta')) {
    return 'No tiene una caja abierta actualmente.';
  }
  if (lower.contains('debe abrir la caja')) {
    return 'Debe abrir la caja antes de registrar ventas.';
  }
  if (lower.contains('stock insuficiente')) {
    return msg; // Keep original, it has product name
  }
  if (lower.contains('producto') && lower.contains('no encontrado')) {
    return 'El producto seleccionado no fue encontrado.';
  }
  if (lower.contains('duplicate key') || lower.contains('unique constraint') || lower.contains('already exists')) {
    if (lower.contains('email')) return 'Ya existe un usuario con ese correo electrónico.';
    if (lower.contains('username')) return 'Ya existe un usuario con ese nombre de usuario.';
    return 'Ya existe un registro con esos datos.';
  }
  if (lower.contains('venta ya está anulada')) {
    return 'Esta venta ya fue anulada anteriormente.';
  }

  // If we can't translate, return the original cleaned up
  return msg;
}
