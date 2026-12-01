import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

Future<DateTimeRange?> showCompactDateRangePicker(
        BuildContext context, DateTimeRange range, {DateTime? currentDate}) =>
    showDialog<DateTimeRange>(
        context: context,
        builder: (context) {
          final size = MediaQuery.sizeOf(context);
          return Center(
              child: SizedBox(
                  width: math.min(480, size.width - 24),
                  height: math.min(560, size.height - 32),
                  child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Localizations.override(
                        context: context,
                        locale: const Locale('es', 'BO'),
                        delegates: GlobalMaterialLocalizations.delegates,
                        child: DateRangePickerDialog(
                            firstDate: DateTime(2020),
                            lastDate: currentDate ?? DateTime.now(),
                            currentDate: currentDate,
                            initialDateRange: range,
                            // Solo calendario: se elige día, mes y año sin escribir.
                            initialEntryMode: DatePickerEntryMode.calendarOnly,
                            helpText: 'Selecciona el período',
                            saveText: 'Aplicar',
                            cancelText: 'Cancelar'),
                      ))));
        });

String displayDate(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  return d == null
      ? 'Sin fecha'
      : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

class ExpiryDateField extends StatelessWidget {
  const ExpiryDateField(
      {super.key, required this.value, required this.onChanged});
  final String? value;
  final ValueChanged<String?> onChanged;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child: OutlinedButton.icon(
                icon: const Icon(Icons.event_outlined),
                label: Text(value == null
                    ? 'Fecha de vencimiento'
                    : displayDate(value)),
                onPressed: () async {
                  final picked = await showDatePicker(
                      context: context,
                      initialDate:
                          DateTime.tryParse(value ?? '') ?? DateTime.now(),
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      helpText: 'Vencimiento del lote',
                      initialEntryMode: DatePickerEntryMode.calendarOnly,
                      cancelText: 'Cancelar',
                      confirmText: 'Aceptar',
                      builder: (context, child) => Localizations.override(
                          context: context,
                          locale: const Locale('es', 'BO'),
                          delegates: GlobalMaterialLocalizations.delegates,
                          child: child!));
                  if (picked != null) {
                    onChanged(
                        '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}');
                  }
                })),
        if (value != null)
          IconButton(
              tooltip: 'Quitar fecha',
              onPressed: () => onChanged(null),
              icon: const Icon(Icons.close_rounded)),
      ]);
}
