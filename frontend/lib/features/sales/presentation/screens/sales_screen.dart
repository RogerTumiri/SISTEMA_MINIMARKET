import 'jumbo_history_dialog.dart';
import '../../../../core/widgets/period_picker.dart';
import '../../../../core/widgets/product_ranking_chart.dart';
import '../../../reports/presentation/widgets/sales_report_panel.dart';
import '../../../../core/printing/receipt_printer.dart';
import 'package:dio/dio.dart' show Response;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/parsers.dart';
import '../../../../core/utils/date_range.dart';
import '../../../../core/utils/error_handler.dart';
import '../../../auth/models/auth_state.dart';
import '../../../auth/providers/auth_provider.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Período activo
// ─────────────────────────────────────────────────────────────────────────────
enum _Periodo { dia, semana, mes, anio, personalizado }

extension _PeriodoExt on _Periodo {
  DateTimeRange toRange() {
    final now = DateTime.now();
    switch (this) {
      case _Periodo.dia:
        return DateTimeRange(
            start: DateTime(now.year, now.month, now.day), end: now);
      case _Periodo.semana:
        final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
        return DateTimeRange(
            start:
                DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day),
            end: now);
      case _Periodo.mes:
        return DateTimeRange(start: DateTime(now.year, now.month, 1), end: now);
      case _Periodo.anio:
        return DateTimeRange(start: DateTime(now.year, 1, 1), end: now);
      case _Periodo.personalizado:
        return DateTimeRange(start: DateTime(now.year, now.month, 1), end: now);
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SalesScreen — pantalla unificada Ventas + Reportes
// ─────────────────────────────────────────────────────────────────────────────
class SalesScreen extends ConsumerStatefulWidget {
  const SalesScreen({super.key, this.reportsOnly = false});
  final bool reportsOnly;
  @override
  ConsumerState<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends ConsumerState<SalesScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool get _isAdmin {
    final auth = ref.read(authProvider);
    return auth is AuthAuthenticated && auth.user.isAdmin;
  }

  // Historial
  List<Map<String, dynamic>> _ventas = [];
  bool _loadingVentas = true;
  String? _historyError;
  int _totalVentas = 0;
  int _historyRequest = 0;
  int _reportRequest = 0;

  // Reportes
  Map<String, dynamic> _ventasData = {};
  Map<String, dynamic> _ganancias = {};
  // Mismo reporte del período de comparación (p. ej. el mismo tramo del mes anterior).
  Map<String, dynamic>? _previousData;
  bool _loadingReportes = false;

  // Ventas y reportes muestran solo ventas reales: las ventas de demostración
  // que existan en la base quedan fuera de todos los indicadores.
  static const String _origen = 'real';

  // Filtros compartidos
  _Periodo _periodo = _Periodo.mes;
  late DateTimeRange _rango;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
        length: widget.reportsOnly ? 1 : (_isAdmin ? 2 : 1), vsync: this);
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging) setState(() {});
    });
    _rango = _Periodo.mes.toRange();
    ref.listenManual(businessRevisionProvider, (_, __) => _reloadAll());
    if (widget.reportsOnly) {
      _loadReportes();
    } else {
      _loadHistorial();
      if (_isAdmin) _loadReportes();
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  // ── Aplicar período ────────────────────────────────────────────────────────
  void _applyPeriodo(_Periodo p) {
    setState(() {
      _periodo = p;
      _rango = p.toRange();
    });
    if (widget.reportsOnly) {
      _loadReportes();
    } else {
      _loadHistorial();
      if (_isAdmin) _loadReportes();
    }
  }

  Future<void> _pickDateRange() async {
    final picked = await showPeriodPicker(context, _rango);
    if (picked != null) {
      setState(() {
        _periodo = _Periodo.personalizado;
        _rango = picked;
      });
      if (widget.reportsOnly) {
        _loadReportes();
      } else {
        _loadHistorial();
        if (_isAdmin) _loadReportes();
      }
    }
  }

  // ── Cargar historial ───────────────────────────────────────────────────────
  Future<void> _loadHistorial() async {
    final request = ++_historyRequest;
    setState(() {
      _loadingVentas = true;
      _historyError = null;
    });
    try {
      final resp = await ref.read(dioProvider).get(
        ApiConstants.ventas,
        queryParameters: {
          'page': 1,
          'limit': 50,
          'desde': startOfDayUtc(_rango.start),
          'hasta': endOfDayUtc(_rango.end),
          'origen': _origen,
        },
      );
      if (!mounted || request != _historyRequest) return;
      setState(() {
        _ventas = List<Map<String, dynamic>>.from(resp.data['data'] as List);
        _totalVentas = toInt(resp.data['meta']?['total'] ?? _ventas.length);
        _loadingVentas = false;
      });
    } catch (_) {
      if (!mounted || request != _historyRequest) return;
      setState(() {
        _loadingVentas = false;
        _historyError = 'No se pudo cargar el historial. Intenta nuevamente.';
      });
    }
  }

  // ── Cargar reportes ────────────────────────────────────────────────────────
  Future<void> _loadReportes() async {
    if (!_isAdmin) return;
    final request = ++_reportRequest;
    setState(() => _loadingReportes = true);
    final dio = ref.read(dioProvider);
    final desde = startOfDayUtc(_rango.start);
    final hasta = endOfDayUtc(_rango.end);
    final previous = _previousRange();
    try {
      final responses = await Future.wait([
        dio.get('${ApiConstants.reportes}/ventas', queryParameters: {
          'desde': desde,
          'hasta': hasta,
          'origen': _origen
        }),
        // La comparación es opcional: si falla, el reporte se muestra igual.
        dio
            .get('${ApiConstants.reportes}/ventas', queryParameters: {
              'desde': startOfDayUtc(previous.start),
              'hasta': endOfDayUtc(previous.end),
              'origen': _origen
            })
            .then<Response?>((r) => r)
            .catchError((_) => null),
      ]);
      final response = responses[0]!;
      if (!mounted || request != _reportRequest) return;
      setState(() {
        _ventasData = (response.data['data'] as Map<String, dynamic>?) ?? {};
        _previousData = responses[1]?.data['data'] as Map<String, dynamic>?;
        _ganancias = (_ventasData['ganancias'] as Map<String, dynamic>?) ?? {};
        _loadingReportes = false;
      });
    } catch (_) {
      if (!mounted || request != _reportRequest) return;
      setState(() => _loadingReportes = false);
    }
  }

  void _reloadAll() {
    if (!mounted) return;
    if (_periodo != _Periodo.personalizado) _rango = _periodo.toRange();
    if (widget.reportsOnly) {
      _loadReportes();
    } else {
      _loadHistorial();
      if (_isAdmin) _loadReportes();
    }
  }

  /// Período con el que se comparan los indicadores.
  DateTimeRange _previousRange() {
    final s = _rango.start, e = _rango.end;
    final days = DateTime(e.year, e.month, e.day)
        .difference(DateTime(s.year, s.month, s.day))
        .inDays;
    DateTime clampDay(int y, int m, int d) =>
        DateTime(y, m, d.clamp(1, DateTime(y, m + 1, 0).day));
    final kind = _periodo == _Periodo.personalizado
        ? periodKindOf(_rango, DateTime.now())
        : null;
    if (_periodo == _Periodo.mes || kind == PeriodKind.mes) {
      return DateTimeRange(
          start: DateTime(s.year, s.month - 1, 1),
          end: clampDay(s.year, s.month - 1, e.day));
    }
    if (_periodo == _Periodo.anio || kind == PeriodKind.anio) {
      return DateTimeRange(
          start: DateTime(s.year - 1, 1, 1),
          end: clampDay(s.year - 1, e.month, e.day));
    }
    final shift = _periodo == _Periodo.semana ? 7 : days + 1;
    return DateTimeRange(
        start: DateTime(s.year, s.month, s.day - shift),
        end: DateTime(e.year, e.month, e.day - shift));
  }

  String get _comparisonLabel => switch (_periodo) {
        _Periodo.dia => 'vs. ayer',
        _Periodo.semana => 'vs. semana anterior',
        _Periodo.mes => 'vs. mismo tramo del mes anterior',
        _Periodo.anio => 'vs. mismo tramo del año anterior',
        _Periodo.personalizado => switch (
              periodKindOf(_rango, DateTime.now())) {
            PeriodKind.mes => 'vs. mes anterior',
            PeriodKind.anio => 'vs. año anterior',
            PeriodKind.dia => 'vs. día anterior',
            PeriodKind.rango => 'vs. período anterior',
          },
      };

  // ── Helpers ────────────────────────────────────────────────────────────────
  String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  String _rangoLabel() => _periodo == _Periodo.personalizado
      ? periodLabel(_rango)
      : '${_fmtDate(_rango.start)} — ${_fmtDate(_rango.end)}';

  // ─────────────────────────────────────────────────────────────────────────
  // BUILD
  // ─────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 600;
    return Scaffold(
      backgroundColor: context.colors.background,
      body: Column(children: [
        // ── Banda de tabs prominente ──────────────────────────────────────

        // ── Barra de filtros de período ───────────────────────────────────
        _PeriodBar(
          periodo: _periodo,
          rangoLabel: _rangoLabel(),
          onPeriodo: _applyPeriodo,
          onCustom: _pickDateRange,
          onReload: _reloadAll,
        ),
        if (!widget.reportsOnly && _isAdmin)
          TabBar(
            controller: _tabs,
            // En celular, pestañas de una línea (ícono al lado del texto).
            tabs: phone
                ? const [
                    Tab(
                        height: 40,
                        iconMargin: EdgeInsets.zero,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.receipt_long_outlined, size: 17),
                          SizedBox(width: 6),
                          Flexible(
                              child: Text('Historial',
                                  overflow: TextOverflow.ellipsis)),
                        ])),
                    Tab(
                        height: 40,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.bar_chart_rounded, size: 17),
                          SizedBox(width: 6),
                          Flexible(
                              child: Text('Gráficos',
                                  overflow: TextOverflow.ellipsis)),
                        ])),
                  ]
                : const [
                    Tab(
                        icon: Icon(Icons.receipt_long_outlined),
                        text: 'Historial'),
                    Tab(
                        icon: Icon(Icons.bar_chart_rounded),
                        text: 'Gráficos de ventas'),
                  ],
          ),
        if (_isAdmin)
          Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                  icon: const Icon(Icons.history),
                  label: const Text('Historial anterior'),
                  onPressed: () => showDialog(
                      context: context,
                      builder: (_) => JumboHistoryDialog(
                          desde: _rango.start, hasta: _rango.end)))),
        // ── Contenido de la tab activa ────────────────────────────────────
        if (_historyError != null && !widget.reportsOnly)
          Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                    child: Text(_historyError!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error))),
                TextButton(
                    onPressed: _loadHistorial, child: const Text('Reintentar')),
              ])),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              if (!widget.reportsOnly)
                _HistorialTab(
                  ventas: _ventas,
                  loading: _loadingVentas,
                  total: _totalVentas,
                  onReload: _reloadAll,
                ),
              if (_isAdmin)
                _ReportesTab(
                  ventasData: _ventasData,
                  previousData: _previousData,
                  comparisonLabel: _comparisonLabel,
                  ganancias: _ganancias,
                  origen: _origen,
                  loading: _loadingReportes,
                  desde: _rango.start,
                  hasta: _rango.end,
                  onReload: _reloadAll,
                  dioRef: ref,
                ),
            ],
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _TabStrip — Selector de tab muy visible con fondo azul y texto grande
// ─────────────────────────────────────────────────────────────────────────────
// ─────────────────────────────────────────────────────────────────────────────
// _PeriodBar — Filtros de período en franja blanca debajo de los tabs
// ─────────────────────────────────────────────────────────────────────────────
class _PeriodBar extends StatelessWidget {
  final _Periodo periodo;
  final String rangoLabel;
  final void Function(_Periodo) onPeriodo;
  final VoidCallback onCustom;
  final VoidCallback onReload;
  const _PeriodBar({
    required this.periodo,
    required this.rangoLabel,
    required this.onPeriodo,
    required this.onCustom,
    required this.onReload,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < 700) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
        child: Row(children: [
          Expanded(
              child: DropdownButtonFormField<_Periodo>(
            borderRadius: BorderRadius.circular(18),
            initialValue: periodo,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Período'),
            items: const [
              DropdownMenuItem(value: _Periodo.dia, child: Text('Hoy')),
              DropdownMenuItem(
                  value: _Periodo.semana, child: Text('Esta semana')),
              DropdownMenuItem(value: _Periodo.mes, child: Text('Este mes')),
              DropdownMenuItem(value: _Periodo.anio, child: Text('Este año')),
              DropdownMenuItem(
                  value: _Periodo.personalizado,
                  child: Text('Elegir día, mes o año')),
            ],
            onChanged: (value) {
              if (value == _Periodo.personalizado) {
                onCustom();
              } else if (value != null) {
                onPeriodo(value);
              }
            },
          )),
          IconButton(
              onPressed: onCustom,
              tooltip: 'Elegir día, mes, año o rango: $rangoLabel',
              icon: const Icon(Icons.date_range)),
          IconButton(
              onPressed: onReload,
              tooltip: 'Actualizar',
              icon: const Icon(Icons.refresh)),
        ]),
      );
    }
    return Container(
      color: context.colors.surface,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(children: [
        _chip(context, 'Día', _Periodo.dia),
        const SizedBox(width: 6),
        _chip(context, 'Semana', _Periodo.semana),
        const SizedBox(width: 6),
        _chip(context, 'Mes', _Periodo.mes),
        const SizedBox(width: 6),
        _chip(context, 'Año', _Periodo.anio),
        const Spacer(),
        // Personalizado
        GestureDetector(
          onTap: onCustom,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: periodo == _Periodo.personalizado
                  ? context.colors.primary50
                  : context.colors.background,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: periodo == _Periodo.personalizado
                    ? AppColors.primary
                    : context.colors.border,
              ),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.date_range_rounded,
                  size: 13,
                  color: periodo == _Periodo.personalizado
                      ? AppColors.primary
                      : context.colors.textHint),
              const SizedBox(width: 4),
              Text(
                  periodo == _Periodo.personalizado
                      ? rangoLabel
                      : 'Personalizado',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: periodo == _Periodo.personalizado
                        ? FontWeight.w700
                        : FontWeight.w400,
                    color: periodo == _Periodo.personalizado
                        ? AppColors.primary
                        : context.colors.textHint,
                  )),
            ]),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          icon: const Icon(Icons.refresh_rounded, size: 18),
          color: context.colors.textSecondary,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          onPressed: onReload,
          tooltip: 'Actualizar',
        ),
      ]),
    );
  }

  Widget _chip(BuildContext context, String label, _Periodo p) {
    final active = periodo == p;
    return GestureDetector(
      onTap: () => onPeriodo(p),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : context.colors.background,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? AppColors.primary : context.colors.border,
          ),
        ),
        child: Text(label,
            style: TextStyle(
              color: active ? Colors.white : context.colors.textSecondary,
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w400,
            )),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TAB 1 — Historial de Ventas
// ─────────────────────────────────────────────────────────────────────────────
class _HistorialTab extends ConsumerWidget {
  final List<Map<String, dynamic>> ventas;
  final bool loading;
  final int total;
  final VoidCallback onReload;

  const _HistorialTab({
    required this.ventas,
    required this.loading,
    required this.total,
    required this.onReload,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (loading) return const Center(child: CircularProgressIndicator());

    if (ventas.isEmpty) return _emptyState(context);

    final sold = <String, Map<String, dynamic>>{};
    for (final venta in ventas) {
      if (venta['estado'] != 'COMPLETADA') continue;
      for (final raw in venta['items'] as List? ?? const []) {
        final item = Map<String, dynamic>.from(raw as Map);
        final name = '${item['nombre_producto'] ?? 'Producto'}';
        final key = '${item['producto_id'] ?? name}';
        final product = sold.putIfAbsent(
            key,
            () => {
                  'producto_id': key,
                  'nombre': name,
                  'cantidad': 0.0,
                  'monto': 0.0,
                });
        product['cantidad'] =
            toDouble(product['cantidad']) + toDouble(item['cantidad']);
        product['monto'] =
            toDouble(product['monto']) + toDouble(item['subtotal']);
      }
    }

    return ListView(children: [
      // Barra de resumen rápido
      Container(
        color: context.colors.surface,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 8,
            children: [
              Text('$total ventas en el período seleccionado',
                  style: TextStyle(
                      color: context.colors.textSecondary, fontSize: 12)),
              Text(
                'Total mostrado: Bs. ${fmtMoney(ventas.fold<double>(0, (s, v) => s + toDouble(v['total'])))}',
                style: const TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13),
              ),
            ]),
      ),
      const Divider(height: 1),
      if (sold.isNotEmpty)
        Padding(
          padding:
              EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 10 : 16),
          child: ReportCard(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Productos más vendidos',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('Según las últimas ${ventas.length} ventas mostradas',
                  style: TextStyle(
                      color: context.colors.textSecondary, fontSize: 12)),
              const SizedBox(height: 18),
              ProductRankingChart(products: sold.values.toList(), limit: 3),
            ],
          )),
        ),
      for (final venta in ventas) ...[
        _VentaTile(venta: venta, onReload: onReload),
        const Divider(height: 1, indent: 72),
      ],
    ]);
  }

  Widget _emptyState(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.receipt_long_outlined,
              size: 64, color: context.colors.textHint.withValues(alpha: 0.5)),
          const SizedBox(height: 12),
          Text('Sin ventas en este período',
              style:
                  TextStyle(color: context.colors.textSecondary, fontSize: 15)),
          const SizedBox(height: 6),
          Text('Cambia el filtro de fecha para ver más resultados',
              style: TextStyle(color: context.colors.textHint, fontSize: 12)),
        ]),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// Tile individual de venta
// ─────────────────────────────────────────────────────────────────────────────
class _VentaTile extends ConsumerWidget {
  final Map<String, dynamic> venta;
  final VoidCallback onReload;
  const _VentaTile({required this.venta, required this.onReload});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = toDouble(venta['total']);
    final estado = venta['estado'] as String;
    final isAnulada = estado == 'ANULADA';
    final color = isAnulada ? AppColors.error : AppColors.primary;
    final fecha = venta['created_at']?.toString().substring(0, 16) ?? '';

    final phone = MediaQuery.sizeOf(context).width < 600;
    return ListTile(
      contentPadding: EdgeInsets.symmetric(
          horizontal: phone ? 12 : 16, vertical: phone ? 2 : 6),
      leading: Container(
        width: phone ? 36 : 44,
        height: phone ? 36 : 44,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          isAnulada ? Icons.cancel_outlined : Icons.receipt_long,
          color: color,
          size: phone ? 18 : 22,
        ),
      ),
      title: Text(
        venta['numero_recibo'] as String,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style:
            TextStyle(fontWeight: FontWeight.w600, fontSize: phone ? 13 : 14),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          '${venta['usuario']?['nombre_completo'] ?? '—'}  ·  $fecha',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: context.colors.textSecondary),
        ),
      ),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(
          'Bs. ${total.toStringAsFixed(2)}',
          style: TextStyle(
              fontWeight: FontWeight.bold, color: color, fontSize: 14),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(venta['es_simulada'] == true ? 'SIMULADA' : estado,
              style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                  color: color,
                  letterSpacing: 0.5)),
        ),
      ]),
      onTap: () => _showDetails(context, ref),
    );
  }

  void _showDetails(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        minChildSize: 0.45,
        expand: false,
        builder: (_, ctrl) => Container(
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child:
              _VentaDetail(venta: venta, onReload: onReload, scrollCtrl: ctrl),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Detalle de una venta (bottom sheet)
// ─────────────────────────────────────────────────────────────────────────────
class _VentaDetail extends ConsumerWidget {
  final Map<String, dynamic> venta;
  final VoidCallback onReload;
  final ScrollController scrollCtrl;
  const _VentaDetail(
      {required this.venta, required this.onReload, required this.scrollCtrl});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = venta['items'] as List? ?? [];
    final pagos = venta['pagos'] as List? ?? [];
    final estado = venta['estado'] as String;
    final isComp = estado == 'COMPLETADA';
    final auth = ref.watch(authProvider);
    final canCancel = isComp &&
        venta['es_simulada'] != true &&
        auth is AuthAuthenticated &&
        auth.user.isAdmin;

    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        // Handle
        Center(
            child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: context.colors.border,
                    borderRadius: BorderRadius.circular(2)))),
        const SizedBox(height: 16),

        // Header
        Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.receipt_long,
                color: AppColors.primary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('Detalle de Venta',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700)),
                Text(venta['numero_recibo'] as String,
                    style: TextStyle(
                        color: context.colors.textSecondary, fontSize: 13)),
              ])),
          IconButton(
            tooltip: 'Cerrar detalle',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ]),
        if (isComp) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _ActionBtn(
              icon: Icons.picture_as_pdf,
              label: 'Recibo',
              color: AppColors.primary,
              onTap: () => _exportReciboPDF(context, ref),
            ),
            if (canCancel)
              _ActionBtn(
                icon: Icons.cancel_outlined,
                label: 'Anular',
                color: AppColors.error,
                onTap: () => _anular(context, ref),
              ),
          ]),
        ],
        const SizedBox(height: 20),

        // Info general
        _SectionCard(children: [
          _Row('Vendedor', venta['usuario']?['nombre_completo'] ?? '—'),
          _Row('Fecha', venta['created_at']?.toString().substring(0, 19) ?? ''),
          _Row('Estado', estado),
          if (venta['es_simulada'] == true)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Text(
                    'DEMOSTRACIÓN: venta sintética, sin cobro real ni cambio del stock físico.',
                    style: TextStyle(fontWeight: FontWeight.w600))),
          if (venta['motivo_anulacion'] != null)
            _Row('Motivo anulación', venta['motivo_anulacion'].toString(),
                valueColor: AppColors.error),
        ]),
        const SizedBox(height: 12),

        // Productos
        const _SectionTitle('Productos'),
        const SizedBox(height: 6),
        _SectionCard(children: [
          ...items.map((i) {
            final item = i as Map<String, dynamic>;
            final cantidad = toDouble(item['cantidad']);
            final cantStr = cantidad == cantidad.roundToDouble()
                ? cantidad.toInt().toString()
                : cantidad.toStringAsFixed(2);
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(item['nombre_producto'] as String,
                          style: const TextStyle(
                              fontWeight: FontWeight.w500, fontSize: 13)),
                      Text(
                          '$cantStr × Bs. ${fmtMoney(item['precio_unitario'])}',
                          style: TextStyle(
                              color: context.colors.textSecondary,
                              fontSize: 12)),
                    ])),
                Text('Bs. ${fmtMoney(item['subtotal'])}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13)),
              ]),
            );
          }),
        ]),
        const SizedBox(height: 12),

        // Totales
        _SectionCard(children: [
          _Row('Subtotal', 'Bs. ${fmtMoney(venta['subtotal'])}'),
          if (toDouble(venta['descuento_monto']) > 0)
            _Row('Descuento', '− Bs. ${fmtMoney(venta['descuento_monto'])}',
                valueColor: AppColors.accentGreen),
          if (toDouble(venta['impuesto_monto']) > 0)
            _Row('Impuestos', 'Bs. ${fmtMoney(venta['impuesto_monto'])}'),
          const Divider(height: 16),
          _Row('TOTAL', 'Bs. ${fmtMoney(venta['total'])}',
              labelStyle:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              valueColor: AppColors.primary,
              valueBold: true,
              valueFontSize: 15),
        ]),
        const SizedBox(height: 12),

        // Pagos
        if (pagos.isNotEmpty) ...[
          const _SectionTitle('Método de Pago'),
          const SizedBox(height: 6),
          _SectionCard(
              children: pagos.map((p) {
            final pago = p as Map<String, dynamic>;
            return _Row(pago['metodo_pago'] as String,
                'Bs. ${fmtMoney(pago['monto'])}');
          }).toList()),
        ],
      ],
    );
  }

  Future<void> _exportReciboPDF(BuildContext context, WidgetRef ref) async {
    try {
      await printReceipt(context, ref.read(dioProvider), venta);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(friendlyError(e)), backgroundColor: AppColors.error));
      }
    }
  }

  Future<void> _anular(BuildContext context, WidgetRef ref) async {
    final auth = ref.read(authProvider);
    if (auth is! AuthAuthenticated || !auth.user.isAdmin) return;
    final ctrl = TextEditingController();
    final motivo = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Anular Venta'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
              labelText: 'Motivo de anulación', border: OutlineInputBorder()),
          maxLines: 2,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, ctrl.text),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: const Text('Anular'),
          ),
        ],
      ),
    );
    if (motivo != null && motivo.length >= 5) {
      try {
        await ref.read(dioProvider).post(
          '${ApiConstants.ventas}/${venta['id']}/anular',
          data: {'motivo': motivo},
        );
        if (context.mounted) {
          Navigator.pop(context);
          onReload();
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(friendlyError(e)),
              backgroundColor: AppColors.error));
        }
      }
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TAB 2 — Reportes de Ventas
// ─────────────────────────────────────────────────────────────────────────────
class _ReportesTab extends StatelessWidget {
  final Map<String, dynamic> ventasData, ganancias;
  final Map<String, dynamic>? previousData;
  final String comparisonLabel;
  final bool loading;
  final String origen;
  final DateTime desde, hasta;
  final VoidCallback onReload;
  final WidgetRef dioRef;
  const _ReportesTab(
      {required this.ventasData,
      required this.ganancias,
      this.previousData,
      this.comparisonLabel = 'vs. período anterior',
      this.origen = 'real',
      required this.loading,
      required this.desde,
      required this.hasta,
      required this.onReload,
      required this.dioRef});
  @override
  Widget build(BuildContext context) => SalesReportPanel(
      data: ventasData,
      profits: ganancias,
      previous: previousData,
      comparisonLabel: comparisonLabel,
      origen: origen,
      desde: desde,
      hasta: hasta,
      loading: loading);
}

class _ActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _ActionBtn(
      {required this.icon,
      required this.label,
      required this.color,
      required this.onTap});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        icon: Icon(icon, size: 15, color: color),
        label: Text(label, style: TextStyle(fontSize: 12, color: color)),
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: color.withValues(alpha: 0.5)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: Size.zero,
        ),
        onPressed: onTap,
      );
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);
  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 14,
          color: context.colors.textPrimary));
}

class _SectionCard extends StatelessWidget {
  final List<Widget> children;
  const _SectionCard({required this.children});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.colors.border),
        ),
        child: Column(children: children),
      );
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool valueBold;
  final double? valueFontSize;
  final TextStyle? labelStyle;

  const _Row(
    this.label,
    this.value, {
    this.valueColor,
    this.valueBold = false,
    this.valueFontSize,
    this.labelStyle,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Expanded(
              flex: 2,
              child: Text(label,
                  style: labelStyle ??
                      TextStyle(
                          color: context.colors.textSecondary, fontSize: 13))),
          const SizedBox(width: 12),
          Expanded(
              flex: 3,
              child: Text(value,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: valueColor ?? context.colors.textPrimary,
                    fontWeight: valueBold ? FontWeight.w700 : FontWeight.w500,
                    fontSize: valueFontSize ?? 13,
                  ))),
        ]),
      );
}
