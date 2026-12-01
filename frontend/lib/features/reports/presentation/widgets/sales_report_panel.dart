import '../../../../core/widgets/product_ranking_chart.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:printing/printing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/utils/date_range.dart';
import '../../../../core/utils/parsers.dart';
import '../../../../core/utils/error_handler.dart';

/// Colores de series en el orden en que se asignan (misma paleta de la app).
const _seriesColors = [
  AppColors.primary,
  AppColors.accentOrange,
  AppColors.accentGreen,
  AppColors.accentPurple,
  AppColors.accentPink,
  AppColors.secondary,
];

bool _reduced(BuildContext context) => MediaQuery.disableAnimationsOf(context);

class SalesReportPanel extends ConsumerStatefulWidget {
  const SalesReportPanel(
      {super.key,
      required this.data,
      required this.profits,
      required this.desde,
      required this.hasta,
      this.previous,
      this.comparisonLabel = 'vs. período anterior',
      this.origen = 'real',
      this.loading = false});
  final Map<String, dynamic> data, profits;

  /// Mismo reporte para el período de comparación; sin él no se muestran variaciones.
  final Map<String, dynamic>? previous;
  final String comparisonLabel;

  /// Origen de las ventas; también se aplica a las exportaciones.
  final String origen;
  final DateTime desde, hasta;
  final bool loading;
  @override
  ConsumerState<SalesReportPanel> createState() => _SalesReportPanelState();
}

/// Indicadores principales de un reporte, para comparar dos períodos.
class _Totals {
  _Totals(Map<String, dynamic> data, [Map<String, dynamic> fallbackProfits = const {}])
      : summary = Map<String, dynamic>.from(data['resumen'] as Map? ?? {}),
        profits = Map<String, dynamic>.from(data['ganancias'] as Map? ?? fallbackProfits);
  final Map<String, dynamic> summary, profits;
  double get total => toDouble(summary['monto_total']);
  double get net => toDouble(profits['ventas_total']);
  double? get cost => profits['costo_total'] == null ? null : toDouble(profits['costo_total']);
  double? get profit => profits['ganancia_bruta'] == null ? null : toDouble(profits['ganancia_bruta']);
  double? get margin => profits['margen_porcentaje'] == null ? null : toDouble(profits['margen_porcentaje']);
  int get tickets => (summary['total_ventas'] as num? ?? 0).toInt();
  double get averageTicket => toDouble(summary['ticket_promedio']);
}

double? _change(double? current, double? previous) =>
    current == null || previous == null || previous == 0 ? null : (current - previous) / previous.abs() * 100;

class _SalesReportPanelState extends ConsumerState<SalesReportPanel> {
  String? _exporting;
  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  Future<void> _export(String format) async {
    if (_exporting != null) return;
    setState(() => _exporting = format);
    try {
      final response = await ref.read(dioProvider).get<List<int>>('/reportes/ventas/export-$format',
          queryParameters: {
            'desde': startOfDayUtc(widget.desde),
            'hasta': endOfDayUtc(widget.hasta),
            'origen': widget.origen
          },
          options: Options(responseType: ResponseType.bytes));
      final bytes = Uint8List.fromList(response.data!);
      if (format == 'pdf') {
        await Printing.layoutPdf(onLayout: (_) async => bytes, name: 'reporte-ventas.pdf', dynamicLayout: false);
      } else {
        await Printing.sharePdf(bytes: bytes, filename: 'reporte-ventas.xlsx');
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e))));
    } finally {
      if (mounted) setState(() => _exporting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loading && widget.data.isEmpty) return const Center(child: CircularProgressIndicator());
    final current = _Totals(widget.data, widget.profits);
    final previous = widget.previous == null ? null : _Totals(widget.previous!);
    final summary = current.summary;
    final products = List<Map<String, dynamic>>.from(widget.data['top_productos'] as List? ?? []);
    final series = List<Map<String, dynamic>>.from(widget.data['serie'] as List? ?? []);
    final historic = toDouble(summary['importe_historico']);
    final payments = summary['distribucion_pagos'] is List
        ? List<Map<String, dynamic>>.from(
            (summary['distribucion_pagos'] as List).map((p) => Map<String, dynamic>.from(p as Map)))
        : [
            for (final e in Map<String, dynamic>.from(summary['por_metodo_pago'] as Map? ?? {}).entries)
              {
                'etiqueta': e.key.replaceAll('_', ' '),
                'monto': e.value,
                'porcentaje': current.total > 0 ? toDouble(e.value) / current.total * 100 : 0,
                'origen': 'POS'
              }
          ];
    final byProduct = List<Map<String, dynamic>>.from(widget.data['ventas_por_producto'] as List? ?? []);
    final warnings = List<String>.from(widget.data['advertencias'] as List? ?? []);
    final reconciliation = Map<String, dynamic>.from(widget.data['conciliacion'] as Map? ?? {});
    final period = Map<String, dynamic>.from(widget.data['periodo'] as Map? ?? {});
    final grouping = '${widget.data['agrupacion'] ?? 'día'}';
    final hasPrevious = previous != null;
    double? delta(double? Function(_Totals t) pick) {
      final p = previous;
      return p == null ? null : _change(pick(current), pick(p));
    }

    final kpis = [
      _Kpi(
          title: 'Ventas registradas',
          value: current.total,
          money: true,
          subtitle: historic > 0
              ? 'POS Bs. ${fmtMoney(summary['cobrado_pos'])} (${current.tickets} tickets) · Sistema anterior Bs. ${fmtMoney(historic)}'
              : '${current.tickets} tickets · ${summary['total_anuladas'] ?? 0} anuladas',
          icon: Icons.payments_outlined,
          change: delta((t) => t.total),
          hero: true),
      _Kpi(
          title: 'Ingresos netos',
          value: current.net,
          money: true,
          subtitle: 'Productos vendidos menos descuentos',
          icon: Icons.sell_outlined,
          change: delta((t) => t.net)),
      _Kpi(
          title: 'Costo de lo vendido',
          value: current.cost,
          money: true,
          missing: 'Incompleto',
          subtitle: 'Costo de los productos vendidos',
          icon: Icons.inventory_2_outlined,
          change: delta((t) => t.cost),
          neutralChange: true),
      _Kpi(
          title: 'Ganancia bruta',
          value: current.profit,
          money: true,
          missing: 'Desconocida',
          subtitle: current.margin == null ? 'Faltan costos' : 'Margen ${fmtMoney(current.margin)}%',
          icon: Icons.trending_up_rounded,
          change: delta((t) => t.profit)),
    ];

    final observed = series.where((p) => p['sin_observacion'] != true).toList();
    final best = series.isEmpty ? null : series.reduce((a, b) => toDouble(b['monto']) > toDouble(a['monto']) ? b : a);
    final perBucket = observed.isEmpty ? 0.0 : current.total / observed.length;
    final quickStats = [
      ('Tickets POS', '${current.tickets}', Icons.receipt_long_outlined),
      ('Ticket promedio', 'Bs. ${fmtMoney(current.averageTicket)}', Icons.shopping_cart_checkout_outlined),
      (
        grouping == 'mes' ? 'Promedio por mes' : 'Promedio por día',
        'Bs. ${fmtMoney(perBucket)}',
        Icons.av_timer_outlined
      ),
      (
        grouping == 'mes' ? 'Mejor mes' : 'Mejor día',
        best == null || toDouble(best['monto']) <= 0 ? '—' : '${best['etiqueta']} · Bs. ${fmtMoney(best['monto'])}',
        Icons.emoji_events_outlined
      ),
      (
        'Anuladas',
        '${summary['total_anuladas'] ?? 0} · Bs. ${fmtMoney(summary['monto_anulado'])}',
        Icons.block_outlined
      ),
    ];

    final exports = Wrap(spacing: 10, runSpacing: 8, children: [
      for (final format in ['pdf', 'excel'])
        OutlinedButton.icon(
            onPressed: _exporting == null ? () => _export(format) : null,
            icon: _exporting == format
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(format == 'pdf' ? Icons.picture_as_pdf_outlined : Icons.table_chart_outlined, size: 18),
            label: Text(format == 'pdf' ? 'Exportar PDF' : 'Exportar Excel')),
    ]);

    var section = 0;
    Widget reveal(Widget child) => _Reveal(index: section++, child: child);

    return Stack(fit: StackFit.expand, children: [
      ListView(padding: const EdgeInsets.all(20), children: [
        Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  reveal(LayoutBuilder(builder: (context, box) {
                    final heading = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Resumen de ventas', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(period['etiqueta'] as String? ?? '${_date(widget.desde)} al ${_date(widget.hasta)}',
                            key: const Key('report-period'), style: TextStyle(color: context.colors.textSecondary)),
                        if (hasPrevious)
                          _Tag(widget.comparisonLabel, icon: Icons.compare_arrows_rounded),
                      ]),
                    ]);
                    return box.maxWidth < 720
                        ? Column(crossAxisAlignment: CrossAxisAlignment.start,
                            children: [heading, const SizedBox(height: 16), exports])
                        : Row(children: [Expanded(child: heading), exports]);
                  })),
                  const SizedBox(height: 20),
                  for (final warning in warnings)
                    if (!warning.startsWith('Datos de demostración') && !warning.startsWith('Incluye'))
                      Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.warning),
                            const SizedBox(width: 8),
                            Expanded(child: Text(warning)),
                          ])),
                  reveal(LayoutBuilder(builder: (context, box) {
                    final columns = MediaQuery.textScalerOf(context).scale(14) > 20
                        ? 1
                        : box.maxWidth >= 950
                            ? 4
                            : box.maxWidth >= 340
                                ? 2
                                : 1;
                    final width = (box.maxWidth - (columns - 1) * 14) / columns;
                    return Wrap(spacing: 14, runSpacing: 14, children: [
                      for (final k in kpis)
                        SizedBox(width: width, child: _KpiCard(kpi: k, series: series, comparison: widget.comparisonLabel)),
                    ]);
                  })),
                  const SizedBox(height: 14),
                  reveal(ReportCard(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                      child: LayoutBuilder(builder: (context, box) {
                        final columns = box.maxWidth >= 1000 ? 5 : box.maxWidth >= 560 ? 3 : 2;
                        final width = (box.maxWidth - (columns - 1) * 12) / columns;
                        return Wrap(spacing: 12, runSpacing: 12, children: [
                          for (final s in quickStats) SizedBox(width: width, child: _MiniStat(s.$1, s.$2, s.$3)),
                        ]);
                      }))),
                  const SizedBox(height: 18),
                  reveal(ReportCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(
                        spacing: 16,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Text('Evolución de ventas', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(
                                '${historic > 0 ? 'Ventas registradas (POS + sistema anterior)' : 'Importe cobrado'} por $grouping · Bs. Pasa el cursor o toca una barra.',
                                style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
                          ]),
                          Wrap(spacing: 14, runSpacing: 6, children: [
                            _Legend(color: AppColors.primary, label: historic > 0 ? 'POS' : 'Ventas'),
                            if (historic > 0) const _Legend(color: AppColors.primary200, label: 'Sistema anterior'),
                            const _Legend(color: AppColors.accentOrange, label: 'Promedio', dashed: true),
                          ]),
                        ]),
                    const SizedBox(height: 18),
                    if (series.isEmpty || !series.any((p) => toDouble(p['monto']) > 0))
                      const SizedBox(height: 140, child: Center(child: Text('Sin ventas completadas en este período.')))
                    else
                      _SalesChart(series: series, stacked: historic > 0),
                  ]))),
                  const SizedBox(height: 18),
                  reveal(LayoutBuilder(builder: (context, box) {
                    final productCard = ReportCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Top 10 productos', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 5),
                      Text('Ordenados por importe de venta',
                          style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
                      const SizedBox(height: 18),
                      if (products.isEmpty)
                        const Text('Sin productos vendidos.')
                      else
                        ProductRankingChart(products: products, limit: 10),
                      const SizedBox(height: 14),
                      if (toDouble(summary['total_impuestos']) > 0 || toDouble(summary['descuentos']) > 0)
                        Text('Productos antes de descuentos globales e impuestos históricos.',
                            style: TextStyle(fontSize: 11, color: context.colors.textSecondary)),
                    ]));
                    final payCard = ReportCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Métodos de pago', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 5),
                      Text(historic > 0 ? 'Distribución de las ventas registradas' : 'Distribución del importe cobrado',
                          style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
                      const SizedBox(height: 18),
                      if (payments.isEmpty)
                        const Text('Sin pagos en el período.')
                      else
                        _PaymentsDonut(payments: payments, total: current.total),
                      if (historic > 0)
                        Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                                'Sistema anterior: solo registraba ventas en efectivo; el archivo importado no incluye el método de pago.',
                                style: TextStyle(fontSize: 11, color: context.colors.textSecondary))),
                      const SizedBox(height: 16),
                      const Divider(),
                      const SizedBox(height: 14),
                      _MarginGauge(margin: current.margin, cost: current.cost, profit: current.profit),
                    ]));
                    return box.maxWidth < 760
                        ? Column(children: [productCard, const SizedBox(height: 18), payCard])
                        : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(flex: 3, child: productCard),
                            const SizedBox(width: 18),
                            Expanded(flex: 2, child: payCard)
                          ]);
                  })),
                  const SizedBox(height: 18),
                  reveal(ReportCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Ventas por producto', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Text('Unidades, ingresos y ganancia de cada producto en el período. Toca un encabezado para ordenar.',
                        style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
                    const SizedBox(height: 12),
                    if (byProduct.isEmpty)
                      const Text('Sin productos vendidos.')
                    else
                      _ProductTable(rows: byProduct),
                    if (reconciliation.isNotEmpty)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(children: [
                            Icon(reconciliation['cuadra'] == true ? Icons.check_circle_outline : Icons.error_outline,
                                size: 18,
                                color: reconciliation['cuadra'] == true ? AppColors.success : AppColors.error),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(
                                    reconciliation['cuadra'] == true
                                        ? 'Los recibos y pagos cuadran.'
                                        : 'Hay diferencias entre recibos, líneas o pagos. Exporta el Excel para revisarlas.',
                                    key: const Key('report-reconciliation'),
                                    style: const TextStyle(fontSize: 12))),
                          ])),
                  ]))),
                  const SizedBox(height: 16),
                  Text('${summary['total_anuladas'] ?? 0} ventas anuladas no se suman en los indicadores.',
                      style: TextStyle(color: context.colors.textSecondary, fontSize: 12)),
                  const SizedBox(height: 20),
                ])))
      ]),
      if (widget.loading) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 3)),
    ]);
  }
}

// ───────────────────────────────────────────────────────────────── piezas

class ReportCard extends StatelessWidget {
  const ReportCard({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.gradient});
  final Widget child;
  final EdgeInsets padding;
  final Gradient? gradient;
  @override
  Widget build(BuildContext context) => Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
          color: gradient == null ? context.colors.surface : null,
          gradient: gradient,
          border: gradient == null ? Border.all(color: context.colors.border) : null,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [BoxShadow(color: context.colors.shadow, blurRadius: 18, offset: const Offset(0, 8))]),
      child: child);
}

/// Entrada escalonada de cada sección; sin animación si el sistema la reduce.
class _Reveal extends StatelessWidget {
  const _Reveal({required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (_reduced(context)) return child;
    final delay = index * 70, total = 320 + delay;
    return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: total),
        curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
        child: child,
        builder: (context, t, child) =>
            Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * 14), child: child)));
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.icon});
  final String text;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: context.colors.primary50, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 13, color: context.colors.primaryInk), const SizedBox(width: 4)],
        Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: context.colors.primaryInk))),
      ]));
}

class _Kpi {
  const _Kpi(
      {required this.title,
      required this.value,
      required this.subtitle,
      required this.icon,
      this.money = false,
      this.missing = '—',
      this.change,
      this.neutralChange = false,
      this.hero = false});
  final String title, subtitle, missing;
  final double? value, change;
  final IconData icon;
  final bool money, neutralChange, hero;
}

/// Número que sube hasta su valor al cargar o al cambiar de período.
class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, required this.format, required this.style});
  final double value;
  final String Function(double) format;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: _reduced(context) ? Duration.zero : const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(format(v), style: style, maxLines: 1));
}

class _KpiCard extends StatefulWidget {
  const _KpiCard({required this.kpi, required this.series, required this.comparison});
  final _Kpi kpi;
  final List<Map<String, dynamic>> series;
  final String comparison;
  @override
  State<_KpiCard> createState() => _KpiCardState();
}

class _KpiCardState extends State<_KpiCard> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final k = widget.kpi, hero = k.hero;
    final fg = hero ? Colors.white : context.colors.textPrimary;
    final muted = hero ? Colors.white.withValues(alpha: .82) : context.colors.textSecondary;
    final card = ReportCard(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        gradient: hero
            ? const LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.primary, AppColors.primary700])
            : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(k.title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: muted))),
            Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                    color: hero ? Colors.white.withValues(alpha: .16) : context.colors.primary50,
                    borderRadius: BorderRadius.circular(10)),
                child: Icon(k.icon, size: 18, color: hero ? Colors.white : context.colors.primaryInk)),
          ]),
          const SizedBox(height: 8),
          FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: k.value == null
                  ? Text(k.missing, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700, color: fg))
                  : _CountUp(
                      value: k.value!,
                      format: (v) => k.money ? 'Bs. ${fmtMoney(v)}' : v.toStringAsFixed(0),
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -.6, color: fg))),
          const SizedBox(height: 6),
          LayoutBuilder(
              builder: (context, box) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                        child: Text(k.subtitle,
                            maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: muted))),
                    // En tarjetas angostas el texto tiene prioridad sobre la minigráfica.
                    if (hero && widget.series.length > 1 && box.maxWidth >= 230)
                      SizedBox(
                          width: 86,
                          height: 30,
                          child: _Sparkline(values: [for (final p in widget.series) toDouble(p['monto'])])),
                  ])),
          if (k.change != null) ...[
            const SizedBox(height: 8),
            _ChangePill(change: k.change!, neutral: k.neutralChange, onHero: hero, comparison: widget.comparison),
          ],
        ]));
    return MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedScale(
            scale: _hover && !_reduced(context) ? 1.015 : 1,
            duration: const Duration(milliseconds: 140),
            child: card));
  }
}

class _ChangePill extends StatelessWidget {
  const _ChangePill({required this.change, required this.neutral, required this.onHero, required this.comparison});
  final double change;
  final bool neutral, onHero;
  final String comparison;
  @override
  Widget build(BuildContext context) {
    final up = change >= 0;
    final color = onHero
        ? Colors.white
        : neutral
            ? context.colors.textSecondary
            : up
                ? AppColors.success
                : AppColors.error;
    return Tooltip(
        message: '${up ? '+' : ''}${change.toStringAsFixed(1)}% $comparison',
        child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
                color: onHero ? Colors.white.withValues(alpha: .18) : color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(20)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 13, color: color),
              const SizedBox(width: 3),
              Flexible(
                  child: Text('${change.abs() >= 1000 ? '>999' : change.abs().toStringAsFixed(1)}% $comparison',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color))),
            ])));
  }
}

class _Sparkline extends StatelessWidget {
  const _Sparkline({required this.values});
  final List<double> values;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: _reduced(context) ? Duration.zero : const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => CustomPaint(painter: _SparklinePainter(values, t)));
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter(this.values, this.progress);
  final List<double> values;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final maximum = values.fold<double>(0, math.max);
    if (maximum <= 0) return;
    final step = size.width / (values.length - 1);
    final points = [
      for (var i = 0; i < values.length; i++) Offset(i * step, size.height - values[i] / maximum * size.height * progress)
    ];
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i], mid = (a.dx + b.dx) / 2;
      line.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white.withValues(alpha: .35), Colors.white.withValues(alpha: 0)])
              .createShader(Offset.zero & size));
    canvas.drawPath(
        line,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_SparklinePainter old) => old.progress != progress || old.values != values;
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(this.label, this.value, this.icon);
  final String label, value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: context.colors.inset, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 17, color: context.colors.primaryInk)),
        const SizedBox(width: 10),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 11, color: context.colors.textSecondary)),
          const SizedBox(height: 2),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
        ])),
      ]);
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label, this.dashed = false});
  final Color color;
  final String label;
  final bool dashed;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        dashed
            ? SizedBox(
                width: 18,
                child: Row(children: [
                  for (var i = 0; i < 3; i++)
                    Container(width: 4, height: 2.5, margin: const EdgeInsets.only(right: 2), color: color)
                ]))
            : Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 11.5, color: context.colors.textSecondary)),
      ]);
}

// ─────────────────────────────────────────────────────── gráfico de ventas

/// Barras interactivas: al pasar el cursor o tocar se ve el detalle de cada barra.
class _SalesChart extends StatefulWidget {
  const _SalesChart({required this.series, required this.stacked});
  final List<Map<String, dynamic>> series;
  final bool stacked;
  @override
  State<_SalesChart> createState() => _SalesChartState();
}

class _SalesChartState extends State<_SalesChart> {
  int? _active;
  static const _height = 230.0, _axis = 58.0;

  int? _indexAt(double dx, double width) {
    final plot = width - _axis;
    if (dx < _axis || plot <= 0) return null;
    return ((dx - _axis) / plot * widget.series.length).floor().clamp(0, widget.series.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    final values = [for (final p in widget.series) toDouble(p['monto'])];
    final maximum = values.fold<double>(0, math.max);
    final observed = widget.series.where((p) => p['sin_observacion'] != true).length;
    final average = observed == 0 ? 0.0 : values.fold<double>(0, (a, b) => a + b) / observed;
    final active = _active == null ? null : widget.series[_active!];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LayoutBuilder(builder: (context, box) {
        void track(Offset p) {
          final i = _indexAt(p.dx, box.maxWidth);
          if (i != _active) setState(() => _active = i);
        }

        return MouseRegion(
            cursor: SystemMouseCursors.click,
            onHover: (e) => track(e.localPosition),
            onExit: (_) => setState(() => _active = null),
            child: GestureDetector(
                onTapDown: (d) => track(d.localPosition),
                onHorizontalDragUpdate: (d) => track(d.localPosition),
                child: Semantics(
                    label: 'Gráfico de ventas: máximo Bs. ${fmtMoney(maximum)}, promedio Bs. ${fmtMoney(average)}',
                    child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: _reduced(context) ? Duration.zero : const Duration(milliseconds: 650),
                        curve: Curves.easeOutCubic,
                        builder: (context, t, _) => CustomPaint(
                            size: Size(box.maxWidth, _height),
                            painter: _SalesChartPainter(
                                series: widget.series,
                                stacked: widget.stacked,
                                progress: t,
                                active: _active,
                                average: average,
                                axisWidth: _axis,
                                palette: context.colors,
                                labelStyle: Theme.of(context).textTheme.bodySmall ?? const TextStyle()))))));
      }),
      const SizedBox(height: 10),
      AnimatedSwitcher(
          duration: _reduced(context) ? Duration.zero : const Duration(milliseconds: 160),
          child: active == null
              ? Text('Máximo del período: Bs. ${fmtMoney(maximum)} · Promedio: Bs. ${fmtMoney(average)}',
                  key: const ValueKey('chart-summary'),
                  style: TextStyle(color: context.colors.textSecondary, fontSize: 11.5))
              : Wrap(key: ValueKey(_active), spacing: 14, runSpacing: 4, children: [
                  Text('${active['etiqueta']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                  Text('Bs. ${fmtMoney(active['monto'])}',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: context.colors.primaryInk)),
                  if (active['ventas'] != null)
                    Text('${active['ventas']} tickets POS',
                        style: TextStyle(fontSize: 12, color: context.colors.textSecondary)),
                  if (widget.stacked && toDouble(active['importe_historico']) > 0)
                    Text('Sistema anterior Bs. ${fmtMoney(active['importe_historico'])}',
                        style: TextStyle(fontSize: 12, color: context.colors.textSecondary)),
                  if (active['sin_observacion'] == true)
                    Text('Sin registros ese día', style: TextStyle(fontSize: 12, color: context.colors.textSecondary)),
                ])),
    ]);
  }
}

class _SalesChartPainter extends CustomPainter {
  _SalesChartPainter(
      {required this.series,
      required this.stacked,
      required this.progress,
      required this.active,
      required this.average,
      required this.axisWidth,
      required this.palette,
      required this.labelStyle});
  final List<Map<String, dynamic>> series;
  final bool stacked;
  final double progress, average, axisWidth;
  final int? active;
  final AppPalette palette;
  final TextStyle labelStyle;

  double _niceMax(double v) {
    if (v <= 0) return 1;
    final magnitude = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    for (final f in [1, 2, 2.5, 5, 10]) {
      if (v <= f * magnitude) return f * magnitude;
    }
    return 10 * magnitude;
  }

  void _text(Canvas canvas, String text, Offset at, {required Color color, double size = 10, bool bold = false, TextAlign align = TextAlign.left, double width = 60}) {
    final tp = TextPainter(
        text: TextSpan(
            text: text,
            style: labelStyle.copyWith(color: color, fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, height: 1.2)),
        textDirection: TextDirection.ltr,
        textAlign: align,
        maxLines: 1,
        ellipsis: '…')
      ..layout(minWidth: width, maxWidth: width);
    tp.paint(canvas, at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    const bottom = 22.0, top = 14.0;
    final plotH = size.height - bottom - top, plotW = size.width - axisWidth;
    final values = [for (final p in series) toDouble(p['monto'])];
    final scale = _niceMax(values.fold<double>(0, math.max));
    final Color border = palette.border, hint = palette.textSecondary, ink = palette.primaryInk, inset = palette.inset;
    // Líneas guía y escala.
    for (var i = 0; i <= 4; i++) {
      final y = top + plotH - plotH * i / 4;
      canvas.drawLine(Offset(axisWidth, y), Offset(size.width, y), Paint()..color = border..strokeWidth = 1);
      _text(canvas, fmtMoney(scale * i / 4).replaceAll(RegExp(r'\.00$'), ''), Offset(0, y - 7), color: hint, align: TextAlign.right, width: axisWidth - 8);
    }
    final slot = plotW / series.length;
    final barW = math.min(44.0, math.max(3.0, slot * .64));
    for (var i = 0; i < series.length; i++) {
      final p = series[i];
      final x = axisWidth + slot * i + (slot - barW) / 2;
      final selected = active == i;
      if (selected) {
        canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(axisWidth + slot * i, top, slot, plotH), const Radius.circular(8)),
            Paint()..color = inset);
      }
      final total = values[i] / scale * plotH * progress;
      final hist = stacked ? toDouble(p['importe_historico']) / scale * plotH * progress : 0.0;
      final pos = math.max(0.0, total - hist);
      final radius = Radius.circular(math.min(6, barW / 2));
      if (hist > 0) {
        canvas.drawRRect(
            RRect.fromRectAndCorners(Rect.fromLTWH(x, top + plotH - hist, barW, hist),
                topLeft: pos > 0 ? Radius.zero : radius, topRight: pos > 0 ? Radius.zero : radius),
            Paint()..color = selected ? AppColors.primary300 : AppColors.primary200);
      }
      if (pos > 0) {
        final rect = Rect.fromLTWH(x, top + plotH - hist - pos, barW, pos);
        canvas.drawRRect(
            RRect.fromRectAndCorners(rect, topLeft: radius, topRight: radius),
            Paint()
              ..shader = LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: selected ? [AppColors.primary700, AppColors.primary900] : [AppColors.primary300, AppColors.primary])
                  .createShader(rect));
      }
    }
    // Promedio.
    if (average > 0) {
      final y = top + plotH - average / scale * plotH * progress;
      final dash = Paint()
        ..color = AppColors.accentOrange
        ..strokeWidth = 1.6;
      for (double x = axisWidth; x < size.width; x += 9) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 5, size.width), y), dash);
      }
    }
    // Etiquetas del eje X (sin amontonarse).
    final every = math.max(1, (series.length * 70 / plotW).ceil());
    final activeX = active == null ? null : axisWidth + slot * (active! + .5);
    for (var i = 0; i < series.length; i++) {
      if (i % every != 0 && active != i) continue;
      final cx = axisWidth + slot * (i + .5);
      // La fecha resaltada tiene prioridad: se ocultan las vecinas que la tapan.
      if (activeX != null && active != i && (cx - activeX).abs() < 66) continue;
      _text(canvas, '${series[i]['etiqueta']}', Offset((cx - 33).clamp(axisWidth - 8, size.width - 66), size.height - bottom + 6),
          color: active == i ? ink : hint, bold: active == i, align: TextAlign.center, width: 66);
    }
  }

  @override
  bool shouldRepaint(_SalesChartPainter old) =>
      old.progress != progress || old.active != active || old.series != series || old.palette != palette;
}

// ─────────────────────────────────────────────── métodos de pago y margen

class _PaymentsDonut extends StatelessWidget {
  const _PaymentsDonut({required this.payments, required this.total});
  final List<Map<String, dynamic>> payments;
  final double total;
  @override
  Widget build(BuildContext context) {
    final shares = [for (final p in payments) (toDouble(p['porcentaje']) / 100).clamp(0.0, 1.0)];
    final legend = Column(children: [
      for (var i = 0; i < payments.length; i++)
        Padding(
            key: Key('payment-${payments[i]['origen']}-${payments[i]['metodo'] ?? payments[i]['etiqueta']}'),
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: _seriesColors[i % _seriesColors.length], shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(
                  child: Text('${payments[i]['etiqueta']}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              Text('Bs. ${fmtMoney(payments[i]['monto'])}', style: const TextStyle(fontSize: 12)),
              SizedBox(
                  width: 52,
                  child: Text('${toDouble(payments[i]['porcentaje']).toStringAsFixed(1)}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 11, color: context.colors.textSecondary))),
            ])),
    ]);
    final donut = SizedBox(
        width: 132,
        height: 132,
        child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: _reduced(context) ? Duration.zero : const Duration(milliseconds: 800),
            curve: Curves.easeOutCubic,
            builder: (context, t, _) => CustomPaint(
                painter: _DonutPainter(shares: shares, progress: t, track: context.colors.inset),
                child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${payments.length}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  Text(payments.length == 1 ? 'método' : 'métodos',
                      style: TextStyle(fontSize: 11, color: context.colors.textSecondary)),
                ])))));
    return LayoutBuilder(
        builder: (context, box) => box.maxWidth < 330
            ? Column(children: [donut, const SizedBox(height: 16), legend])
            : Row(children: [donut, const SizedBox(width: 20), Expanded(child: legend)]));
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.shares, required this.progress, required this.track});
  final List<double> shares;
  final double progress;
  final Color track;
  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final rect = Offset(stroke / 2, stroke / 2) & Size(size.width - stroke, size.height - stroke);
    canvas.drawArc(rect, 0, math.pi * 2, false, Paint()..color = track..style = PaintingStyle.stroke..strokeWidth = stroke);
    var start = -math.pi / 2;
    for (var i = 0; i < shares.length; i++) {
      final sweep = shares[i] * math.pi * 2 * progress;
      if (sweep <= 0) continue;
      canvas.drawArc(
          rect,
          start + .02,
          math.max(0, sweep - .04),
          false,
          Paint()
            ..color = _seriesColors[i % _seriesColors.length]
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.butt);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.progress != progress || old.shares != shares || old.track != track;
}

class _MarginGauge extends StatelessWidget {
  const _MarginGauge({required this.margin, required this.cost, required this.profit});
  final double? margin, cost, profit;
  @override
  Widget build(BuildContext context) {
    final value = ((margin ?? 0) / 100).clamp(0.0, 1.0);
    final color = margin == null
        ? context.colors.textHint
        : margin! < 10
            ? AppColors.error
            : margin! < 20
                ? AppColors.warning
                : AppColors.success;
    return Row(children: [
      SizedBox(
          width: 64,
          height: 64,
          child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: value),
              duration: _reduced(context) ? Duration.zero : const Duration(milliseconds: 800),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => Stack(fit: StackFit.expand, children: [
                    CircularProgressIndicator(
                        value: v, strokeWidth: 7, color: color, backgroundColor: context.colors.inset, strokeCap: StrokeCap.round),
                    Center(
                        child: Text(margin == null ? '—' : '${margin!.toStringAsFixed(0)}%',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
                  ]))),
      const SizedBox(width: 16),
      Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Margen bruto', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        _InfoRow('Costo de productos', cost == null ? 'Desconocido' : 'Bs. ${fmtMoney(cost)}'),
        const SizedBox(height: 4),
        _InfoRow('Ganancia bruta', profit == null ? 'Desconocida' : 'Bs. ${fmtMoney(profit)}'),
      ])),
    ]);
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(label, style: TextStyle(fontSize: 12, color: context.colors.textSecondary))),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))
      ]);
}

// ─────────────────────────────────────────────── tabla por producto

class _ProductTable extends StatefulWidget {
  const _ProductTable({required this.rows});
  final List<Map<String, dynamic>> rows;
  @override
  State<_ProductTable> createState() => _ProductTableState();
}

class _ProductTableState extends State<_ProductTable> {
  String _query = '';
  int _sortColumn = 3;
  bool _ascending = false;
  bool _all = false;
  static const _pageSize = 15;

  num _key(Map<String, dynamic> r, int column) => switch (column) {
        2 => toDouble(r['unidades']),
        3 => toDouble(r['ingresos']),
        4 => toDouble(r['costo']),
        5 => toDouble(r['ganancia_bruta']),
        6 => toDouble(r['margen']),
        _ => 0,
      };

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = widget.rows
        .where((r) => q.isEmpty || '${r['nombre']} ${r['codigo'] ?? ''}'.toLowerCase().contains(q))
        .toList();
    if (_sortColumn == 1) {
      filtered.sort((a, b) => '${a['nombre']}'.compareTo('${b['nombre']}') * (_ascending ? 1 : -1));
    } else {
      filtered.sort((a, b) => _key(a, _sortColumn).compareTo(_key(b, _sortColumn)) * (_ascending ? 1 : -1));
    }
    final shown = _all ? filtered : filtered.take(_pageSize).toList();
    void sort(int column, bool ascending) => setState(() {
          _sortColumn = column;
          _ascending = ascending;
        });
    DataColumn col(String label, {bool numeric = true, bool sortable = true}) =>
        DataColumn(label: Text(label), numeric: numeric, onSort: sortable ? sort : null);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
          width: 320,
          child: TextField(
              key: const Key('report-product-search'),
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                  isDense: true, prefixIcon: Icon(Icons.search, size: 20), hintText: 'Buscar producto o código'))),
      const SizedBox(height: 10),
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
              key: const Key('report-by-product'),
              sortColumnIndex: _sortColumn,
              sortAscending: _ascending,
              columnSpacing: 22,
              headingRowHeight: 40,
              dataRowMinHeight: 36,
              dataRowMaxHeight: 48,
              headingRowColor: WidgetStatePropertyAll(context.colors.inset),
              columns: [
                col('Código', numeric: false, sortable: false),
                col('Producto', numeric: false),
                col('Unidades'),
                col('Ingresos'),
                col('Costo vendido'),
                col('Ganancia bruta'),
                col('Margen'),
              ],
              rows: [
                for (final row in shown)
                  DataRow(cells: [
                    DataCell(Text('${row['codigo'] ?? ''}'.isEmpty ? '—' : '${row['codigo']}')),
                    DataCell(Text('${row['nombre']}${row['sin_costo'] == true ? ' *' : ''}')),
                    DataCell(Text('${fmtQuantity(row['unidades'])} ${row['unidad'] ?? ''}')),
                    DataCell(Text(fmtMoney(row['ingresos']))),
                    DataCell(Text(row['costo'] == null ? 'Desconocido' : fmtMoney(row['costo']))),
                    DataCell(Text(row['ganancia_bruta'] == null ? 'Desconocida' : fmtMoney(row['ganancia_bruta']),
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: toDouble(row['ganancia_bruta']) < 0 ? AppColors.error : null))),
                    DataCell(row['margen'] == null
                        ? const Text('—')
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            SizedBox(
                                width: 44,
                                child: ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                        value: (toDouble(row['margen']) / 100).clamp(0.0, 1.0),
                                        minHeight: 5,
                                        color: toDouble(row['margen']) < 0 ? AppColors.error : AppColors.primary,
                                        backgroundColor: context.colors.inset))),
                            const SizedBox(width: 8),
                            Text('${fmtMoney(row['margen'])}%'),
                          ])),
                  ]),
              ])),
      const SizedBox(height: 6),
      Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('Mostrando ${shown.length} de ${filtered.length} productos',
            style: TextStyle(fontSize: 11, color: context.colors.textSecondary)),
        if (filtered.length > _pageSize)
          TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'Ver menos' : 'Ver todos (${filtered.length})')),
      ]),
      if (widget.rows.any((r) => r['sin_costo'] == true))
        Text('* Sin costo registrado.', style: TextStyle(fontSize: 11, color: context.colors.textSecondary)),
    ]);
  }
}
