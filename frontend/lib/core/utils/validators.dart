/// Validadores de campos de formulario con mensajes amigables.
class Validators {
  Validators._();

  /// Valida que el campo no esté vacío.
  static String? requerido(String? v, [String campo = 'Este campo']) {
    if (v == null || v.trim().isEmpty) return '$campo es obligatorio';
    return null;
  }

  /// Valida nombre (solo letras y espacios, mínimo 3 caracteres).
  static String? nombre(String? v) {
    if (v == null || v.trim().isEmpty) return 'El nombre es obligatorio';
    if (v.trim().length < 3) return 'El nombre debe tener al menos 3 caracteres';
    if (RegExp(r'[0-9]').hasMatch(v)) return 'El nombre no puede contener números';
    if (RegExp(r'[!@#\$%\^&\*\(\)_\+=\[\]{};:"\\|,\.<>\/\?]').hasMatch(v)) {
      return 'El nombre no puede contener caracteres especiales';
    }
    return null;
  }

  /// Valida nombre de usuario (alfanumérico, sin espacios, 3-50 chars).
  static String? username(String? v) {
    if (v == null || v.trim().isEmpty) return 'El usuario es obligatorio';
    if (v.trim().length < 3) return 'El usuario debe tener al menos 3 caracteres';
    if (v.trim().length > 50) return 'El usuario no puede tener más de 50 caracteres';
    if (v.contains(' ')) return 'El usuario no puede contener espacios';
    if (!RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(v.trim())) {
      return 'Solo letras, números, puntos, guiones y guiones bajos';
    }
    return null;
  }

  /// Valida email.
  static String? email(String? v) {
    if (v == null || v.trim().isEmpty) return 'El email es obligatorio';
    if (!RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$').hasMatch(v.trim())) {
      return 'Ingrese un correo electrónico válido';
    }
    return null;
  }

  /// Valida contraseña (mínimo 8 caracteres).
  static String? password(String? v, {bool required = true}) {
    if (required && (v == null || v.isEmpty)) return 'La contraseña es obligatoria';
    if (v != null && v.isNotEmpty) {
      if (v.length < 8) return 'La contraseña debe tener al menos 8 caracteres';
    }
    return null;
  }

  /// Valida número positivo.
  static String? numeroPositivo(String? v, [String campo = 'El valor']) {
    if (v == null || v.trim().isEmpty) return '$campo es obligatorio';
    final n = double.tryParse(v);
    if (n == null) return '$campo debe ser un número válido';
    if (n < 0) return '$campo no puede ser negativo';
    return null;
  }

  /// Valida número mayor a cero.
  static String? cantidadPositiva(String? v, [String campo = 'La cantidad']) {
    if (v == null || v.trim().isEmpty) return '$campo es obligatoria';
    final n = double.tryParse(v);
    if (n == null) return '$campo debe ser un número válido';
    if (n <= 0) return '$campo debe ser mayor a 0';
    return null;
  }

  /// Valida selección de dropdown.
  static String? seleccion(dynamic v, [String campo = 'Seleccione una opción']) {
    if (v == null) return campo;
    return null;
  }

  /// Valida motivo/observación (mínimo caracteres opcionales).
  static String? motivo(String? v, {int min = 3}) {
    if (v == null || v.trim().isEmpty) return 'Ingrese un motivo';
    if (v.trim().length < min) return 'El motivo debe tener al menos $min caracteres';
    return null;
  }
}
