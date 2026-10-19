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

class SalesReportPanel extends ConsumerStatefulWidget {
  const SalesReportPanel(
      {super.key,
      required this.data,
      required this.profits,
      required this.desde,
      required this.hasta,
      this.loading = false});
  final Map<String, dynamic> data, profits;
  final DateTime desde, hasta;
  final bool loading;
  @override
  ConsumerState<SalesReportPanel> createState() => _SalesReportPanelState();
}

class _SalesReportPanelState extends ConsumerState<SalesReportPanel> {
  String? _exporting;
  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  Future<void> _export(String format) async {
    if (_exporting != null) return;
    setState(() => _exporting = format);
    try {
      final response = await ref.read(dioProvider).get<List<int>>(
          '/reportes/ventas/export-$format',
          queryParameters: {
            'desde': startOfDayUtc(widget.desde),
            'hasta': endOfDayUtc(widget.hasta)
          },
          options: Options(responseType: ResponseType.bytes));
      final bytes = Uint8List.fromList(response.data!);
      if (format == 'pdf') {
        await Printing.layoutPdf(
            onLayout: (_) async => bytes,
            name: 'reporte-ventas.pdf',
            dynamicLayout: false);
      } else {
        await Printing.sharePdf(bytes: bytes, filename: 'reporte-ventas.xlsx');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    } finally {
      if (mounted) setState(() => _exporting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loading) return const Center(child: CircularProgressIndicator());
    final summary =
        Map<String, dynamic>.from(widget.data['resumen'] as Map? ?? {});
    final profits = Map<String, dynamic>.from(
        widget.data['ganancias'] as Map? ?? widget.profits);
    final products = List<Map<String, dynamic>>.from(
        widget.data['top_productos'] as List? ?? []);
    final series =
        List<Map<String, dynamic>>.from(widget.data['serie'] as List? ?? []);
    final payments =
        Map<String, dynamic>.from(summary['por_metodo_pago'] as Map? ?? {});
    final total = toDouble(summary['monto_total']);
    final metrics = [
      (
        'Ventas cobradas',
        'Bs. ${fmtMoney(total)}',
        'Importe total del período',
        Icons.payments_outlined
      ),
      (
        'Operaciones',
        '${summary['total_ventas'] ?? 0}',
        'Ventas completadas',
        Icons.shopping_bag_outlined
      ),
      (
        'Ticket promedio',
        'Bs. ${fmtMoney(summary['ticket_promedio'])}',
        'Importe medio por venta',
        Icons.receipt_long_outlined
      ),
      (
        'Ganancia bruta',
        'Bs. ${fmtMoney(profits['ganancia_bruta'])}',
        'Antes de gastos operativos',
        Icons.trending_up_rounded
      ),
    ];
    final exports = Wrap(spacing: 10, runSpacing: 8, children: [
      for (final format in ['pdf', 'excel'])
        OutlinedButton.icon(
            onPressed: _exporting == null ? () => _export(format) : null,
            icon: _exporting == format
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(
                    format == 'pdf'
                        ? Icons.picture_as_pdf_outlined
                        : Icons.table_chart_outlined,
                    size: 18),
            label: Text(format == 'pdf' ? 'Exportar PDF' : 'Exportar Excel')),
    ]);
    return ListView(padding: const EdgeInsets.all(20), children: [
      Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(builder: (context, box) {
                      final heading = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Resumen de ventas',
                                style: TextStyle(
                                    fontSize: 24, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 6),
                            Text(
                                '${_date(widget.desde)} al ${_date(widget.hasta)}',
                                style: TextStyle(
                                    color: context.colors.textSecondary)),
                          ]);
                      return box.maxWidth < 720
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                  heading,
                                  const SizedBox(height: 16),
                                  exports
                                ])
                          : Row(children: [Expanded(child: heading), exports]);
                    }),
                    const SizedBox(height: 22),
                    LayoutBuilder(builder: (context, box) {
                      final columns =
                          MediaQuery.textScalerOf(context).scale(14) > 20
                              ? 1
                              : box.maxWidth >= 950
                                  ? 4
                                  : box.maxWidth >= 340
                                      ? 2
                                      : 1;
                      final width =
                          (box.maxWidth - (columns - 1) * 12) / columns;
                      return Wrap(spacing: 12, runSpacing: 12, children: [
                        for (final m in metrics)
                          SizedBox(
                              width: width,
                              child: ReportCard(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Row(children: [
                                      Expanded(
                                          child: Text(m.$1,
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: context
                                                      .colors.textSecondary))),
                                      Icon(m.$4,
                                          size: 20,
                                          color: context.colors.primaryInk)
                                    ]),
                                    const SizedBox(height: 16),
                                    FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(m.$2,
                                            style: const TextStyle(
                                                fontSize: 25,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: -.6))),
                                    const SizedBox(height: 8),
                                    Text(m.$3,
                                        style: TextStyle(
                                            fontSize: 11,
                                            color:
                                                context.colors.textSecondary)),
                                  ])))
                      ]);
                    }),
                    const SizedBox(height: 18),
                    ReportCard(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          const Text('Evolución de ventas',
                              style: TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 5),
                          Text(
                              'Importe cobrado por ${widget.data['agrupacion'] ?? 'día'} · Bs.',
                              style: TextStyle(
                                  color: context.colors.textSecondary,
                                  fontSize: 12)),
                          const SizedBox(height: 22),
                          if (series.isEmpty ||
                              !series.any((p) => toDouble(p['monto']) > 0))
                            const SizedBox(
                                height: 140,
                                child: Center(
                                    child: Text(
                                        'Sin ventas completadas en este período.')))
                          else
                            _SalesBars(series: series),
                        ])),
                    const SizedBox(height: 18),
                    LayoutBuilder(builder: (context, box) {
                      final productCard = ReportCard(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            const Text('Top 10 productos',
                                style: TextStyle(
                                    fontSize: 17, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 5),
                            Text('Ordenados por importe de venta',
                                style: TextStyle(
                                    color: context.colors.textSecondary,
                                    fontSize: 12)),
                            const SizedBox(height: 18),
                            if (products.isEmpty)
                              const Text('Sin productos vendidos.')
                            else
                              ProductRankingChart(
                                  products: products, limit: 10),
                            const SizedBox(height: 14),
                            if (toDouble(summary['total_impuestos']) > 0 ||
                                toDouble(summary['descuentos']) > 0)
                              Text(
                                  'Productos antes de descuentos globales e impuestos históricos.',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: context.colors.textSecondary)),
                          ]));
                      final payCard = ReportCard(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            const Text('Métodos de pago',
                                style: TextStyle(
                                    fontSize: 17, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 5),
                            Text('Distribución del importe cobrado',
                                style: TextStyle(
                                    color: context.colors.textSecondary,
                                    fontSize: 12)),
                            const SizedBox(height: 22),
                            if (payments.isEmpty)
                              const Text('Sin pagos en el período.')
                            else
                              for (final p in payments.entries)
                                Padding(
                                    padding: const EdgeInsets.only(bottom: 24),
                                    child: Column(children: [
                                      Row(children: [
                                        Expanded(
                                            child: Text(
                                                p.key.replaceAll('_', ' '),
                                                style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.w600))),
                                        Text('Bs. ${fmtMoney(p.value)}')
                                      ]),
                                      const SizedBox(height: 10),
                                      AnimatedChartProgress(
                                          value: total > 0
                                              ? (toDouble(p.value) / total)
                                                  .clamp(0, 1)
                                              : 0,
                                          height: 8),
                                      const SizedBox(height: 7),
                                      Align(
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                              '${(total > 0 ? toDouble(p.value) / total * 100 : 0).toStringAsFixed(1)}%',
                                              style: TextStyle(
                                                  color: context
                                                      .colors.textSecondary,
                                                  fontSize: 11))),
                                    ])),
                            const Divider(),
                            const SizedBox(height: 12),
                            _InfoRow('Costo de productos',
                                'Bs. ${fmtMoney(profits['costo_total'])}'),
                            const SizedBox(height: 12),
                            _InfoRow('Margen bruto',
                                '${fmtMoney(profits['margen_porcentaje'])}%'),
                          ]));
                      return box.maxWidth < 760
                          ? Column(children: [
                              productCard,
                              const SizedBox(height: 18),
                              payCard
                            ])
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                  Expanded(flex: 3, child: productCard),
                                  const SizedBox(width: 18),
                                  Expanded(flex: 2, child: payCard)
                                ]);
                    }),
                    const SizedBox(height: 16),
                    Text(
                        '${summary['total_anuladas'] ?? 0} ventas anuladas excluidas de los indicadores. Los archivos incluyen el detalle del período.',
                        style: TextStyle(
                            color: context.colors.textSecondary, fontSize: 12)),
                    const SizedBox(height: 20),
                  ])))
    ]);
  }
}

class ReportCard extends StatelessWidget {
  const ReportCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
          color: context.colors.surface,
          border: Border.all(color: context.colors.border),
          borderRadius: BorderRadius.circular(16)),
      child: child);
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 12, color: context.colors.textSecondary))),
        Text(value,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))
      ]);
}

class _SalesBars extends StatelessWidget {
  const _SalesBars({required this.series});
  final List<Map<String, dynamic>> series;
  @override
  Widget build(BuildContext context) {
    final maximum = series.map((p) => toDouble(p['monto'])).reduce(math.max);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
          height: 184,
          child: LayoutBuilder(
              builder: (context, box) => Stack(children: [
                    for (final top in [0.0, 72.0, 144.0])
                      Positioned(
                          left: 0,
                          right: 0,
                          top: top,
                          child:
                              Divider(height: 1, color: context.colors.border)),
                    Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: 145,
                        child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (final p in series)
                                Expanded(
                                    child: Tooltip(
                                        triggerMode: TooltipTriggerMode.tap,
                                        message:
                                            '${p['etiqueta']}: Bs. ${fmtMoney(p['monto'])}',
                                        child: Semantics(
                                            label:
                                                '${p['etiqueta']}: ${fmtMoney(p['monto'])} bolivianos',
                                            child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 3),
                                                child: Align(
                                                    alignment:
                                                        Alignment.bottomCenter,
                                                    child: TweenAnimationBuilder<double>(
                                                        tween: Tween(
                                                            begin: 0,
                                                            end: maximum > 0
                                                                ? toDouble(p['monto']) /
                                                                    maximum *
                                                                    137
                                                                : 0),
                                                        duration: MediaQuery.disableAnimationsOf(context)
                                                            ? Duration.zero
                                                            : const Duration(
                                                                milliseconds: 420),
                                                        curve: Curves.easeOutCubic,
                                                        builder: (context, height, _) => Container(width: 40, height: height, decoration: BoxDecoration(color: context.colors.primaryInk, borderRadius: const BorderRadius.vertical(top: Radius.circular(5)))))))))),
                            ])),
                    for (var i = 0; i < series.length; i++)
                      if (i % math.max(1, (series.length / 5).ceil()) == 0)
                        Positioned(
                            left: (box.maxWidth / series.length * (i + .5) - 33)
                                .clamp(0, math.max(0, box.maxWidth - 66)),
                            top: 155,
                            width: 66,
                            child: Text('${series[i]['etiqueta']}',
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                style: TextStyle(
                                    fontSize: 10,
                                    color: context.colors.textSecondary))),
                  ]))),
      Text('Máximo del período: Bs. ${fmtMoney(maximum)}',
          style: TextStyle(color: context.colors.textSecondary, fontSize: 11)),
    ]);
  }
}
