/// Convierte cualquier valor dinámico a double de forma segura.
/// Maneja: null, num, String (de Postgres numeric), y cualquier otro tipo.
double toDouble(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

/// Formatea un double a String con 2 decimales.
String fmtMoney(dynamic v) => toDouble(v).toStringAsFixed(2);

/// PostgreSQL NUMERIC uses three decimals for stock. Keep fractions, hide zeroes.
String fmtQuantity(dynamic v) => toDouble(v).toStringAsFixed(3)
    .replaceFirst(RegExp(r'\.?0+$'), '');

/// Convierte cualquier valor dinámico a int de forma segura.
int toInt(dynamic v) {
  if (v == null) return 0;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}
