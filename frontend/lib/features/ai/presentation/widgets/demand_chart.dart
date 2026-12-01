import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Ventas por semana: las últimas 4 observadas (historial) y las próximas 4
/// que estima el modelo. La estimación se dibuja rayada y sobre una franja
/// propia para no confundirla con ventas registradas.
class DemandChart extends StatefulWidget {
  const DemandChart({super.key, required this.evaluation});
  final Map<String, dynamic> evaluation;
  @override
  State<DemandChart> createState() => _DemandChartState();
}

const _historyColor = Color(0xFF3B6FF0);
const _forecastColor = Color(0xFFE8A23A);

class _Week {
  _Week(this.from, this.to, this.quantity, this.future);
  final DateTime from, to;
  final int quantity;
  final bool future;
}

class _DemandChartState extends State<DemandChart> {
  int? _selected;
  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
  List<_Week> _weeks() {
    final history = List<Map<String, dynamic>>.from(
        widget.evaluation['historial_diario'] as List? ?? []);
    final future = List<Map<String, dynamic>>.from(
        widget.evaluation['pronostico_diario'] as List? ?? []);
    final weeks = <_Week>[];
    for (final series in [
      history.skip(math.max(0, history.length - 28)).toList(),
      future.take(28).toList()
    ]) {
      for (var i = 0; i < series.length; i += 7) {
        final days = series.skip(i).take(7).toList();
        weeks.add(_Week(
            DateTime.parse('${days.first['fecha']}'),
            DateTime.parse('${days.last['fecha']}'),
            days
                .fold<double>(
                    0, (sum, d) => sum + (d['cantidad'] as num).toDouble())
                .ceil(),
            weeks.length >= (history.length.clamp(0, 28) / 7).ceil()));
      }
    }
    return weeks;
  }

  @override
  Widget build(BuildContext context) {
    final weeks = _weeks();
    if (weeks.isEmpty) return const SizedBox.shrink();
    final index = (_selected ?? weeks.indexWhere((w) => w.future))
        .clamp(0, weeks.length - 1);
    final selected = weeks[index];
    final ink = Theme.of(context).colorScheme.onSurfaceVariant;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final accent = selected.future ? _forecastColor : _historyColor;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 18),
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 8,
          children: [
            Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Ventas por semana',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text('Compara las últimas 4 semanas con las próximas 4.',
                      style: TextStyle(fontSize: 12, color: ink)),
                ]),
            Wrap(spacing: 14, runSpacing: 6, children: [
              _legend('Historial (ventas registradas)', _historyColor, false),
              _legend('Estimación del modelo', _forecastColor, true),
            ]),
          ]),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, box) {
        void select(Offset position) {
          final index = ((position.dx - 38) /
                  math.max(1, box.maxWidth - 44) *
                  weeks.length)
              .floor()
              .clamp(0, weeks.length - 1);
          if (_selected != index) setState(() => _selected = index);
        }

        return Semantics(
            label:
                'Ventas semanales. Toca una barra para consultar su período y cantidad.',
            child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onHover: (event) => select(event.localPosition),
                child: GestureDetector(
                    onTapDown: (event) => select(event.localPosition),
                    child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: reduced ? 1 : 0, end: 1),
                        duration: reduced
                            ? Duration.zero
                            : const Duration(milliseconds: 650),
                        curve: Curves.easeOutCubic,
                        builder: (context, grow, _) => SizedBox(
                            width: double.infinity,
                            height: 220,
                            child: CustomPaint(
                                painter: _WeekPainter(
                                    weeks,
                                    index,
                                    ink,
                                    Theme.of(context).colorScheme.surface,
                                    grow)))))));
      }),
      const SizedBox(height: 6),
      AnimatedContainer(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 220),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
              color: accent.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Icon(
                selected.future
                    ? Icons.auto_graph_rounded
                    : Icons.receipt_long_outlined,
                size: 16,
                color: accent),
            const SizedBox(width: 8),
            Expanded(
                child: Text(
                    '${selected.future ? 'Estimación' : 'Historial'} · ${_date(selected.from)} al ${_date(selected.to)}: ${selected.quantity} unidades',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700))),
          ])),
    ]);
  }

  Widget _legend(String text, Color color, bool striped) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(
            size: const Size(12, 12), painter: _SwatchPainter(color, striped)),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(fontSize: 12)),
      ]);
}

class _SwatchPainter extends CustomPainter {
  _SwatchPainter(this.color, this.striped);
  final Color color;
  final bool striped;
  @override
  void paint(Canvas canvas, Size size) {
    final rect =
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3.5));
    canvas.drawRRect(rect, Paint()..color = color);
    if (striped) _stripes(canvas, rect);
  }

  @override
  bool shouldRepaint(_SwatchPainter old) =>
      old.color != color || old.striped != striped;
}

/// Rayas diagonales que marcan una barra como estimada.
void _stripes(Canvas canvas, RRect rect) {
  canvas.save();
  canvas.clipRRect(rect);
  final paint = Paint()
    ..color = Colors.white.withValues(alpha: .28)
    ..strokeWidth = 2;
  for (var x = rect.left - rect.height; x < rect.right; x += 7) {
    canvas.drawLine(
        Offset(x, rect.bottom), Offset(x + rect.height, rect.top), paint);
  }
  canvas.restore();
}

class _WeekPainter extends CustomPainter {
  _WeekPainter(this.weeks, this.selected, this.ink, this.surface, this.grow);
  final List<_Week> weeks;
  final int selected;
  final Color ink, surface;
  final double grow;
  @override
  void paint(Canvas canvas, Size size) {
    const left = 38.0, top = 24.0, bottom = 34.0;
    final height = size.height - top - bottom;
    final width = math.max(1.0, size.width - left - 6);
    final slot = width / weeks.length;
    final maximum = weeks.fold<int>(1, (m, w) => math.max(m, w.quantity));
    final step = math.max(1, (maximum / 4).ceil());
    final scale = step * 4;
    void label(String value, Offset position,
        {double maxWidth = 30,
        bool bold = false,
        Color? color,
        double font = 10}) {
      final text = TextPainter(
          text: TextSpan(
              text: value,
              style: TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: font,
                  color: color ?? ink,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center)
        ..layout(maxWidth: maxWidth);
      text.paint(canvas, Offset(position.dx - text.width / 2, position.dy));
    }

    // Franja de la estimación, separada del historial por una línea punteada.
    final firstFuture = weeks.indexWhere((w) => w.future);
    if (firstFuture >= 0) {
      final from = left + slot * firstFuture;
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTRB(from + 2, top - 18, size.width, top + height),
              const Radius.circular(12)),
          Paint()..color = _forecastColor.withValues(alpha: .07));
      if (firstFuture > 0) {
        final dash = Paint()
          ..color = ink.withValues(alpha: .45)
          ..strokeWidth = 1.2;
        for (var y = top - 14; y < top + height; y += 7) {
          canvas.drawLine(Offset(from, y),
              Offset(from, math.min(y + 4, top + height)), dash);
        }
      }
      label('ESTIMACIÓN', Offset(from + (size.width - from) / 2, top - 16),
          maxWidth: 100, bold: true, color: _forecastColor, font: 9);
    }
    for (var tick = 0; tick <= 4; tick++) {
      final y = top + height * (1 - tick / 4);
      canvas.drawLine(Offset(left, y), Offset(size.width, y),
          Paint()..color = ink.withValues(alpha: tick == 0 ? .22 : .10));
      label('${tick * step}', Offset(16, y - 6));
    }
    for (var i = 0; i < weeks.length; i++) {
      final week = weeks[i];
      final x = left + slot * (i + .5);
      final barWidth = math.min(48.0, slot * .56);
      final value = week.quantity * grow;
      final y = top + height * (1 - value / scale);
      final color = week.future ? _forecastColor : _historyColor;
      final active = i == selected;
      final rect =
          Rect.fromLTRB(x - barWidth / 2, y, x + barWidth / 2, top + height);
      if (week.quantity > 0 && rect.height > .5) {
        final radius = Radius.circular(math.min(10, barWidth / 3));
        final bar = RRect.fromRectAndCorners(rect,
            topLeft: radius,
            topRight: radius,
            bottomLeft: const Radius.circular(3),
            bottomRight: const Radius.circular(3));
        if (active) {
          canvas.drawRRect(
              bar.shift(const Offset(0, 4)),
              Paint()
                ..color = color.withValues(alpha: .30)
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
        }
        canvas.drawRRect(
            bar,
            Paint()
              ..shader = LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.lerp(color, Colors.white, .18)!
                        .withValues(alpha: active ? 1 : .78),
                    color.withValues(alpha: active ? 1 : .62),
                  ]).createShader(rect));
        if (week.future) _stripes(canvas, bar);
      }
      label('${week.quantity}', Offset(x, y - 18),
          maxWidth: slot, bold: true, color: color, font: active ? 12 : 11);
      if (slot >= 42 || i.isEven || i == weeks.length - 1) {
        label(
            '${week.from.day}/${week.from.month}', Offset(x, top + height + 10),
            maxWidth: slot * 1.5, font: 9);
      }
    }
  }

  @override
  bool shouldRepaint(_WeekPainter old) =>
      old.weeks != weeks ||
      old.selected != selected ||
      old.ink != ink ||
      old.grow != grow ||
      old.surface != surface;
}
