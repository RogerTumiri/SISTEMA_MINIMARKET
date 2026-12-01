import 'package:flutter/material.dart';

/// Necesidad de inventario de un producto. No calcula nada propio: traduce
/// `reposicion.prioridad`, que el servicio de predicción obtiene con
/// `replenishment_plan` (ia_service/app/services/replenishment_service.py):
///
/// * urgente    → hay que comprar y el stock está en o bajo la reserva mínima,
///                o alcanza para 7 días o menos.
/// * planificar → hay que comprar, pero el stock cubre más de 7 días.
/// * suficiente → no hace falta comprar (cantidad sugerida 0).
/// * requiere_revision, o sin pronóstico → faltan datos (conteo físico, stock
///   mínimo o ventas recientes) para calcular una compra confiable.
///
/// Demanda y Recompra usan esta misma función, por eso un producto nunca puede
/// aparecer con estados distintos en las dos pestañas.
enum InventoryNeed { reponer, planificar, suficiente, sinDatos }

InventoryNeed inventoryNeed(Map<String, dynamic> product) {
  final plan = product['reposicion'];
  final predictions = product['predicciones'];
  if (plan is! Map || predictions is! Map || predictions.isEmpty) {
    return InventoryNeed.sinDatos;
  }
  return switch (plan['prioridad']) {
    'urgente' => InventoryNeed.reponer,
    'planificar' => InventoryNeed.planificar,
    'suficiente' => InventoryNeed.suficiente,
    _ => InventoryNeed.sinDatos,
  };
}

extension InventoryNeedText on InventoryNeed {
  /// Nombre en la pestaña Demanda (y en la insignia de cada tarjeta).
  String get label => switch (this) {
        InventoryNeed.reponer => 'Reponer pronto',
        InventoryNeed.planificar => 'Planificar compra',
        InventoryNeed.suficiente => 'Stock suficiente',
        InventoryNeed.sinDatos => 'Sin datos suficientes',
      };

  /// Nombre en la pestaña Recompra: mismo estado, dicho desde la compra.
  String get purchaseLabel =>
      this == InventoryNeed.suficiente ? 'Sin necesidad de recompra' : label;

  String get rule => switch (this) {
        InventoryNeed.reponer =>
          'Hay que comprar: el stock está en la reserva mínima o alcanza para 7 días o menos.',
        InventoryNeed.planificar =>
          'Hay que comprar, pero el stock aún cubre más de 7 días.',
        InventoryNeed.suficiente =>
          'El stock cubre la venta estimada de 30 días y la reserva mínima.',
        InventoryNeed.sinDatos =>
          'Falta el conteo físico, el stock mínimo o ventas recientes para calcular una compra.',
      };

  Color get color => switch (this) {
        InventoryNeed.reponer => const Color(0xFFEF6C54),
        InventoryNeed.planificar => const Color(0xFFE5A62C),
        InventoryNeed.suficiente => const Color(0xFF27AE85),
        InventoryNeed.sinDatos => const Color(0xFF8A96AB),
      };

  IconData get icon => switch (this) {
        InventoryNeed.reponer => Icons.priority_high_rounded,
        InventoryNeed.planificar => Icons.event_note_rounded,
        InventoryNeed.suficiente => Icons.check_circle_outline_rounded,
        InventoryNeed.sinDatos => Icons.help_outline_rounded,
      };

  int get rank => index;
}
