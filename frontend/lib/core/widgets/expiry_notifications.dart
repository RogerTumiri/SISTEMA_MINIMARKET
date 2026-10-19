import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../network/dio_client.dart';
import '../network/business_revision.dart';
import '../theme/app_theme.dart';
import 'compact_date_picker.dart';

final expiryAlertsProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  ref.watch(businessRevisionProvider);
  final r = await ref.read(dioProvider).get('/inventario/vencimientos');
  return Map<String, dynamic>.from(r.data['data'] as Map);
});

class ExpiryNotifications extends ConsumerStatefulWidget {
  const ExpiryNotifications({super.key});
  @override ConsumerState<ExpiryNotifications> createState()=>_ExpiryNotificationsState();
}
class _ExpiryNotificationsState extends ConsumerState<ExpiryNotifications> {
  Timer? _refresh;
  @override void initState(){super.initState();_refresh=Timer.periodic(const Duration(minutes:1),(_){if(mounted)ref.invalidate(expiryAlertsProvider);});}
  @override void dispose(){_refresh?.cancel();super.dispose();}
  @override
  Widget build(BuildContext context) {
    final data = ref.watch(expiryAlertsProvider);
    final count = (data.asData?.value['lotes'] as List? ?? []).length;
    return IconButton(
        tooltip: count > 0 ? '$count lotes por revisar' : 'Vencimientos',
        icon: Badge(
            isLabelVisible: count > 0,
            label: Text('$count'),
            child: const Icon(Icons.notifications_none_rounded)),
        onPressed: () => showDialog(
            context: context,
            builder: (dialogContext) => AlertDialog(
                  title: const Text('Avisos de vencimiento'),
                  content: const SizedBox(
                      width: 480, height: 380, child: ExpiryAlertsList()),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Cerrar')),
                    FilledButton(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          context.go('/inventory');
                        },
                        child: const Text('Ver inventario'))
                  ],
                )));
  }
}

class ExpiryAlertsList extends ConsumerWidget {
  const ExpiryAlertsList({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(expiryAlertsProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('No se pudieron consultar los vencimientos.'),
                TextButton(
                    onPressed: () => ref.invalidate(expiryAlertsProvider),
                    child: const Text('Reintentar'))
              ])),
          data: (data) {
            final lots =
                List<Map<String, dynamic>>.from(data['lotes'] as List? ?? []);
            return ListView(padding: const EdgeInsets.all(12), children: [
              Text('Próximos 30 días',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              const Text(
                  'Retira primero los lotes que vencen antes. Revisa las existencias físicas antes de vender.'),
              const SizedBox(height: 16),
              if (lots.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                        'No hay lotes registrados próximos a vencer o vencidos con saldo.')),
              for (final l in lots)
                Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                            color: context.colors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: context.colors.border)),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${l['producto_nombre']}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 5),
                              Text(
                                  'Lote ${l['codigo']} · ${l['cantidad_disponible']} unidades'),
                              const SizedBox(height: 7),
                              Text(
                                  '${displayDate(l['fecha_vencimiento'] as String?)} · ${(l['dias_restantes'] as num) < 0 ? 'Vencido' : l['dias_restantes'] == 0 ? 'Vence hoy' : 'Vence en ${l['dias_restantes']} días'}',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: (l['dias_restantes'] as num) <= 0
                                          ? Theme.of(context).colorScheme.error
                                          : context.colors.primaryInk)),
                            ]))),
              if ((data['sin_fecha'] as num? ?? 0) > 0)
                Text(
                    '${data['sin_fecha']} lotes con saldo no tienen fecha. Complétala en Compras → Lotes recibidos para activar sus avisos.'),
              const SizedBox(height: 16),
              Text(
                  'Saldo por lotes: las salidas descuentan primero el vencimiento más cercano. Las entradas por conteo no crean fechas de vencimiento.',
                  style: TextStyle(
                      fontSize: 12, color: context.colors.textSecondary)),
            ]);
          });
}
