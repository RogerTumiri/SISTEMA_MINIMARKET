import '../../../../core/widgets/product_ranking_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/business_revision.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/theme/app_theme.dart';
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
          padding: EdgeInsets.all(compact ? 16 : 28),
          child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          'RESUMEN DEL DÍA · ${_formatDate(today ?? DateTime.now())}',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                              color: context.colors.textSecondary)),
                      const SizedBox(height: 10),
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
                                          fontSize: compact ? 25 : 30,
                                          fontWeight: FontWeight.w800,
                                          color: context.colors.textPrimary,
                                          letterSpacing: -0.7)),
                                  const SizedBox(height: 6),
                                  Text('Así va tu negocio hoy.',
                                      style: TextStyle(
                                          color: context.colors.textSecondary,
                                          fontSize: 14)),
                                ])),
                            IconButton.filledTonal(
                                tooltip: 'Actualizar resumen',
                                onPressed: () =>
                                    ref.invalidate(dashboardDataProvider),
                                icon: const Icon(Icons.refresh_rounded)),
                          ]),
                      const SizedBox(height: 24),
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
                        data: (value) =>
                            _content(context, value, user?.isAdmin ?? false),
                      ),
                    ]),
              )),
        ),
      );
    });
  }

  Widget _content(
      BuildContext context, Map<String, dynamic> data, bool isAdmin) {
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
            title: 'Ventas de hoy',
            value: 'Bs. ${_fmt(totals['monto_total'])}',
            description: '${totals['total_ventas'] ?? 0} ventas completadas',
            icon: Icons.payments_outlined,
            featured: true),
        _KpiCard(
            title: 'Ticket promedio',
            value: 'Bs. ${_fmt(totals['ticket_promedio'])}',
            description: 'Promedio por venta de hoy',
            icon: Icons.trending_up_rounded),
        _KpiCard(
            title: 'Stock por reponer',
            value: '${stock['productos_bajo_minimo'] ?? 0}',
            description: 'Productos en el mínimo o por debajo',
            icon: Icons.inventory_2_outlined,
            color: critical.isEmpty
                ? AppColors.primary700
                : const Color(0xFFB45309)),
      ],
      _KpiCard(
          title: 'Mi caja',
          value: cash == null ? 'Cerrada' : 'Abierta',
          description: cash == null
              ? 'Abre una caja para comenzar'
              : 'Apertura: Bs. ${_fmt(cash['monto_apertura'])}',
          icon: cash == null
              ? Icons.lock_outline_rounded
              : Icons.lock_open_rounded,
          color: cash == null
              ? context.colors.textSecondary
              : const Color(0xFF14804A)),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LayoutBuilder(builder: (_, box) {
        final columns = box.maxWidth >= 1060
            ? 4
            : box.maxWidth >= 340
                ? 2
                : 1;
        final width = (box.maxWidth - (columns - 1) * 16) / columns;
        return Wrap(
            spacing: 16,
            runSpacing: 16,
            children: cards
                .map((card) => SizedBox(width: width, child: card))
                .toList());
      }),
      const SizedBox(height: 24),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: context.colors.primary50,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.colors.primary100)),
        child: LayoutBuilder(builder: (_, box) {
          final label =
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                cash == null
                    ? 'Todo listo para una nueva jornada'
                    : 'Continúa con tu próxima venta',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: context.colors.dark
                        ? context.colors.primaryInk
                        : AppColors.primary900)),
            const SizedBox(height: 6),
            Text(
                cash == null
                    ? 'Abre tu caja y registra las ventas del negocio.'
                    : 'Busca un producto, agrégalo al carrito y cobra.',
                style: TextStyle(
                    fontSize: 13, color: context.colors.textSecondary)),
          ]);
          final action = FilledButton.icon(
              onPressed: () => context.go('/pos'),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: Text(cash == null ? 'Abrir caja' : 'Nueva venta'));
          if (box.maxWidth < 620) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [label, const SizedBox(height: 16), action]);
          }
          return Row(children: [
            Expanded(child: label),
            const SizedBox(width: 24),
            action
          ]);
        }),
      ),
      if (isAdmin) ...[
        const SizedBox(height: 24),
        LayoutBuilder(builder: (_, box) {
          final panels = [
            _Panel(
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
                                detail: 'Mínimo: ${p['stock_minimo']}',
                                value: '${p['stock_actual']} uds.',
                                warning: true))
                            .toList())),
            _Panel(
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
            return Column(
                children: [panels[0], const SizedBox(height: 16), panels[1]]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: panels[0]),
            const SizedBox(width: 20),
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

class _KpiCard extends StatelessWidget {
  const _KpiCard(
      {required this.title,
      required this.value,
      required this.description,
      required this.icon,
      this.featured = false,
      this.color = AppColors.primary700});
  final String title, value, description;
  final IconData icon;
  final bool featured;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 184),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: featured ? AppColors.primary700 : context.colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color:
                    featured ? AppColors.primary700 : context.colors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: featured
                            ? Colors.white
                            : context.colors.textSecondary))),
            const SizedBox(width: 8),
            Icon(icon,
                size: 23,
                color: featured
                    ? Colors.white
                    : color == AppColors.primary700
                        ? context.colors.primaryInk
                        : color),
          ]),
          const SizedBox(height: 28),
          Text(value,
              style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: featured ? Colors.white : context.colors.textPrimary)),
          const SizedBox(height: 8),
          Text(description,
              style: TextStyle(
                  fontSize: 12,
                  color:
                      featured ? Colors.white : context.colors.textSecondary)),
        ]),
      );
}

class _Panel extends StatelessWidget {
  const _Panel(
      {required this.title, required this.subtitle, required this.child});
  final String title, subtitle;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.colors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(subtitle,
              style:
                  TextStyle(fontSize: 12, color: context.colors.textSecondary)),
          const SizedBox(height: 18),
          child,
        ]),
      );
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
              CircleAvatar(
                  radius: 26,
                  backgroundColor: context.colors.background,
                  child: Icon(icon,
                      color: context.colors.textSecondary, size: 26)),
              const SizedBox(height: 14),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 14)),
              const SizedBox(height: 8),
              Text(description,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12, color: context.colors.textSecondary)),
            ])),
      );
}

class _DataRow extends StatelessWidget {
  const _DataRow(
      {required this.title,
      required this.detail,
      required this.value,
      this.warning = false});
  final String title, detail, value;
  final bool warning;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(detail,
                    style: TextStyle(
                        fontSize: 12, color: context.colors.textSecondary)),
              ])),
          const SizedBox(width: 12),
          Text(value,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: warning
                      ? const Color(0xFFB45309)
                      : context.colors.primaryInk)),
        ]),
      );
}
