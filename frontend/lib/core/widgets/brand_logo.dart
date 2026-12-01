import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Ícono de la app: cuadrado azul redondeado con el símbolo en blanco.
/// Se dibuja en vez de usar la imagen JPEG para que no aparezcan bordes.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 48});
  static const asset = BrandSymbol.asset;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * .17),
        decoration: BoxDecoration(
            color: const Color(0xFF0540E8),
            borderRadius: BorderRadius.circular(size * .24),
            boxShadow: [
              BoxShadow(
                  color: const Color(0xFF0540E8).withValues(alpha: .35),
                  blurRadius: size * .3,
                  offset: Offset(0, size * .1))
            ]),
        child: Image.asset(asset,
            fit: BoxFit.contain,
            color: Colors.white,
            colorBlendMode: BlendMode.srcIn,
            semanticLabel: 'Logo de PredictStock',
            filterQuality: FilterQuality.medium),
      );
}

/// The inner emblem adapts to the surface without a surrounding app tile.
class BrandSymbol extends StatelessWidget {
  const BrandSymbol({super.key, this.size = 32});
  static const asset = 'assets/images/predictstock-symbol.png';
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      color: Theme.of(context).brightness == Brightness.dark
          ? Colors.white
          : AppColors.primary,
      colorBlendMode: BlendMode.srcIn,
      semanticLabel: 'Logo de PredictStock',
      filterQuality: FilterQuality.medium);
}
