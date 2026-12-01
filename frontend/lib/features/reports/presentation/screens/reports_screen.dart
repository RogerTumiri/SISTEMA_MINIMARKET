import '../../../../core/widgets/compact_date_picker.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/parsers.dart';
import '../../../../core/utils/date_range.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/utils/error_handler.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});
  @override ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  Map<String, dynamic> _ventasData = {};
  Map<String, dynamic> _invData = {};
  Map<String, dynamic> _ganancias = {};
  bool _loading = false;
  int _request = 0;
  DateTime _desde = DateTime.now().copyWith(day: 1);
  DateTime _hasta = DateTime.now();
  String _quickFilter = 'mes'; // dia, semana, mes

  @override
  void initState() {
    super.initState(); _tabs = TabController(length: 3, vsync: this);
    ref.listenManual(businessRevisionProvider, (_, __) => _load());
    _load();
  }

  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  void _setQuickFilter(String filter) {
    final now = DateTime.now();
    setState(() {
      _quickFilter = filter;
      switch (filter) {
        case 'dia':
          _desde = DateTime(now.year, now.month, now.day);
          _hasta = now;
          break;
        case 'semana':
          _desde = now.subtract(Duration(days: now.weekday - 1));
          _hasta = now;
          break;
        case 'mes':
          _desde = DateTime(now.year, now.month, 1);
          _hasta = now;
          break;
      }
    });
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final request = ++_request;
    setState(() => _loading = true);
    final dio = ref.read(dioProvider);
    final desde = startOfDayUtc(_desde);
    final hasta = endOfDayUtc(_hasta);
    try {
      final results = await Future.wait([
        dio.get('${ApiConstants.reportes}/ventas', queryParameters: {'desde': desde, 'hasta': hasta}),
        dio.get('${ApiConstants.reportes}/inventario'),
        dio.get('${ApiConstants.reportes}/ganancias', queryParameters: {'desde': desde, 'hasta': hasta}),
      ]);
      if (!mounted || request != _request) return;
      setState(() {
        _ventasData = (results[0].data['data'] as Map<String, dynamic>?) ?? {};
        _invData = (results[1].data['data'] as Map<String, dynamic>?) ?? {};
        _ganancias = (results[2].data['data'] as Map<String, dynamic>?) ?? {};
        _loading = false;
      });
    } catch (_) { if (mounted && request == _request) setState(() => _loading = false); }
  }

  @override
  Widget build(BuildContext context) {
    final resV = _ventasData['resumen'] as Map<String, dynamic>? ?? {};
    final resI = _invData['resumen'] as Map<String, dynamic>? ?? {};
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false, title: const Text('Reportes'),
        bottom: TabBar(controller: _tabs, indicatorColor: Colors.white, labelColor: Colors.white, unselectedLabelColor: Colors.white70,
          tabs: const [Tab(text: 'Ventas'), Tab(text: 'Inventario'), Tab(text: 'Ganancias')]),
        actions: [
          // Quick filter buttons
          _quickBtn('Día', 'dia'),
          _quickBtn('Semana', 'semana'),
          _quickBtn('Mes', 'mes'),
          const SizedBox(width: 4),
          TextButton.icon(icon: const Icon(Icons.calendar_today, color: Colors.white, size: 16),
            label: Text('${_fmtDate(_desde)} — ${_fmtDate(_hasta)}', style: const TextStyle(color: Colors.white, fontSize: 12)),
            onPressed: _pickDateRange),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh, color: Colors.white)),
        ]),
      body: _loading ? const Center(child: CircularProgressIndicator())
          : TabBarView(controller: _tabs, children: [_buildVentasTab(resV), _buildInventarioTab(resI), _buildGananciasTab()]),
    );
  }

  Widget _quickBtn(String label, String key) {
    final active = _quickFilter == key;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: TextButton(
        onPressed: () => _setQuickFilter(key),
        style: TextButton.styleFrom(
          backgroundColor: active ? Colors.white.withValues(alpha: 0.2) : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: Size.zero,
        ),
        child: Text(label, style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: active ? FontWeight.bold : FontWeight.normal)),
      ),
    );
  }

  Widget _buildVentasTab(Map<String, dynamic> resumen) {
    final topProductos = _ventasData['top_productos'] as List? ?? [];
    return ListView(padding: const EdgeInsets.all(16), children: [
      // Export buttons
      Row(children: [
        const Text('Reporte de Ventas', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const Spacer(),
        OutlinedButton.icon(
          icon: const Icon(Icons.picture_as_pdf, size: 16, color: AppColors.error),
          label: const Text('PDF', style: TextStyle(fontSize: 12)),
          onPressed: () => _exportVentasPDF(resumen, topProductos)),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.table_chart, size: 16, color: AppColors.accentGreen),
          label: const Text('Excel', style: TextStyle(fontSize: 12)),
          onPressed: _exportVentasExcel),
      ]),
      const SizedBox(height: 12),
      GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 1.6, children: [
        _MetricCard('Total Ventas', '${resumen['total_ventas'] ?? 0}', Icons.shopping_bag_outlined, AppColors.primary),
        _MetricCard('Monto Total', 'Bs. ${_fmt(resumen['monto_total'])}', Icons.attach_money, AppColors.secondary),
        _MetricCard('Ticket Prom.', 'Bs. ${_fmt(resumen['ticket_promedio'])}', Icons.receipt_long, AppColors.accent),
      ]),
      const SizedBox(height: 20),
      if ((resumen['por_metodo_pago'] as Map?)?.isNotEmpty == true) ...[
        const Text('Por Método de Pago', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        const SizedBox(height: 8),
        ...(resumen['por_metodo_pago'] as Map).entries.map((e) => Card(child: ListTile(
          title: Text(e.key as String),
          trailing: Text('Bs. ${_fmt(e.value)}', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary))))),
        const SizedBox(height: 16),
      ],
      if (topProductos.isNotEmpty) ...[
        const Text('Top Productos', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        const SizedBox(height: 8),
        ...topProductos.take(10).map((p) {
          final prod = p as Map<String, dynamic>;
          final nombre = prod['nombre_producto'] ?? prod['nombre'] ?? '';
          final cantidad = toDouble(prod['total_cantidad'] ?? prod['cantidad']);
          final monto = toDouble(prod['total_monto'] ?? prod['monto']);
          return Card(child: ListTile(
            title: Text(nombre.toString()),
            subtitle: Text('${cantidad.toStringAsFixed(cantidad == cantidad.roundToDouble() ? 0 : 2)} unidades'),
            trailing: Text('Bs. ${fmtMoney(monto)}', style: const TextStyle(fontWeight: FontWeight.bold))));
        }),
      ],
    ]);
  }

  Widget _buildInventarioTab(Map<String, dynamic> resumen) {
    final criticos = _invData['productos_criticos'] as List? ?? [];
    return ListView(padding: const EdgeInsets.all(16), children: [
      GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 1.6, children: [
        _MetricCard('Total Prod.', '${resumen['total_productos'] ?? 0}', Icons.category_outlined, AppColors.primary),
        _MetricCard('Valor Invt.', 'Bs. ${_fmt(resumen['valor_total_inventario'])}', Icons.account_balance_wallet, AppColors.secondary),
        _MetricCard('Bajo Mínimo', '${resumen['productos_bajo_minimo'] ?? 0}', Icons.warning_amber_outlined, AppColors.warning),
        _MetricCard('Sin Stock', '${resumen['productos_sin_stock'] ?? 0}', Icons.remove_shopping_cart, AppColors.error),
      ]),
      const SizedBox(height: 16),
      if (criticos.isNotEmpty) ...[
        const Text('Productos Críticos', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        const SizedBox(height: 8),
        ...criticos.map((p) {
          final prod = p as Map<String, dynamic>;
          final est = prod['estado'] as String? ?? 'BAJO';
          final c = est == 'CRITICO' || est == 'SIN_STOCK' ? AppColors.error : AppColors.warning;
          return Card(child: ListTile(leading: Icon(Icons.warning_outlined, color: c),
            title: Text(prod['nombre'] as String? ?? ''),
            subtitle: Text('Stock: ${fmtQuantity(prod['stock_actual'])} / Mín: ${fmtQuantity(prod['stock_minimo'])}'),
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
              child: Text(est, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.bold)))));
        }),
      ],
    ]);
  }

  Widget _buildGananciasTab() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 1.6, children: [
        _MetricCard('Ventas Total', 'Bs. ${_fmt(_ganancias['ventas_total'])}', Icons.trending_up, AppColors.primary),
        _MetricCard('Costo Total', 'Bs. ${_fmt(_ganancias['costo_total'])}', Icons.trending_down, AppColors.error),
        _MetricCard('Ganancia Bruta', 'Bs. ${_fmt(_ganancias['ganancia_bruta'])}', Icons.savings_outlined, AppColors.success),
        _MetricCard('Margen %', '${_ganancias['margen_porcentaje'] ?? 0}%', Icons.percent_outlined, AppColors.secondary),
      ]),
    ]);
  }

  // ── Exportar PDF ──
  Future<void> _exportVentasPDF(Map<String, dynamic> resumen, List topProductos) async {
    try {
      final pdf = pw.Document();
      pdf.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        build: (ctx) => [
          pw.Header(level: 0, child: pw.Text('Reporte de Ventas', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold))),
          pw.Text('Período: ${_fmtDate(_desde)} — ${_fmtDate(_hasta)}', style: const pw.TextStyle(fontSize: 12)),
          pw.SizedBox(height: 16),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('Total Ventas: ${resumen['total_ventas'] ?? 0}'),
            pw.Text('Monto Total: Bs. ${_fmt(resumen['monto_total'])}'),
            pw.Text('Ticket Promedio: Bs. ${_fmt(resumen['ticket_promedio'])}'),
          ]),
          pw.SizedBox(height: 16),
          if (topProductos.isNotEmpty) ...[
            pw.Text('Top Productos', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            pw.TableHelper.fromTextArray(
              headers: ['Producto', 'Cantidad', 'Monto (Bs.)'],
              data: topProductos.take(20).map((p) {
                final prod = p as Map<String, dynamic>;
                return [
                  (prod['nombre_producto'] ?? prod['nombre'] ?? '').toString(),
                  fmtMoney(prod['total_cantidad'] ?? prod['cantidad']),
                  fmtMoney(prod['total_monto'] ?? prod['monto']),
                ];
              }).toList(),
            ),
          ],
        ],
      ));
      await Printing.layoutPdf(onLayout: (_) => pdf.save());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    }
  }

  // ── Exportar Excel (descarga desde backend) ──
  Future<void> _exportVentasExcel() async {
    try {
      final dio = ref.read(dioProvider);
      final desde = startOfDayUtc(_desde);
      final hasta = endOfDayUtc(_hasta);
      final resp = await dio.get('${ApiConstants.reportes}/ventas/export-excel',
        queryParameters: {'desde': desde, 'hasta': hasta},
        options: Options(responseType: ResponseType.bytes));
      final bytes = Uint8List.fromList(resp.data as List<int>);
      await Printing.sharePdf(bytes: bytes, filename: 'reporte-ventas.xlsx');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    }
  }

  Future<void> _pickDateRange() async {
    final picked = await showCompactDateRangePicker(context, DateTimeRange(start: _desde, end: _hasta));
    if (picked != null) { setState(() { _desde = picked.start; _hasta = picked.end; _quickFilter = ''; }); _load(); }
  }

  String _fmtDate(DateTime d) => '${d.day}/${d.month}/${d.year}';
  String _fmt(dynamic v) => fmtMoney(v);
}

class _MetricCard extends StatelessWidget {
  final String title, value; final IconData icon; final Color color;
  const _MetricCard(this.title, this.value, this.icon, this.color);
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(icon, color: color, size: 20), const SizedBox(height: 6),
      Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
      Text(title, style:  TextStyle(fontSize: 11, color: context.colors.textSecondary)),
    ])));
}
