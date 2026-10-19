import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../constants/api_constants.dart';
import '../theme/app_theme.dart';

class ProductPhoto extends StatelessWidget {
  const ProductPhoto({super.key, this.url, this.size, this.thumbnail = true});
  final String? url;
  final double? size;
  final bool thumbnail;
  @override
  Widget build(BuildContext context) {
    var src = url;
    if (src != null && src.isNotEmpty) {
      if (src.startsWith('/')) {
        src = Uri.parse(ApiConstants.baseUrl).resolve(src).toString();
      }
      if (thumbnail &&
          src.contains('/uploads/img/productos/') &&
          !src.endsWith('-300.webp')) {
        src = src.replaceFirst(RegExp(r'\.webp$'), '-300.webp');
      }
    }
    final placeholder = ColoredBox(
        color: context.colors.primary50,
        child: Center(
            child: Icon(Icons.inventory_2_outlined,
                color: context.colors.textHint, size: size == null ? 36 : 22)));
    return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
            width: size,
            height: size,
            child: src == null || src.isEmpty
                ? placeholder
                : CachedNetworkImage(
                    imageUrl: src,
                    fit: BoxFit.contain,
                    memCacheWidth: thumbnail ? 300 : 800,
                    placeholder: (_, __) => placeholder,
                    errorWidget: (_, __, ___) => placeholder)));
  }
}

int productColumns(double width) => (width / 190).floor().clamp(2, 6);

class ProductGrid extends StatelessWidget {
  const ProductGrid(
      {super.key,
      required this.items,
      required this.builder,
      this.shrinkWrap = false});
  final List<Map<String, dynamic>> items;
  final Widget Function(Map<String, dynamic>) builder;
  final bool shrinkWrap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final columns = productColumns(box.maxWidth);
        final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
        final width = (box.maxWidth - 32 - (columns - 1) * 14) / columns;
        return GridView.builder(
            shrinkWrap: shrinkWrap,
            physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 14,
                mainAxisSpacing: 16,
                mainAxisExtent: width * .85 + 130 * scale),
            itemBuilder: (_, i) => builder(items[i]));
      });
}

class ProductCard extends StatefulWidget {
  const ProductCard(
      {super.key, required this.product, this.onTap, this.onAction});
  final Map<String, dynamic> product;
  final VoidCallback? onTap;
  final ValueChanged<String>? onAction;
  @override
  State<ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends State<ProductCard> {
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final stock = double.tryParse('${p['stock_actual']}') ?? 0;
    final min = double.tryParse('${p['stock_minimo']}') ?? 0;
    final color = stock <= 0
        ? AppColors.error
        : stock <= min
            ? AppColors.stockBajo
            : AppColors.stockNormal;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return MouseRegion(
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: context.colors.border.withValues(alpha: .5)),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? .22 : .09),
                      blurRadius: hover ? 18 : 12,
                      offset: const Offset(4, 6)),
                  if (!dark)
                    const BoxShadow(
                        color: Colors.white,
                        blurRadius: 9,
                        offset: Offset(-3, -3))
                ]),
            child: Material(
                color: Colors.transparent,
                child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: widget.onTap,
                    child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                  child: Stack(fit: StackFit.expand, children: [
                                ProductPhoto(url: p['imagen_url'] as String?),
                                if (widget.onAction != null)
                                  Positioned(
                                      right: 0,
                                      top: 0,
                                      child: PopupMenuButton<String>(
                                          tooltip: 'Opciones del producto',
                                          onSelected: widget.onAction,
                                          itemBuilder: (_) => const [
                                                PopupMenuItem(
                                                    value: 'edit',
                                                    child: Text('Editar')),
                                                PopupMenuItem(
                                                    value: 'delete',
                                                    child: Text('Eliminar'))
                                              ]))
                              ])),
                              const SizedBox(height: 10),
                              Text('${p['nombre']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 4),
                              Text(
                                  'Bs. ${(double.tryParse('${p['precio_venta']}') ?? 0).toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15)),
                              const SizedBox(height: 6),
                              Text(
                                  stock <= 0
                                      ? 'Sin stock'
                                      : '${stock == stock.roundToDouble() ? stock.toInt() : stock} disponibles${stock <= min ? ' · Bajo' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: color,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600)),
                            ]))))));
  }
}
