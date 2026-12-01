@TestOn('browser')
library;

// Browser layout test. Replaces only the final print call, never sends paper.
// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'package:test/test.dart';
import 'package:minimarket_flutter/core/printing/receipt_html_document.dart';

void main() {
  for (final paper in ['58mm', '80mm']) {
    test('$paper measures real layout, wraps text and calls print once', () async {
      var previousHeight = 0.0;
      for (final count in [1, 40]) {
        final receipt = buildThermalReceiptHtml(
          venta: {
            'numero_recibo': 'QA', 'created_at': '2026-10-22T12:00:00Z',
            'negocio_nit': 'LEGACY-TAX-001',
            'total': count * 10,
            'items': List.generate(count, (_) => {
              'nombre_producto': '${'ProductoSinEspacios' * 8}<script>bad()</script>',
              'cantidad': '5.000', 'precio_unitario': 2, 'subtotal': 10,
            }),
            'pagos': [{'metodo_pago': 'EFECTIVO', 'monto': count * 10}],
          }, paperSize: paper, businessName: 'PredictStock QA',
          businessAddress: 'Av. Potosí',
        );
        var calls = 0;
        final messages = html.window.onMessage.where((e) =>
            e.data is Map && e.data['kind'] == 'thermal-layout');
        final sub = messages.listen((_) => calls++);
        final result = messages.first.timeout(const Duration(seconds: 15));
        final frame = html.IFrameElement()
          ..style.width = '0'
          ..style.height = '0'
          ..srcdoc = receipt.replaceFirst('window.print();', '''
            parent.postMessage({kind:'thermal-layout',
              width:document.body.getBoundingClientRect().width,
              height:document.body.getBoundingClientRect().height,
              overflow:document.body.scrollWidth > document.body.clientWidth + 1,
              page:style.textContent,text:document.body.innerText,
              scripts:document.scripts.length}, '*');
          ''');
        html.document.body!.append(frame);
        try {
          final data = (await result).data as Map;
          final height = (data['height'] as num).toDouble();
          final widthMm = paper == '58mm' ? 58 : 80;
          expect(data['width'], closeTo(widthMm * 96 / 25.4, 0.2));
          expect(data['overflow'], false);
          expect(height, greaterThan(previousHeight));
          if (count == 1) expect(height * 25.4 / 96, lessThan(140));
          final mm = RegExp(r' ([0-9]+)mm').firstMatch(data['page'])!;
          expect(int.parse(mm.group(1)!), (height * 25.4 / 96).ceil() + 2);
          expect(data['text'], contains('5 x Bs. 2.00'));
          expect(data['text'], contains('Av. Potosí'));
          expect(data['text'], isNot(contains('NIT')));
          expect(data['text'], isNot(contains('LEGACY-TAX')));
          expect(data['text'], contains('<script>bad()</script>'));
          expect(data['scripts'], 1, reason: 'Product names must remain plain text');
          expect(calls, 1);
          previousHeight = height;
        } finally {
          frame.remove();
          await sub.cancel();
        }
      }
    });
  }
}
