import PDFDocument from 'pdfkit';

export const receiptPapers = ['58mm', '80mm', 'a4', 'letter'] as const;
export type ReceiptPaper = typeof receiptPapers[number];

export interface BusinessInfo {
  nombre:     string;
  direccion?: string;
  telefono?:  string;
  mensaje_recibo?: string;
  vendedor_nombre?: string;
  margen_mm?: number;
  avance_mm?: number;
}

/** Rollos con alto según contenido; hojas convencionales con paginación. */
export function crearReciboPdf(
  venta: any,
  paper: ReceiptPaper = '80mm',
  negocio?: BusinessInfo,
): PDFKit.PDFDocument {
  const thermal = paper === '58mm' || paper === '80mm';
  const width = paper === '58mm' ? 58 * 72 / 25.4 : paper === '80mm' ? 80 * 72 / 25.4 : paper === 'a4' ? 595.28 : 612;
  const margin = thermal ? (negocio?.margen_mm ?? 3) * 72 / 25.4 : 36;
  const vertical = thermal ? 2 * 72 / 25.4 : margin;
  const feed = thermal ? (negocio?.avance_mm ?? 2) * 72 / 25.4 : 0;
  const usable = width - margin * 2;
  const money = (value: any) => Number(value || 0).toFixed(2);

  const nombre    = negocio?.nombre    || 'PredictStock';
  const direccion = negocio?.direccion || '';
  const telefono  = negocio?.telefono  || '';
  const mensaje   = negocio?.mensaje_recibo || '¡Gracias por su compra!';
  const vendedor  = negocio?.vendedor_nombre || venta.usuario?.username || '';

  type Line = {text?: string; size?: number; bold?: boolean; center?: boolean; gap?: number};
  const lines: Line[] = [
    {text: nombre.toUpperCase(), size: 11, bold: true, center: true},
  ];

  // Comprobante de venta: la identidad tributaria no forma parte del recibo.
  if (direccion) lines.push({text: direccion, center: true});
  if (telefono)  lines.push({text: `Tel: ${telefono}`, center: true});

  lines.push({gap: 6});
  lines.push({text: `Recibo: ${venta.numero_recibo}`, center: true});
  if (venta.es_simulada) lines.push({text: 'SIMULACIÓN - SIN COBRO REAL', center: true, bold: true});
  lines.push({text: `Fecha: ${new Date(venta.created_at).toLocaleString('es-BO', {timeZone: 'America/La_Paz'})}`, center: true});
  if (vendedor) lines.push({text: `Vendedor: ${vendedor}`, center: true});
  lines.push({gap: 12});

  // Items
  for (const item of venta.items || []) {
    lines.push({text: item.nombre_producto, bold: true},
      {text: `${Number(item.cantidad)} x Bs. ${money(item.precio_unitario)} = Bs. ${money(item.subtotal)}`}, {gap: 5});
  }

  lines.push({gap: 10});

  // Subtotal, discount, tax
  if (Number(venta.descuento_monto) > 0 || Number(venta.impuesto_monto) > 0) {
    lines.push({text: `Subtotal: Bs. ${money(venta.subtotal)}`});
    if (Number(venta.descuento_monto) > 0) lines.push({text: `Descuento: -Bs. ${money(venta.descuento_monto)}`});
    // Sólo para explicar fielmente los recibos históricos que ya tenían impuesto.
    if (Number(venta.impuesto_monto) > 0) lines.push({text: `Impuesto registrado: Bs. ${money(venta.impuesto_monto)}`});
  }

  lines.push({text: `TOTAL: Bs. ${money(venta.total)}`, size: 11, bold: true});

  // Payments
  for (const pago of venta.pagos || []) lines.push({text: `${pago.metodo_pago}: Bs. ${money(pago.monto)}`});

  // Footer message
  lines.push({gap: 12}, {text: mensaje, center: true});

  const doc = new PDFDocument({autoFirstPage: false, margin});
  const heights = lines.map(line => {
    if (line.gap) return line.gap;
    doc.font(line.bold ? 'Helvetica-Bold' : 'Helvetica').fontSize(line.size || 8);
    return doc.heightOfString(line.text || '', {width: usable, lineGap: 1}) + 3;
  });
  const height = thermal
    ? vertical * 2 + feed + heights.reduce((a,b) => a+b, 0)
    : paper === 'a4' ? 841.89 : 792;
  // Request actual size instead of shrinking a narrow receipt onto an A4 page.
  (doc as any)._root.data.ViewerPreferences = doc.ref({PrintScaling: 'None', PickTrayByPDFSize: true});
  doc.addPage({size: [width, height], margins: {top: vertical, bottom: vertical, left: margin, right: margin}});
  (doc.page.dictionary.data as any).Rotate = 0;
  let y = vertical;
  lines.forEach((line, i) => {
    if (!thermal && y + heights[i] > height - margin) {
      doc.addPage({size: [width, height], margins: {top: vertical, bottom: vertical, left: margin, right: margin}});
      y = margin;
    }
    if (line.text) {
      doc.font(line.bold ? 'Helvetica-Bold' : 'Helvetica').fontSize(line.size || 8)
        .text(line.text, margin, y, {width: usable, lineGap: 1, align: line.center ? 'center' : 'left'});
    }
    y += heights[i];
  });
  return doc;
}
