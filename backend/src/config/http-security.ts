import express, { Application } from 'express';
import cors from 'cors';
import helmet from 'helmet';
import path from 'path';
import { AppError } from '@shared/utils/AppError';

// Orígenes permitidos: FRONTEND_URL admite una lista separada por comas
// (p. ej. "http://localhost:8080,http://192.168.1.50:8080"). En desarrollo se
// acepta además cualquier puerto de localhost (Flutter web usa puertos variables).
export function allowedOrigins(): string[] {
  return (process.env.FRONTEND_URL || 'http://localhost').split(',').map(s => s.trim()).filter(Boolean);
}
export function isAllowedOrigin(origin: string | undefined): boolean {
  // Sin cabecera Origin: app móvil, curl o el proxy del servidor web local.
  if (!origin) return true;
  if (process.env.NODE_ENV === 'development' && /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) return true;
  return allowedOrigins().includes(origin);
}

export const JSON_BODY_LIMIT = '1mb';

// IP para registros: oculta el último bloque (192.168.1.37 → 192.168.1.x).
export function maskIp(ip: string | undefined): string {
  const value = String(ip || '').replace(/^::ffff:/, '');
  if (value === '127.0.0.1' || value === '::1') return value;
  if (/^\d+\.\d+\.\d+\.\d+$/.test(value)) return value.replace(/\.\d+$/, '.x');
  if (value.includes(':')) return value.split(':').slice(0, 3).join(':') + ':x';
  return 'desconocida';
}

export function applyHttpSecurity(app: Application, uploadsRoot = path.join(__dirname, '../../uploads')): void {
  app.disable('x-powered-by');
  // La API escucha en 127.0.0.1 y la LAN/Tailscale entra por el servidor web
  // local, que envía la IP real en X-Forwarded-For. Solo se confía en esa
  // cabecera cuando la conexión viene del propio equipo (loopback).
  app.set('trust proxy', 'loopback');
  // Red local sin HTTPS: sin HSTS ni upgrade-insecure-requests, que romperían
  // el acceso por http://IP-de-la-LAN. El resto de cabeceras de Helmet se mantiene.
  app.use(helmet({
    hsts: false,
    crossOriginResourcePolicy: { policy: 'cross-origin' },
    contentSecurityPolicy: { useDefaults: true, directives: { upgradeInsecureRequests: null } },
  }));

  app.use(cors({
    origin: (origin, callback) => isAllowedOrigin(origin)
      ? callback(null, true)
      : callback(new AppError('ORIGEN_NO_PERMITIDO', 'Origen no permitido', 403)),
    credentials: true,
    methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
    allowedHeaders: ['Content-Type', 'Authorization', 'X-Request-ID', 'X-Sucursal-Id'],
    exposedHeaders: ['X-Receipt-Width', 'X-Receipt-Height'],
  }));

  app.use(express.json({ limit: JSON_BODY_LIMIT }));
  app.use(express.urlencoded({ extended: true, limit: '100kb' }));

  // Solo las carpetas de imágenes públicas: sin listado, sin archivos ocultos y
  // con nosniff (Helmet). Nada fuera de uploads/img y uploads/qr es accesible.
  const setUploadHeaders = (res: express.Response) => {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'GET, HEAD, OPTIONS');
    res.setHeader('Cross-Origin-Resource-Policy', 'cross-origin');
    res.setHeader('Content-Security-Policy', "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; sandbox");
  };
  const staticOptions = { index: false, dotfiles: 'deny' as const, redirect: false, fallthrough: true };
  app.use('/uploads/img', express.static(path.join(uploadsRoot, 'img'), {
    ...staticOptions, maxAge: '1y', immutable: true, setHeaders: setUploadHeaders,
  }));
  app.use('/uploads/qr', express.static(path.join(uploadsRoot, 'qr'), {
    ...staticOptions, maxAge: '1y', immutable: true, setHeaders: setUploadHeaders,
  }));
  app.use('/uploads', (_req, res) => { res.status(404).json({ success: false, error: { code: 'NO_ENCONTRADO', message: 'Archivo no encontrado' } }); });
}
