import { createHash, createHmac, randomInt, timingSafeEqual } from 'crypto';
import { AppError } from '@shared/utils/AppError';

export const RESET_CODE_MINUTES = 15;
export const RESET_CODE_MAX_ATTEMPTS = 5;
export const RESET_REQUESTS_PER_HOUR = 3;

export const RESET_REQUEST_MESSAGE =
  'Si el correo está registrado, recibirás un código de 6 dígitos en unos minutos. Revisa también la carpeta de spam.';
export const RESET_CODE_INVALID_MESSAGE =
  'El código no es válido o ya venció. Si fallaste 5 veces o pasaron más de 15 minutos, solicita un código nuevo.';

export const invalidResetCode = () => new AppError('CODIGO_INVALIDO', RESET_CODE_INVALID_MESSAGE, 400);

/** Uniform 000000-999999 from the OS CSPRNG. */
export const generateResetCode = () => randomInt(0, 1_000_000).toString().padStart(6, '0');

// HMAC key derived from an existing server secret: a stolen database alone
// cannot brute-force the 10^6 possible codes offline.
function resetKey() {
  const secret = process.env.MFA_ENCRYPTION_KEY || process.env.JWT_SECRET || '';
  if (secret.length < 32) throw new AppError('CONFIGURACION', 'Falta la clave del servidor para proteger los códigos de recuperación', 503);
  return createHash('sha256').update('predictstock:password-reset:' + secret).digest();
}

/** HMAC-SHA256 bound to the account, so a code is only valid for its user. */
export const resetCodeHash = (userId: string, code: string) =>
  createHmac('sha256', resetKey()).update(`${userId}:${code}`).digest('hex');

export function resetCodeMatches(storedHash: string, userId: string, code: string) {
  const expected = Buffer.from(resetCodeHash(userId, code), 'hex');
  const stored = Buffer.from(String(storedHash || '').trim(), 'hex');
  return stored.length === expected.length && timingSafeEqual(stored, expected);
}
