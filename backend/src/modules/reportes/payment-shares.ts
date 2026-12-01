// Distribución del importe por método de pago, con su origen. La usan la
// pantalla, el PDF y el Excel para que las tres muestren las mismas cifras.

const money = (value: any) => Math.round(Number(value || 0) * 100) / 100;

export const PAYMENT_LABEL: Record<string, string> = {
  EFECTIVO: 'Efectivo', QR: 'QR', TARJETA_DEBITO: 'Tarjeta de débito', TARJETA_CREDITO: 'Tarjeta de crédito', OTRO: 'Otro',
};

// Regla de negocio de Minimarket JUMBO: su sistema anterior solo registraba
// ventas en efectivo (no tenía cobro con QR ni con tarjeta). El archivo
// importado no trae una columna de método, así que esas ventas se informan como
// efectivo, siempre con origen SISTEMA_ANTERIOR y separadas de los cobros del POS.
export const METODO_SISTEMA_ANTERIOR = 'EFECTIVO';
export const REGLA_SISTEMA_ANTERIOR = 'El sistema anterior solo registraba ventas en efectivo; el archivo importado no incluye el método de pago.';

export type PaymentOrigin = 'POS' | 'SISTEMA_ANTERIOR';
export interface PaymentShare { metodo: string; origen: PaymentOrigin; etiqueta: string; monto: number; porcentaje: number }

export const paymentLabel = (metodo: string, origen: PaymentOrigin) =>
  (PAYMENT_LABEL[metodo] || metodo) + (origen === 'SISTEMA_ANTERIOR' ? ' · sistema anterior' : '');

/** Filas con importe, de mayor a menor; el porcentaje es sobre la suma de todas. */
export function paymentShares(rows: { metodo: string; origen: PaymentOrigin; monto: any }[]): PaymentShare[] {
  const kept = rows.map(r => ({ ...r, monto: money(r.monto) })).filter(r => r.monto > 0);
  const total = kept.reduce((s, r) => s + r.monto, 0);
  return kept.map(r => ({ metodo: r.metodo, origen: r.origen, etiqueta: paymentLabel(r.metodo, r.origen), monto: r.monto,
    porcentaje: total ? money(r.monto / total * 100) : 0 }))
    .sort((a, b) => b.monto - a.monto || a.etiqueta.localeCompare(b.etiqueta));
}
