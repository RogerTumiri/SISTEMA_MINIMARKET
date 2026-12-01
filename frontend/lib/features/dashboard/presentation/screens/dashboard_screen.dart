import '../../../../core/utils/parsers.dart';
import '../../../../core/widgets/product_ranking_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/soft_ui.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../auth/models/auth_state.dart';

final dashboardDataProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  ref.watch(businessRevisionProvider);
  final dio = ref.watch(dioProvider);
  final auth = ref.watch(authProvider);
  final isAdmin = auth is AuthAuthenticated && auth.user.isAdmin;
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day);
  final end = DateTime(now.year, now.month, now.day + 1)
      .subtract(const Duration(milliseconds: 1));
  final results = await Future.wait([
    dio.get('${ApiConstants.cajas}/activa'),
    if (isAdmin)
      dio.get('${ApiConstants.reportes}/ventas', queryParameters: {
        'desde': start.toUtc().toIso8601String(),
        'hasta': end.toUtc().toIso8601String(),
      }),
    if (isAdmin) dio.get('${ApiConstants.reportes}/inventario'),
  ]);
  return {
    'cajaActiva': results[0].data['data'],
    if (isAdmin) 'ventas': results[1].data['data'],
    if (isAdmin) 'inventario': results[2].data['data'],
  };
});

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key, this.today});
  final DateTime? today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final user = auth is AuthAuthenticated ? auth.user : null;
    final data = ref.watch(dashboardDataProvider);
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 600;
      return RefreshIndicator(
        onRefresh: () => ref.refresh(dashboardDataProvider.future),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.all(compact ? 12 : 28),
          child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SoftPill(
                          'RESUMEN DEL DÍA · ${_formatDate(today ?? DateTime.now())}',
                          dense: true,
                          icon: Icons.calendar_today_rounded,
                          color: context.colors.primaryInk),
                      SizedBox(height: compact ? 10 : 14),
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(
                                      'Hola, ${user?.nombreCompleto.split(' ').first ?? 'Usuario'}',
                                      style: TextStyle(
                                          fontSize: compact ? 21 : 36,
                                          fontWeight: FontWeight.w900,
                                          color: context.colors.textPrimary,
                                          letterSpacing: -1)),
                                  SizedBox(height: compact ? 2 : 6),
                                  Text('Así va tu negocio hoy.',
                                      style: TextStyle(
                                          color: context.colors.textSecondary,
                                          fontSize: compact ? 12.5 : 14)),
                                ])),
                            // Botón redondo flotante, como la campana de la referencia.
                            DecoratedBox(
                                decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: softShadows(context)),
                                child: IconButton.filledTonal(
                                    tooltip: 'Actualizar resumen',
                                    style: IconButton.styleFrom(
                                        backgroundColor: context.colors.surface,
                                        foregroundColor:
                                            context.colors.primaryInk,
                                        shape: const CircleBorder(),
                                        fixedSize: Size(compact ? 40 : 52,
                                            compact ? 40 : 52)),
                                    onPressed: () =>
                                        ref.invalidate(dashboardDataProvider),
                                    icon: Icon(Icons.refresh_rounded,
                                        size: compact ? 20 : 24))),
                          ]),
                      SizedBox(height: compact ? 14 : 28),
                      data.when(
                        loading: () => const SizedBox(
                            height: 240,
                            child: Center(child: CircularProgressIndicator())),
                        error: (_, __) => _Panel(
                            title: 'No pudimos cargar el resumen',
                            subtitle:
                                'Comprueba la conexión e intenta nuevamente.',
                            child: Align(
                                alignment: Alignment.centerLeft,
                                child: OutlinedButton.icon(
                                    onPressed: () =>
                                        ref.invalidate(dashboardDataProvider),
                                    icon: const Icon(Icons.refresh),
                                    label: const Text('Reintentar')))),
                        data: (value) => _content(
                            context, value, user?.isAdmin ?? false,
                            compact: compact),
                      ),
                    ]),
              )),
        ),
      );
    });
  }

  Widget _content(BuildContext context, Map<String, dynamic> data, bool isAdmin,
      {bool compact = false}) {
    final sales = data['ventas'] as Map<String, dynamic>? ?? {};
    final inventory = data['inventario'] as Map<String, dynamic>? ?? {};
    final totals = sales['resumen'] as Map<String, dynamic>? ?? {};
    final stock = inventory['resumen'] as Map<String, dynamic>? ?? {};
    final cash = data['cajaActiva'] as Map<String, dynamic>?;
    final critical = inventory['productos_criticos'] as List? ?? [];
    final top = sales['top_productos'] as List? ?? [];
    final cards = [
      if (isAdmin) ...[
        _KpiCard(
            key: const Key('kpi-ventas-hoy'),
            title: 'Ventas de hoy',
            value: 'Bs. ${_fmt(totals['monto_total'])}',
            description: '${totals['total_ventas'] ?? 0} ventas completadas',
            icon: Icons.point_of_sale_rounded,
            compact: compact,
            tone: _Tone.blue),
        _KpiCard(
            key: const Key('kpi-ticket-promedio'),
            title: 'Ticket promedio',
            value: 'Bs. ${_fmt(totals['ticket_promedio'])}',
            description: 'Promedio por venta de hoy',
            icon: Icons.trending_up_rounded,
            compact: compact,
            tone: _Tone.amber),
        _KpiCard(
            key: const Key('kpi-stock-reponer'),
            title: 'Stock por reponer',
            value: '${stock['productos_bajo_minimo'] ?? 0}',
            description: 'Productos en el mínimo o por debajo',
            icon: Icons.inventory_2_rounded,
            compact: compact,
            tone: _Tone.orange),
      ],
      _KpiCard(
          key: const Key('kpi-mi-caja'),
          title: 'Mi caja',
          value: cash == null ? 'Cerrada' : 'Abierta',
          description: cash == null
              ? 'Abre una caja para comenzar'
              : 'Apertura: Bs. ${_fmt(cash['monto_apertura'])}',
          icon: cash == null
              ? Icons.lock_outline_rounded
              : Icons.lock_open_rounded,
          compact: compact,
          tone: cash == null ? _Tone.slate : _Tone.green),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LayoutBuilder(builder: (_, box) {
        // En celular siempre 2 × 2: las cuatro tarjetas se ven sin desplazarse.
        final gap = compact ? 10.0 : 22.0;
        final columns = box.maxWidth >= 1060
            ? 4
            : box.maxWidth >= (compact ? 260 : 340)
                ? 2
                : 1;
        // Filas de igual altura, como una cuadrícula.
        final rows = <Widget>[
          for (var i = 0; i < cards.length; i += columns)
            IntrinsicHeight(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  for (var j = 0; j < columns; j++) ...[
                    if (j > 0) SizedBox(width: gap),
                    Expanded(
                        child: i + j < cards.length
                            ? cards[i + j]
                            : const SizedBox()),
                  ],
                ])),
        ];
        return Column(children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) SizedBox(height: gap),
            rows[r],
          ],
        ]);
      }),
      if (isAdmin) ...[
        SizedBox(height: compact ? 14 : 28),
        LayoutBuilder(builder: (_, box) {
          final panels = [
            _Panel(
                compact: compact,
                title: 'Atención al inventario',
                subtitle: 'Productos que necesitan reposición',
                child: critical.isEmpty
                    ? const _EmptySection(
                        icon: Icons.task_alt_rounded,
                        title: 'Sin alertas de stock',
                        description:
                            'Aquí verás los productos que alcancen su stock mínimo.')
                    : Column(
                        children: critical
                            .take(5)
                            .map((p) => _DataRow(
                                title: '${p['nombre']}',
                                detail:
                                    'Mínimo: ${fmtQuantity(p['stock_minimo'])}',
                                value: '${fmtQuantity(p['stock_actual'])} uds.',
                                warning: true))
                            .toList())),
            _Panel(
                compact: compact,
                title: 'Top 5 productos de hoy',
                subtitle: 'Por importe vendido · Ventas completadas',
                child: top.isEmpty
                    ? const _EmptySection(
                        icon: Icons.bar_chart_rounded,
                        title: 'Aún no hay ventas hoy',
                        description:
                            'Tu primera venta dará inicio al resumen del día.')
                    : ProductRankingChart(
                        products: List<Map<String, dynamic>>.from(top),
                        limit: 5)),
          ];
          if (box.maxWidth < 760) {
            return Column(children: [
              panels[0],
              SizedBox(height: compact ? 12 : 22),
              panels[1]
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: panels[0]),
            const SizedBox(width: 22),
            Expanded(child: panels[1]),
          ]);
        }),
      ],
    ]);
  }

  String _formatDate(DateTime d) {
    const months = [
      'ENE',
      'FEB',
      'MAR',
      'ABR',
      'MAY',
      'JUN',
      'JUL',
      'AGO',
      'SEP',
      'OCT',
      'NOV',
      'DIC'
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  static String _fmt(dynamic value) =>
      (double.tryParse('$value') ?? 0).toStringAsFixed(2);
}

/// Color de acento de un indicador: más vivo en oscuro, más profundo en claro
/// (así el ícono mantiene contraste sobre ambos fondos).
class _Tone {
  const _Tone(this.light, this.dark);
  final Color light, dark;
  static const blue = _Tone(Color(0xFF2563EB), Color(0xFF60A5FA));
  static const amber = _Tone(Color(0xFFB7791F), Color(0xFFFACC15));
  static const orange = _Tone(Color(0xFFEA580C), Color(0xFFFB923C));
  static const green = _Tone(Color(0xFF16A34A), Color(0xFF4ADE80));
  static const slate = _Tone(Color(0xFF64748B), Color(0xFF94A3B8));
}

/// Indicador sobrio: tarjeta neutra con borde fino, ícono en un cuadro de
/// tinte suave arriba, la cifra grande y debajo su nombre y detalle. El color
/// queda solo en el ícono.
class _KpiCard extends StatelessWidget {
  const _KpiCard(
      {super.key,
      required this.title,
      required this.value,
      required this.description,
      required this.icon,
      required this.tone,
      this.compact = false});
  final String title, value, description;
  final IconData icon;
  final _Tone tone;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = colors.dark ? tone.dark : tone.light;
    final box = compact ? 34.0 : 44.0;
    return Container(
        padding: EdgeInsets.all(compact ? 14 : 22),
        decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(compact ? 16 : 20),
            border: Border.all(
                color: colors.dark
                    ? colors.border.withValues(alpha: .8)
                    : colors.border)),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                  width: box,
                  height: box,
                  decoration: BoxDecoration(
                      color: accent.withValues(alpha: colors.dark ? .16 : .12),
                      borderRadius: BorderRadius.circular(compact ? 10 : 12)),
                  child: Icon(icon, color: accent, size: compact ? 18 : 22)),
              SizedBox(height: compact ? 14 : 26),
              FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value,
                      maxLines: 1,
                      style: TextStyle(
                          fontSize: compact ? 20 : 28,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: compact ? -.3 : -.5,
                          color: colors.textPrimary))),
              SizedBox(height: compact ? 3 : 4),
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: compact ? 12.5 : 14,
                      fontWeight: FontWeight.w500,
                      letterSpacing: .2,
                      color: colors.textSecondary)),
              SizedBox(height: compact ? 2 : 3),
              Text(description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: compact ? 10.5 : 12,
                      height: 1.3,
                      color: colors.textHint)),
            ]));
  }
}

class _Panel extends StatelessWidget {
  const _Panel(
      {required this.title,
      required this.subtitle,
      required this.child,
      this.compact = false});
  final String title, subtitle;
  final Widget child;
  final bool compact;
  @override
  Widget build(BuildContext context) => SizedBox(
      width: double.infinity,
      child: SoftCard(
        radius: compact ? 18 : 24,
        padding: EdgeInsets.all(compact ? 14 : 26),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: TextStyle(
                  fontSize: compact ? 15 : 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.2)),
          const SizedBox(height: 4),
          Text(subtitle,
              style: TextStyle(
                  fontSize: 12.5, color: context.colors.textSecondary)),
          SizedBox(height: compact ? 10 : 20),
          child,
        ]),
      ));
}

class _EmptySection extends StatelessWidget {
  const _EmptySection(
      {required this.icon, required this.title, required this.description});
  final IconData icon;
  final String title, description;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(children: [
              SoftIconBadge(icon, color: AppColors.secondary, size: 54),
              const SizedBox(height: 16),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 14.5)),
              const SizedBox(height: 6),
              Text(description,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12, color: context.colors.textSecondary)),
            ])),
      );
}

/// Fila de lista con ícono circular a la izquierda y valor en píldora.
class _DataRow extends StatelessWidget {
  const _DataRow(
      {required this.title,
      required this.detail,
      required this.value,
      this.warning = false});
  final String title, detail, value;
  final bool warning;
  @override
  Widget build(BuildContext context) {
    final accent =
        warning ? const Color(0xFFE5892C) : context.colors.primaryInk;
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                  color: accent.withValues(alpha: .13), shape: BoxShape.circle),
              child: Icon(
                  warning
                      ? Icons.inventory_2_outlined
                      : Icons.shopping_bag_outlined,
                  size: 20,
                  color: accent)),
          const SizedBox(width: 14),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(detail,
                    style: TextStyle(
                        fontSize: 12, color: context.colors.textSecondary)),
              ])),
          const SizedBox(width: 12),
          SoftPill(value, dense: true, color: accent),
        ]));
  }
}
