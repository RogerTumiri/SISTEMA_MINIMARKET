import PDFDocument from 'pdfkit';

/** Papel de 80 mm; el alto se mide con las mismas fuentes y anchos al imprimir. */
export function crearReciboPdf(venta: any): PDFKit.PDFDocument {
  const width = 80 * 72 / 25.4, margin = 12, usable = width - margin * 2;
  const money = (value: any) => Number(value || 0).toFixed(2);
  type Line = {text?: string; size?: number; bold?: boolean; center?: boolean; gap?: number};
  const lines: Line[] = [
    {text: process.env.NEGOCIO_NOMBRE || 'MI MINIMARKET', size: 11, bold: true, center: true},
    {text: `Recibo: ${venta.numero_recibo}`, center: true},
    {text: `Fecha: ${new Date(venta.created_at).toLocaleString('es-BO', {timeZone: 'America/La_Paz'})}`, center: true},
    {gap: 12},
  ];
  for (const item of venta.items || []) {
    lines.push({text: item.nombre_producto, bold: true},
      {text: `${Number(item.cantidad)} x Bs. ${money(item.precio_unitario)} = Bs. ${money(item.subtotal)}`}, {gap: 5});
  }
  lines.push({gap: 10});
  if (Number(venta.descuento_monto) > 0 || Number(venta.impuesto_monto) > 0) {
    lines.push({text: `Subtotal: Bs. ${money(venta.subtotal)}`});
    if (Number(venta.descuento_monto) > 0) lines.push({text: `Descuento: -Bs. ${money(venta.descuento_monto)}`});
    // Sólo para explicar fielmente los recibos históricos que ya tenían impuesto.
    if (Number(venta.impuesto_monto) > 0) lines.push({text: `Impuesto registrado: Bs. ${money(venta.impuesto_monto)}`});
  }
  lines.push({text: `TOTAL: Bs. ${money(venta.total)}`, size: 11, bold: true});
  for (const pago of venta.pagos || []) lines.push({text: `${pago.metodo_pago}: Bs. ${money(pago.monto)}`});
  lines.push({gap: 12}, {text: '¡Gracias por su compra!', center: true});

  const doc = new PDFDocument({autoFirstPage: false, margin});
  const heights = lines.map(line => {
    if (line.gap) return line.gap;
    doc.font(line.bold ? 'Helvetica-Bold' : 'Helvetica').fontSize(line.size || 8);
    return doc.heightOfString(line.text || '', {width: usable, lineGap: 1}) + 3;
  });
  const height = Math.max(60 * 72 / 25.4, margin * 2 + heights.reduce((a,b) => a+b, 0));
  doc.addPage({size: [width, height], margin});
  let y = margin;
  lines.forEach((line, i) => {
    if (line.text) {
      doc.font(line.bold ? 'Helvetica-Bold' : 'Helvetica').fontSize(line.size || 8)
        .text(line.text, margin, y, {width: usable, lineGap: 1, align: line.center ? 'center' : 'left'});
    }
    y += heights[i];
  });
  return doc;
}
