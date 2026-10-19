import jwt from 'jsonwebtoken';
export interface TokenPayload {
  sub: string; username: string; rol: string; sid: string; version: number; iat?: number; exp?: number;
}
function secret(): string {
  const value = process.env.JWT_SECRET || '';
  if (value.length < 32) throw new Error('JWT_SECRET debe tener al menos 32 caracteres aleatorios');
  return value;
}
export function signAccessToken(payload: Omit<TokenPayload, 'iat' | 'exp'>): string {
  return jwt.sign(payload, secret(), { expiresIn: '15m', algorithm: 'HS256', issuer: 'minimarket', audience: 'minimarket-app' });
}
export function verifyAccessToken(token: string): TokenPayload {
  const payload = jwt.verify(token, secret(), {algorithms: ['HS256'], issuer: 'minimarket', audience: 'minimarket-app'}) as TokenPayload;
  if (!payload.sid || !Number.isInteger(payload.version)) throw new jwt.JsonWebTokenError('Sesión inválida');
  return payload;
}
export function getTokenExpirationSeconds(token: string): number {
  const decoded = jwt.decode(token) as TokenPayload | null;
  return Math.max(0, (decoded?.exp || 0) - Math.floor(Date.now()/1000));
}
