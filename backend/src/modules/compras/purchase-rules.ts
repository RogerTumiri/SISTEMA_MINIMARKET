import Joi from 'joi';
import {
  toCents, toMilli, centsToDecimal, milliToDecimal, lineAmountCents, unitCostE4, divideRounded,
} from '@shared/utils/costing';

// Money is handled as integer cents and quantities as integer thousandths
// (numeric(12,2) and numeric(12,3) in PostgreSQL); JavaScript floats are only
// used to read the validated JSON values, never to add or average them.
export const MAX_UNIT_COST = 100000;      // Bs. por unidad
export const MAX_QUANTITY = 100000;
export const MAX_PACK_COST = 10000000;   // Bs. por paquete o caja
const MAX_NUMERIC_12_2 = 999999999999n;  // 9.999.999.999,99 en centavos

const INTEGER_UNITS = new Set(['und', 'unidad', 'cja', 'caja', 'doc', 'docena', 'pza', 'pieza', 'paq', 'paquete']);

function hasAtMostDecimals(value: number, decimals: number) {
  const scaled = value * 10 ** decimals;
  return Math.abs(Math.round(scaled) - scaled) < 1e-7;
}

const decimals = (n: number, code: string) => (value: number, helpers: Joi.CustomHelpers) =>
  hasAtMostDecimals(value, n) ? value : helpers.error(code);

const isoDate = Joi.string().pattern(/^\d{4}-\d{2}-\d{2}$/).custom((v, h) => {
  const d = new Date(v);
  return Number.isNaN(d.getTime()) || d.toISOString().slice(0, 10) !== v ? h.error('any.invalid') : v;
});

const serverCalculated = Joi.any().forbidden().messages({
  'any.unknown': 'Los subtotales y el total los calcula el servidor; no se aceptan desde el cliente',
});

const itemSchema = Joi.object({
  producto_id: Joi.string().uuid().required(),
  variante_id: Joi.string().uuid().optional(),
  lote_codigo: Joi.string().trim().max(80).optional(),
  fecha_vencimiento: isoDate.optional(),
  cantidad: Joi.number().strict().greater(0).max(MAX_QUANTITY)
    .custom(decimals(3, 'number.cantidadDecimales'))
    .messages({
      'number.greater': 'La cantidad debe ser mayor que cero',
      'number.cantidadDecimales': 'La cantidad admite como máximo 3 decimales',
      'number.max': `La cantidad no puede superar ${MAX_QUANTITY}`,
      'number.base': 'La cantidad debe ser un número',
    }),
  precio_unitario: Joi.number().strict().min(0).max(MAX_UNIT_COST)
    .custom(decimals(2, 'number.costoDecimales'))
    .messages({
      'number.min': 'El costo unitario no puede ser negativo',
      'number.costoDecimales': 'El costo unitario admite como máximo 2 decimales',
      'number.max': `El costo unitario no puede superar Bs. ${MAX_UNIT_COST}`,
      'number.base': 'El costo unitario debe ser un número',
    }),
  // Presentación de compra: p. ej. 2 paquetes de 12 unidades a Bs. 60 cada paquete.
  presentacion_nombre: Joi.string().trim().min(1).max(60),
  presentacion_cantidad: Joi.number().strict().greater(0).max(MAX_QUANTITY)
    .custom(decimals(3, 'number.cantidadDecimales'))
    .messages({ 'number.greater': 'La cantidad de paquetes o cajas debe ser mayor que cero',
      'number.cantidadDecimales': 'La cantidad admite como máximo 3 decimales', 'number.base': 'La cantidad de paquetes o cajas debe ser un número' }),
  unidades_por_presentacion: Joi.number().strict().greater(0).max(MAX_QUANTITY)
    .custom(decimals(3, 'number.cantidadDecimales'))
    .messages({ 'number.greater': 'Las unidades por presentación deben ser mayores que cero',
      'number.cantidadDecimales': 'Las unidades por presentación admiten como máximo 3 decimales', 'number.base': 'Las unidades por presentación deben ser un número' }),
  costo_presentacion: Joi.number().strict().min(0).max(MAX_PACK_COST)
    .custom(decimals(2, 'number.costoDecimales'))
    .messages({ 'number.min': 'El costo por presentación no puede ser negativo',
      'number.costoDecimales': 'El costo por presentación admite como máximo 2 decimales', 'number.base': 'El costo por presentación debe ser un número' }),
  subtotal: serverCalculated,
  costo_unitario: serverCalculated,
}).custom((value, helpers) => {
  const pack = ['presentacion_cantidad', 'unidades_por_presentacion', 'costo_presentacion'].filter(k => value[k] !== undefined).length;
  const base = ['cantidad', 'precio_unitario'].filter(k => value[k] !== undefined).length;
  if (pack === 3 && base === 0) return value;
  if (pack === 0 && base === 2 && value.presentacion_nombre === undefined) return value;
  return helpers.error('object.lineaCompra');
}).messages({ 'object.lineaCompra': 'Cada línea indica cantidad y costo por unidad, o bien presentación, cantidad de presentaciones, unidades por presentación y costo por presentación' });

export const purchaseSchema = Joi.object({
  proveedor_id: Joi.string().uuid().optional(),
  numero_factura: Joi.string().trim().max(50).optional(),
  fecha_compra: isoDate.optional(),
  observaciones: Joi.string().trim().max(1000).optional(),
  estado: Joi.string().valid('BORRADOR', 'CONFIRMADA').default('CONFIRMADA'),
  items: Joi.array().items(itemSchema).min(1).required()
    .messages({ 'array.min': 'La compra debe tener al menos un producto' }),
  subtotal: serverCalculated,
  impuesto_monto: serverCalculated,
  total: serverCalculated,
});

export { toCents, toMilli, centsToDecimal, milliToDecimal };
export const lineSubtotalCents = lineAmountCents;

export type PurchaseLineInput = {
  producto_id: string; variante_id?: string; lote_codigo?: string; fecha_vencimiento?: string;
  cantidad?: number; precio_unitario?: number;
  presentacion_nombre?: string; presentacion_cantidad?: number; unidades_por_presentacion?: number; costo_presentacion?: number;
};

/**
 * Convierte una línea a unidades base. Con presentación:
 *   unidades = presentaciones × unidades por presentación
 *   subtotal = presentaciones × costo por presentación   (exacto, en centavos)
 *   costo por unidad = subtotal / unidades               (4 decimales)
 * Ejemplo: 2 paquetes de 12 a Bs. 60 → 24 unidades a Bs. 5,0000.
 */
export function resolvePurchaseLine(line: PurchaseLineInput) {
  if (line.presentacion_cantidad !== undefined) {
    const packsMilli = toMilli(line.presentacion_cantidad), perPackMilli = toMilli(line.unidades_por_presentacion!);
    const product = packsMilli * perPackMilli;
    if (product % 1000n !== 0n) throw new Error('UNIDADES_NO_EXACTAS');
    const quantityMilli = product / 1000n;
    const subtotalCents = lineAmountCents(packsMilli, toCents(line.costo_presentacion!));
    const costE4 = unitCostE4(subtotalCents, quantityMilli);
    return { quantityMilli, subtotalCents, costE4, unitCents: divideRounded(costE4, 100n),
      presentation: { presentacion_nombre: line.presentacion_nombre?.trim() || 'Paquete',
        presentacion_cantidad: milliToDecimal(packsMilli), unidades_por_presentacion: milliToDecimal(perPackMilli),
        costo_presentacion: centsToDecimal(toCents(line.costo_presentacion!)) } };
  }
  const quantityMilli = toMilli(line.cantidad!), unitCents = toCents(line.precio_unitario!);
  return { quantityMilli, subtotalCents: lineAmountCents(quantityMilli, unitCents), costE4: unitCents * 100n, unitCents, presentation: null };
}

export const requiresWholeQuantity = (unit?: { simbolo?: string | null; nombre?: string | null } | null) =>
  !!unit && (INTEGER_UNITS.has(String(unit.simbolo || '').trim().toLowerCase()) ||
    INTEGER_UNITS.has(String(unit.nombre || '').trim().toLowerCase()));

export const lineKey = (item: { producto_id: string; variante_id?: string; lote_codigo?: string; fecha_vencimiento?: string }) =>
  [item.producto_id, item.variante_id || '', (item.lote_codigo || '').toLowerCase(), item.fecha_vencimiento || ''].join('|');

export function assertWithinNumericRange(cents: bigint) {
  return cents <= MAX_NUMERIC_12_2;
}
