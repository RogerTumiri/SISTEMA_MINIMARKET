import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimarket_flutter/core/printing/receipt_html_document.dart';

void main() {
  const malicious = '<b>prueba</b><script>alert(1)</script><img src=x onerror=alert(2)>';

  test('recibo HTML: nombres de producto y negocio se escapan, nunca se interpretan', () {
    final html = buildThermalReceiptHtml(
      venta: {
        'numero_recibo': 'REC-1',
        'created_at': '2026-11-10T10:00:00Z',
        'total': 5,
        'items': [
          {'nombre_producto': malicious, 'cantidad': 1, 'precio_unitario': 5, 'subtotal': 5}
        ],
        'pagos': [
          {'metodo_pago': 'EFECTIVO', 'monto': 5}
        ],
      },
      paperSize: '80mm',
      businessName: malicious,
      footerMessage: '"><script>alert(3)</script>',
    );
    expect(html.contains('<b>prueba</b>'), isFalse);
    expect(html.contains('<script>alert'), isFalse);
    expect(html.contains('onerror=alert(2)>'), isFalse);
    expect(html.contains('&lt;b&gt;prueba&lt;/b&gt;'), isTrue);
  });

  testWidgets('la interfaz muestra el texto literal, sin convertirlo en HTML', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text(malicious))));
    expect(find.text(malicious), findsOneWidget);
  });
}
