import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../utils/parsers.dart';

/// A short, finite animation that follows the device's reduced motion setting.
class AnimatedChartProgress extends StatelessWidget {
  const AnimatedChartProgress(
      {super.key, required this.value, this.height = 7});
  final double value, height;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0, 1)),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (context, progress, _) => ClipRRect(
          borderRadius: BorderRadius.circular(height),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: height,
            color: context.colors.primaryInk,
            backgroundColor: context.colors.primary50,
          ),
        ),
      );
}

class ProductRankingChart extends StatelessWidget {
  const ProductRankingChart(
      {super.key, required this.products, this.limit = 5});
  final List<Map<String, dynamic>> products;
  final int limit;

  double _amount(Map<String, dynamic> p) =>
      toDouble(p['monto'] ?? p['total_monto']);
  String _quantity(dynamic value) {
    final n = toDouble(value);
    return n == n.roundToDouble() ? n.toStringAsFixed(0) : '$n';
  }

  @override
  Widget build(BuildContext context) {
    final ranked = [...products]
      ..sort((a, b) => _amount(b).compareTo(_amount(a)));
    final shown = ranked.take(limit).toList();
    final maximum = shown.fold<double>(0, (m, p) => math.max(m, _amount(p)));
    return Column(children: [
      for (var i = 0; i < shown.length; i++)
        Padding(
          key: ValueKey(shown[i]['producto_id'] ?? shown[i]['nombre'] ?? i),
          padding: EdgeInsets.only(bottom: i == shown.length - 1 ? 0 : 20),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 27,
              height: 27,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: context.colors.primary50,
                  borderRadius: BorderRadius.circular(8)),
              child: Text('${i + 1}',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: context.colors.primaryInk)),
            ),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(
                      '${shown[i]['nombre'] ?? shown[i]['nombre_producto'] ?? 'Producto'}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 5),
                  Wrap(spacing: 12, runSpacing: 4, children: [
                    Text('Bs. ${fmtMoney(_amount(shown[i]))}',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: context.colors.primaryInk)),
                    Text(
                        '${_quantity(shown[i]['cantidad'] ?? shown[i]['total_cantidad'])} unidades',
                        style: TextStyle(
                            fontSize: 11, color: context.colors.textSecondary)),
                  ]),
                  const SizedBox(height: 9),
                  AnimatedChartProgress(
                      value: maximum > 0 ? _amount(shown[i]) / maximum : 0),
                ])),
          ]),
        ),
    ]);
  }
}
