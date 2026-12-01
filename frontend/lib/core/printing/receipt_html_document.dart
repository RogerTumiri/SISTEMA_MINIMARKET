import '../utils/parsers.dart';

/// Prints a thermal receipt using an HTML page with proper @page CSS,
/// with the height measured after layout. Final feed/cut depends on the driver.
String buildThermalReceiptHtml({
  required Map<String, dynamic> venta,
  required String paperSize,
  required String businessName,
  String? businessAddress,
  String? businessPhone,
  String? vendorName,
  String? footerMessage,
  double marginMm = 3,
  double feedMm = 2,
}) {
  if (paperSize != '58mm' && paperSize != '80mm') {
    throw ArgumentError.value(paperSize, 'paperSize', 'Use 58mm or 80mm');
  }
  final widthMm = paperSize == '58mm' ? 58 : 80;
  // Leave room for the unprintable edges of common thermal mechanisms.
  if (!marginMm.isFinite ||
      marginMm < 2 ||
      marginMm > 6 ||
      !feedMm.isFinite ||
      feedMm < 0 ||
      feedMm > 10) {
    throw ArgumentError('Margen o avance fuera de rango');
  }
  final fontSize = paperSize == '58mm' ? 7.5 : 8.5;
  final titleSize = paperSize == '58mm' ? 10 : 12;
  final totalSize = paperSize == '58mm' ? 10 : 12;

  final items = (venta['items'] as List?) ?? [];
  final pagos = (venta['pagos'] as List?) ?? [];

  String money(dynamic v) =>
      (double.tryParse(v?.toString() ?? '0') ?? 0).toStringAsFixed(2);

  // ── Format the date using JS for locale consistency with the backend ──
  final createdAt = venta['created_at']?.toString() ?? '';

  final footer = footerMessage?.isNotEmpty == true
      ? footerMessage!
      : '¡Gracias por su compra!';

  // ── Build HTML ──
  final buf = StringBuffer()
    ..write('<!DOCTYPE html><html><head><meta charset="UTF-8">')
    ..write(
        '<title>Recibo ${_esc(venta['numero_recibo']?.toString() ?? '')}</title>')
    ..write('<style>')
    ..write('@page{size:auto;margin:0}')
    ..write('*{box-sizing:border-box;margin:0;padding:0}')
    ..write('body{font-family:Arial,Helvetica,sans-serif;')
    ..write('width:${widthMm}mm;max-width:${widthMm}mm;')
    ..write(
        'margin:0;padding:2mm ${marginMm}mm ${2 + feedMm}mm;overflow-wrap:anywhere;background:#fff;')
    ..write('font-size:${fontSize}pt;line-height:1.35;color:#000}')
    ..write('.c{text-align:center}')
    ..write('.b{font-weight:bold}')
    ..write(
        '.sn{font-size:${titleSize}pt;font-weight:bold;text-align:center;margin-bottom:1mm}')
    ..write(
        '.bi{text-align:center;font-size:${fontSize - 0.5}pt;color:#333;margin-bottom:0.5mm}')
    ..write(
        '.hi{text-align:center;font-size:${fontSize - 0.5}pt;margin-bottom:1mm}')
    ..write('.hr{border:none;border-top:1px dashed #000;margin:2mm 0}')
    ..write('.it{margin-bottom:1.5mm}')
    ..write('.in{font-weight:bold;font-size:${fontSize}pt}')
    ..write('.id{font-size:${fontSize - 0.5}pt;color:#333}')
    ..write('.tl{font-size:${totalSize}pt;font-weight:bold;margin-top:2mm}')
    ..write('.py{font-size:${fontSize}pt}')
    ..write(
        '.ft{text-align:center;margin-top:3mm;font-size:${fontSize + 0.5}pt}')
    ..write('@media screen{body{background:#fff;margin:0;')
    ..write('box-shadow:0 0 10px rgba(0,0,0,.2);min-height:60px}}')
    ..write('</style></head><body>');

  // Header — business name
  buf.write('<div class="sn">${_esc(businessName)}</div>');

  // Comprobante de venta: solo dirección y teléfono, sin identidad tributaria.
  if (businessAddress?.isNotEmpty == true) {
    buf.write('<div class="bi">${_esc(businessAddress!)}</div>');
  }
  if (businessPhone?.isNotEmpty == true) {
    buf.write('<div class="bi">Tel: ${_esc(businessPhone!)}</div>');
  }

  buf
    ..write(
        '<div class="hi">Recibo: ${_esc(venta['numero_recibo']?.toString() ?? '')}</div>')
    ..write('<div class="hi" id="rfecha">Fecha: ${_esc(createdAt)}</div>');

  // Vendor name
  if (vendorName?.isNotEmpty == true) {
    buf.write('<div class="hi">Vendedor: ${_esc(vendorName!)}</div>');
  }

  buf.write('<hr class="hr">');

  // Items
  for (final item in items) {
    buf
      ..write('<div class="it">')
      ..write(
          '<div class="in">${_esc(item['nombre_producto']?.toString() ?? '')}</div>')
      ..write(
          '<div class="id">${fmtQuantity(item['cantidad'])} x Bs. ${money(item['precio_unitario'])} = Bs. ${money(item['subtotal'])}</div>')
      ..write('</div>');
  }

  buf.write('<hr class="hr">');

  // Subtotal, discount, tax (if applicable)
  final descuento =
      double.tryParse(venta['descuento_monto']?.toString() ?? '0') ?? 0;
  final impuesto =
      double.tryParse(venta['impuesto_monto']?.toString() ?? '0') ?? 0;
  if (descuento > 0 || impuesto > 0) {
    buf.write(
        '<div class="py">Subtotal: Bs. ${money(venta['subtotal'])}</div>');
    if (descuento > 0) {
      buf.write(
          '<div class="py">Descuento: -Bs. ${money(venta['descuento_monto'])}</div>');
    }
    if (impuesto > 0) {
      buf.write(
          '<div class="py">Impuesto: Bs. ${money(venta['impuesto_monto'])}</div>');
    }
  }

  // Total
  buf.write('<div class="tl">TOTAL: Bs. ${money(venta['total'])}</div>');

  // Payments
  for (final pago in pagos) {
    buf.write('<div class="py">${_esc(pago['metodo_pago']?.toString() ?? '')}: '
        'Bs. ${money(pago['monto'])}</div>');
  }

  buf
    ..write('<hr class="hr">')
    ..write('<div class="ft">${_esc(footer)}</div>');

  // Inline script: format date using JS locale then auto-print
  buf.write('<script>');
  buf.write('(function(){');
  buf.write('try{var d=new Date("${_escJs(createdAt)}");');
  buf.write('if(!isNaN(d)){document.getElementById("rfecha").textContent=');
  buf.write(
      '"Fecha: "+d.toLocaleString("es-BO",{timeZone:"America/La_Paz"});}}catch(e){}');
  buf.write(
      'window.addEventListener("afterprint",function(){setTimeout(function(){if(window.frameElement)window.frameElement.remove();},0);},{once:true});');
  buf.write(
      'document.fonts.ready.then(function(){requestAnimationFrame(function(){requestAnimationFrame(function(){');
  buf.write(
      'var h=Math.ceil(document.body.getBoundingClientRect().height*25.4/96)+2;');
  buf.write(
      'var style=document.createElement("style");style.textContent="@page{size:${widthMm}mm "+h+"mm;margin:0}";document.head.appendChild(style);');
  buf.write('window.print();});});});');
  buf.write('})();');
  buf.write('</script>');

  buf.write('</body></html>');

  return buf.toString();
}

/// Escapes HTML special characters.
String _esc(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// Escapes for JS string inside double-quotes.
String _escJs(String text) => text
    .replaceAll('\\', '\\\\')
    .replaceAll('"', '\\"')
    .replaceAll('\n', '\\n')
    .replaceAll('\r', '\\r')
    .replaceAll('<', '\\u003c');
