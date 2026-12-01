import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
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
    String? original;
    if (src != null && src.isNotEmpty) {
      if (src.startsWith('/')) {
        src = Uri.parse(ApiConstants.baseUrl).resolve(src).toString();
      }
      original = src;
      if (thumbnail &&
          src.contains('/uploads/img/productos/') &&
          !src.endsWith('-catalog-v2.webp')) {
        src = src.replaceFirst(RegExp(r'\.webp$'), '-catalog-v2.webp');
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
                : ColoredBox(
                    color: Colors.white,
                    child: CachedNetworkImage(
                        key: ValueKey(src),
                        imageUrl: src,
                        // Decode bytes into Flutter's image cache. The HTML-image
                        // codec can reuse a disposed browser image after navigation.
                        imageRenderMethodForWeb:
                            ImageRenderMethodForWeb.HttpGet,
                        fit: BoxFit.contain,
                        memCacheWidth: kIsWeb ? null : (thumbnail ? 300 : 800),
                        placeholder: (_, __) => placeholder,
                        // A missing/stale thumbnail must not hide a saved photo.
                        errorWidget: (_, __, ___) => original != src
                            ? CachedNetworkImage(
                                key: ValueKey(original),
                                imageUrl: original!,
                                imageRenderMethodForWeb:
                                    ImageRenderMethodForWeb.HttpGet,
                                fit: BoxFit.contain,
                                memCacheWidth: kIsWeb ? null : 800,
                                placeholder: (_, __) => placeholder,
                                errorWidget: (_, __, ___) => placeholder)
                            : placeholder))));
  }
}

/// Celular (menos de 600 px): tres columnas desde 330 px de ancho.
int productColumns(double width) =>
    width < 600 ? (width >= 330 ? 3 : 2) : (width / 190).floor().clamp(2, 6);

/// Tarjeta compacta cuando la columna es angosta (celular).
bool compactProductCard(double cardWidth) => cardWidth < 140;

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
        final phone = box.maxWidth < 600;
        final pad = phone ? 10.0 : 16.0, gap = phone ? 8.0 : 14.0;
        final width = (box.maxWidth - pad * 2 - (columns - 1) * gap) / columns;
        final dense = compactProductCard(width);
        return GridView.builder(
            shrinkWrap: shrinkWrap,
            physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
            padding: EdgeInsets.all(pad),
            itemCount: items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: gap,
                mainAxisSpacing: phone ? 10 : 16,
                mainAxisExtent:
                    dense ? width + 6 + 70 * scale : width - 20 + 116 * scale),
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
    return LayoutBuilder(builder: (context, box) {
      final dense = compactProductCard(box.maxWidth);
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
                          padding: EdgeInsets.all(dense ? 6 : 10),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AspectRatio(
                                    aspectRatio: 1,
                                    child:
                                        Stack(fit: StackFit.expand, children: [
                                      ProductPhoto(
                                          url: p['imagen_url'] as String?),
                                      if (p['imagen_ilustrativa'] == true &&
                                          widget.onAction != null)
                                        Positioned(
                                            left: 6,
                                            bottom: 6,
                                            child: Container(
                                                key: const Key(
                                                    'photo-pending-badge'),
                                                padding: EdgeInsets.symmetric(
                                                    horizontal: dense ? 5 : 8,
                                                    vertical: dense ? 2 : 4),
                                                decoration: BoxDecoration(
                                                    color: Colors.black
                                                        .withValues(alpha: .65),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8)),
                                                child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                          Icons
                                                              .add_a_photo_outlined,
                                                          size: dense ? 11 : 13,
                                                          color: Colors.white),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                          dense
                                                              ? 'Sin foto'
                                                              : 'Falta foto real',
                                                          style: TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontSize: dense
                                                                  ? 9.5
                                                                  : 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600)),
                                                    ]))),
                                      if (widget.onAction != null)
                                        Positioned(
                                            right: 0,
                                            top: 0,
                                            child: PopupMenuButton<String>(
                                                tooltip:
                                                    'Opciones del producto',
                                                iconSize: dense ? 18 : null,
                                                padding: dense
                                                    ? const EdgeInsets.all(2)
                                                    : const EdgeInsets.all(8),
                                                onSelected: widget.onAction,
                                                itemBuilder: (_) => const [
                                                      PopupMenuItem(
                                                          value: 'edit',
                                                          child:
                                                              Text('Editar')),
                                                    ]))
                                    ])),
                                SizedBox(height: dense ? 6 : 10),
                                SizedBox(
                                    height: MediaQuery.textScalerOf(context)
                                        .scale(dense ? 29 : 36),
                                    // Nombre con tamaño: distingue 2 L de 3 L.
                                    child: Text(
                                        '${p['nombre_completo'] ?? p['nombre']}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: dense ? 11.5 : 13,
                                            height: dense ? 1.25 : 1.3,
                                            fontWeight: FontWeight.w600))),
                                SizedBox(height: dense ? 2 : 4),
                                Text(
                                    '${p['precio_requiere_confirmacion'] == true ? 'Hist. ' : ''}Bs. ${(double.tryParse('${p['precio_venta']}') ?? 0).toStringAsFixed(2)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w800,
                                        fontSize: dense ? 13 : 15)),
                                SizedBox(height: dense ? 3 : 6),
                                Text(
                                    p['stock_requiere_conteo'] == true
                                        ? 'Stock por contar'
                                        : stock <= 0
                                            ? 'Sin stock'
                                            : '${stock == stock.roundToDouble() ? stock.toInt() : stock} disponibles${stock <= min ? ' · Bajo' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: color,
                                        fontSize: dense ? 10 : 11,
                                        fontWeight: FontWeight.w600)),
                              ]))))));
    });
  }
}
