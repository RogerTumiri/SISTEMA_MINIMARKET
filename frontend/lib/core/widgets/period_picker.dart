import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../theme/app_theme.dart';

const _monthNames = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'
];
const _monthShort = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];

enum PeriodKind { dia, mes, anio, rango }

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _min(DateTime a, DateTime b) => a.isBefore(b) ? a : b;
int _daysIn(int year, int month) => DateTime(year, month + 1, 0).day;
String _dmy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Período completo de un mes o año, recortado a hoy cuando está en curso.
DateTimeRange monthRange(int year, int month, DateTime today) =>
    DateTimeRange(start: DateTime(year, month, 1), end: _min(DateTime(year, month, _daysIn(year, month)), _day(today)));
DateTimeRange yearRange(int year, DateTime today) =>
    DateTimeRange(start: DateTime(year, 1, 1), end: _min(DateTime(year, 12, 31), _day(today)));

/// Reconoce si el rango es un día, un mes o un año completos (o en curso).
PeriodKind periodKindOf(DateTimeRange r, DateTime today) {
  final s = _day(r.start), e = _day(r.end), t = _day(today);
  if (s == e) return PeriodKind.dia;
  final monthEnd = DateTime(s.year, s.month, _daysIn(s.year, s.month));
  if (s.day == 1 && (e == monthEnd || (e == t && s.year == t.year && s.month == t.month))) return PeriodKind.mes;
  if (s.month == 1 && s.day == 1 && (e == DateTime(s.year, 12, 31) || (e == t && s.year == t.year))) return PeriodKind.anio;
  return PeriodKind.rango;
}

/// Nombre legible del período: «18/11/2026», «noviembre de 2026», «Año 2025».
String periodLabel(DateTimeRange r, {DateTime? today}) {
  final t = today ?? DateTime.now();
  switch (periodKindOf(r, t)) {
    case PeriodKind.dia:
      return _dmy(r.start);
    case PeriodKind.mes:
      return '${_monthNames[r.start.month - 1]} de ${r.start.year}';
    case PeriodKind.anio:
      return 'Año ${r.start.year}';
    case PeriodKind.rango:
      return '${_dmy(r.start)} — ${_dmy(r.end)}';
  }
}

/// Selector de período: un día, un mes, un año o un rango libre.
Future<DateTimeRange?> showPeriodPicker(BuildContext context, DateTimeRange current,
        {DateTime? today, DateTime? firstDate}) =>
    showDialog<DateTimeRange>(
        context: context,
        builder: (context) => Localizations.override(
            context: context,
            locale: const Locale('es', 'BO'),
            delegates: GlobalMaterialLocalizations.delegates,
            child: _PeriodDialog(
                current: current, today: _day(today ?? DateTime.now()), first: _day(firstDate ?? DateTime(2020)))));

class _PeriodDialog extends StatefulWidget {
  const _PeriodDialog({required this.current, required this.today, required this.first});
  final DateTimeRange current;
  final DateTime today, first;
  @override
  State<_PeriodDialog> createState() => _PeriodDialogState();
}

class _PeriodDialogState extends State<_PeriodDialog> {
  late PeriodKind _kind = periodKindOf(widget.current, widget.today);
  late DateTime _dayValue = _min(_day(widget.current.end), widget.today);
  late int _monthYear = widget.current.start.year;
  late int _month = widget.current.start.month;
  late int _year = widget.current.start.year;
  late DateTime _from = _day(widget.current.start), _to = _min(_day(widget.current.end), widget.today);

  DateTimeRange get _result => switch (_kind) {
        PeriodKind.dia => DateTimeRange(start: _dayValue, end: _dayValue),
        PeriodKind.mes => monthRange(_monthYear, _month, widget.today),
        PeriodKind.anio => yearRange(_year, widget.today),
        PeriodKind.rango => DateTimeRange(start: _from, end: _to),
      };

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final result = _result;
    return Dialog(
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 440, maxHeight: math.min(640, size.height - 32)),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(22, 20, 12, 4),
                  child: Row(children: [
                    const Expanded(
                        child: Text('Elegir período', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                    IconButton(
                        tooltip: 'Cerrar', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                  ])),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                  child: SegmentedButton<PeriodKind>(
                      key: const Key('period-kind'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: PeriodKind.dia, label: Text('Día'), icon: Icon(Icons.today_outlined)),
                        ButtonSegment(value: PeriodKind.mes, label: Text('Mes'), icon: Icon(Icons.calendar_view_month)),
                        ButtonSegment(value: PeriodKind.anio, label: Text('Año'), icon: Icon(Icons.calendar_today_outlined)),
                        ButtonSegment(value: PeriodKind.rango, label: Text('Rango'), icon: Icon(Icons.date_range_outlined)),
                      ],
                      selected: {_kind},
                      onSelectionChanged: (v) => setState(() => _kind = v.first))),
              Flexible(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                      child: AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                          child: KeyedSubtree(key: ValueKey(_kind), child: _body(context))))),
              Container(
                  margin: const EdgeInsets.fromLTRB(18, 4, 18, 0),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: context.colors.primary50, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Icon(Icons.event_available_outlined, size: 18, color: context.colors.primaryInk),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(
                            '${periodLabel(result, today: widget.today)}'
                            '${periodKindOf(result, widget.today) == PeriodKind.rango || periodKindOf(result, widget.today) == PeriodKind.dia ? '' : '  ·  ${_dmy(result.start)} al ${_dmy(result.end)}'}',
                            key: const Key('period-preview'),
                            style: TextStyle(fontWeight: FontWeight.w600, color: context.colors.primaryInk))),
                  ])),
              Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
                    const SizedBox(width: 8),
                    FilledButton(
                        key: const Key('period-apply'),
                        onPressed: () => Navigator.pop(context, result),
                        child: const Text('Aplicar')),
                  ])),
            ])));
  }

  Widget _body(BuildContext context) {
    switch (_kind) {
      case PeriodKind.dia:
        return CalendarDatePicker(
            key: const Key('period-day'),
            initialDate: _dayValue,
            firstDate: widget.first,
            lastDate: widget.today,
            onDateChanged: (d) => setState(() => _dayValue = _day(d)));
      case PeriodKind.mes:
        return Column(children: [
          _YearStepper(
              year: _monthYear,
              canBack: _monthYear > widget.first.year,
              canForward: _monthYear < widget.today.year,
              onChanged: (y) => setState(() {
                    _monthYear = y;
                    if (y == widget.today.year && _month > widget.today.month) _month = widget.today.month;
                  })),
          const SizedBox(height: 8),
          _ChoiceGrid(
              keyPrefix: 'period-month',
              count: 12,
              labelOf: (i) => _monthShort[i],
              selected: _month - 1,
              enabled: (i) =>
                  !DateTime(_monthYear, i + 1, 1).isAfter(widget.today) &&
                  !DateTime(_monthYear, i + 1, _daysIn(_monthYear, i + 1)).isBefore(widget.first),
              onTap: (i) => setState(() => _month = i + 1)),
        ]);
      case PeriodKind.anio:
        final years = [for (var y = widget.today.year; y >= widget.first.year; y--) y];
        return _ChoiceGrid(
            keyPrefix: 'period-year',
            count: years.length,
            labelOf: (i) => '${years[i]}',
            selected: years.indexOf(_year),
            enabled: (_) => true,
            onTap: (i) => setState(() => _year = years[i]));
      case PeriodKind.rango:
        Future<void> pick(bool from) async {
          final picked = await showDatePicker(
              context: context,
              initialDate: from ? _from : _to,
              firstDate: from ? widget.first : _from,
              lastDate: from ? _to : widget.today,
              initialEntryMode: DatePickerEntryMode.calendarOnly,
              helpText: from ? 'Desde' : 'Hasta',
              cancelText: 'Cancelar',
              confirmText: 'Aceptar');
          if (picked == null) return;
          setState(() {
            if (from) {
              _from = _day(picked);
            } else {
              _to = _day(picked);
            }
          });
        }
        return Column(children: [
          for (final from in [true, false])
            Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: OutlinedButton.icon(
                    key: Key(from ? 'period-from' : 'period-to'),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52), alignment: Alignment.centerLeft),
                    onPressed: () => pick(from),
                    icon: const Icon(Icons.event_outlined),
                    label: Text('${from ? 'Desde' : 'Hasta'}:  ${_dmy(from ? _from : _to)}'))),
          Text('En cada fecha puedes tocar el año para cambiarlo.',
              style: TextStyle(fontSize: 12, color: context.colors.textSecondary)),
        ]);
    }
  }
}

class _YearStepper extends StatelessWidget {
  const _YearStepper({required this.year, required this.canBack, required this.canForward, required this.onChanged});
  final int year;
  final bool canBack, canForward;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(
            key: const Key('period-year-back'),
            tooltip: 'Año anterior',
            onPressed: canBack ? () => onChanged(year - 1) : null,
            icon: const Icon(Icons.chevron_left_rounded)),
        SizedBox(
            width: 90,
            child: Text('$year',
                key: const Key('period-month-year'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
        IconButton(
            key: const Key('period-year-forward'),
            tooltip: 'Año siguiente',
            onPressed: canForward ? () => onChanged(year + 1) : null,
            icon: const Icon(Icons.chevron_right_rounded)),
      ]);
}

class _ChoiceGrid extends StatelessWidget {
  const _ChoiceGrid(
      {required this.keyPrefix,
      required this.count,
      required this.labelOf,
      required this.selected,
      required this.enabled,
      required this.onTap});
  final String keyPrefix;
  final int count, selected;
  final String Function(int) labelOf;
  final bool Function(int) enabled;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const columns = 3, gap = 10.0;
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (var i = 0; i < count; i++)
            SizedBox(
                width: width,
                height: 48,
                child: _choice(context, i)),
        ]);
      });

  Widget _choice(BuildContext context, int i) {
    final active = i == selected, on = enabled(i);
    return Material(
        key: Key('$keyPrefix-${labelOf(i)}'),
        color: active ? AppColors.primary : context.colors.inset,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: on ? () => onTap(i) : null,
            child: Center(
                child: Text(labelOf(i),
                    style: TextStyle(
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: active
                            ? Colors.white
                            : on
                                ? context.colors.textPrimary
                                : context.colors.textHint.withValues(alpha: .45))))));
  }
}
