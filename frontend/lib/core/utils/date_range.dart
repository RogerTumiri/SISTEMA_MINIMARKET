/// Intervalo de días locales completo, con zona horaria explícita para la API.
String startOfDayUtc(DateTime date) =>
    DateTime(date.year, date.month, date.day).toUtc().toIso8601String();

String endOfDayUtc(DateTime date) => DateTime(date.year, date.month, date.day + 1)
    .subtract(const Duration(microseconds: 1)).toUtc().toIso8601String();
