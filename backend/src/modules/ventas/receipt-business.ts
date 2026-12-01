import { BusinessInfo } from './recibo';
import { receiptProfile } from './receipt-profile';

/** Cabecera compartida por venta, descarga y prueba de impresión; no es factura. */
export function receiptBusiness(config: Record<string, string>, vendor = ''): BusinessInfo {
  const profile = receiptProfile(config);
  return {
    nombre: config.nombre_negocio || 'PredictStock',
    direccion: config.direccion || '',
    telefono: config.telefono || '',
    mensaje_recibo: config.mensaje_recibo ?? config.recibo_mensaje_pie ?? '¡Gracias por su compra!',
    vendedor_nombre: vendor,
    margen_mm: profile.marginMm,
    avance_mm: profile.feedMm,
  };
}
