import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image/image.dart' as img;
import 'package:minimarket_flutter/core/utils/product_image.dart';
import 'package:minimarket_flutter/core/widgets/product_card.dart';
import 'package:minimarket_flutter/core/theme/app_theme.dart';

void main() {
  setUpAll(() async {
    for (final name in ['Roboto', 'Inter']) {
      await (FontLoader(name)
            ..addFont(Future.value(ByteData.sublistView(
                await File('test/fonts/Roboto-Regular.ttf').readAsBytes()))))
          .load();
    }
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
  });
  test('photo compression bounds dimensions and transfer size', () {
    final input = img.encodeJpg(img.Image(width: 1800, height: 2400));
    final result = compressProductPhoto(input);
    final decoded = img.decodeJpg(result)!;
    expect(decoded.height, 800);
    expect(decoded.width, 600);
    expect(result.length, lessThanOrEqualTo(150 * 1024));
    expect(() => compressProductPhoto(Uint8List.fromList([1, 2, 3])),
        throwsFormatException);
  });
  for (final dark in [false, true]) {
    for (final width in [360.0, 768.0, 1024.0, 1440.0]) {
      testWidgets(
          'product cards fit $width ${dark ? 'dark' : 'light'} and rotation',
          (tester) async {
        GoogleFonts.config.allowRuntimeFetching = false;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final products = List.generate(
            18,
            (i) => <String, dynamic>{
                  'nombre':
                      'Producto de nombre muy largo presentación familiar $i',
                  'precio_venta': 20.5,
                  'stock_actual': i,
                  'stock_minimo': 5
                });
        for (final size in [Size(width, 900), Size(900, width)]) {
          tester.view.physicalSize = size;
          await tester.pumpWidget(MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: dark ? AppTheme.darkTheme : AppTheme.theme,
              home: Scaffold(
                  body: ProductGrid(
                      items: products,
                      builder: (p) => ProductCard(
                          product: p, onAction: (_) {}, onTap: () {})))));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (size.width == width) {
            final grid = tester.widget<GridView>(find.byType(GridView));
            expect(
                (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
                    .crossAxisCount,
                productColumns(width));
            if (width == 360 || width == 1440) {
              await expectLater(
                  find.byType(MaterialApp),
                  matchesGoldenFile(
                      'goldens/products_${width.toInt()}_${dark ? 'dark' : 'light'}.png'));
            }
          }
        }
      });
    }
  }
}
