import { AppError } from '@shared/utils/AppError';

export function normalizeBarcode(input: string): string {
  // HID suffixes are framing, never part of the product identifier.
  const code = input.trim().replace(/^\](E0|C0)/, '');
  if (!code || code.length > 200 || /[\x00-\x1f\x7f]/.test(code) || code.startsWith(']')) {
    throw new AppError('CODIGO_INVALIDO', 'Usa un código de producto de hasta 200 caracteres. Configura el lector como teclado, sin prefijo GS1 compuesto.', 400);
  }
  return code;
}

export function validGtin(code: string): boolean {
  if (!/^(\d{8}|\d{12}|\d{13}|\d{14})$/.test(code)) return false;
  let sum = 0;
  for (let i = code.length - 2, weight = 3; i >= 0; i--, weight = 4 - weight) sum += Number(code[i]) * weight;
  return (10 - sum % 10) % 10 === Number(code.at(-1));
}

/** GS1: equivalent GTIN representations are left padded to 14 digits.
 * Internal identifiers and invalid check digits remain exact strings. */
export function barcodeVariants(raw: string): string[] {
  const code = normalizeBarcode(raw);
  if (!validGtin(code)) return [code];
  const canonical = code.padStart(14, '0');
  return [8, 12, 13, 14].filter(length => /^0*$/.test(canonical.slice(0, 14 - length)))
    .map(length => canonical.slice(14 - length));
}
