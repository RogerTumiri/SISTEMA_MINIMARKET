// Aritmética exacta para dinero, cantidades y costos:
//   centavos (2 decimales), milésimas de unidad (3) y diezmilésimas de Bs. para
//   el costo por unidad base (4). Nunca se suman ni promedian floats.
export const toCents = (value: number | string) => BigInt(Math.round(Number(value) * 100));
export const toMilli = (value: number | string) => BigInt(Math.round(Number(value) * 1000));
export const toE4 = (value: number | string) => BigInt(Math.round(Number(value) * 10000));

function fixed(value: bigint, scale: number) {
  const negative = value < 0n;
  const digits = (negative ? -value : value).toString().padStart(scale + 1, '0');
  return `${negative ? '-' : ''}${digits.slice(0, -scale)}.${digits.slice(-scale)}`;
}
export const centsToDecimal = (cents: bigint) => fixed(cents, 2);
export const milliToDecimal = (milli: bigint) => fixed(milli, 3);
export const e4ToDecimal = (value: bigint) => fixed(value, 4);

// División con redondeo al más cercano (mitad hacia arriba) para operandos no negativos.
export function divideRounded(numerator: bigint, denominator: bigint) {
  return (numerator * 2n + denominator) / (denominator * 2n);
}

/** Importe en centavos de `quantity` (milésimas) a `unitCents` por unidad. */
export function lineAmountCents(quantityMilli: bigint, unitCents: bigint) {
  return divideRounded(quantityMilli * unitCents, 1000n);
}

/** Costo por unidad base (diezmilésimas) de un importe total repartido en una cantidad. */
export function unitCostE4(totalCents: bigint, quantityMilli: bigint) {
  if (quantityMilli <= 0n) throw new Error('Cantidad inválida');
  return divideRounded(totalCents * 100n * 1000n, quantityMilli);
}

/** Costo en centavos de vender/retirar una cantidad al costo unitario dado. */
export function costAmountCents(quantityMilli: bigint, costE4: bigint) {
  return divideRounded(quantityMilli * costE4, 100000n);
}

/**
 * Costo promedio ponderado tras una entrada:
 *   (stock previo × promedio previo + cantidad × costo) / (stock previo + cantidad)
 * Sin existencias previas o sin promedio conocido, el promedio es el costo recibido.
 */
export function weightedAverageE4(stockMilli: bigint, averageE4: bigint | null, quantityMilli: bigint, costE4: bigint) {
  if (quantityMilli <= 0n) throw new Error('Cantidad inválida');
  if (averageE4 === null || stockMilli <= 0n) return costE4;
  return divideRounded(stockMilli * averageE4 + quantityMilli * costE4, stockMilli + quantityMilli);
}

/** Revierte una entrada (anulación de compra). Si no quedan existencias conserva el promedio. */
export function reverseAverageE4(stockMilli: bigint, averageE4: bigint | null, quantityMilli: bigint, costE4: bigint) {
  const remaining = stockMilli - quantityMilli;
  if (averageE4 === null || remaining <= 0n) return averageE4;
  const value = stockMilli * averageE4 - quantityMilli * costE4;
  return value <= 0n ? averageE4 : divideRounded(value, remaining);
}

export const productLabel = (p: { nombre: string; presentacion?: string | null }) =>
  p.presentacion ? `${p.nombre} ${p.presentacion}` : p.nombre;
