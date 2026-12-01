import 'reflect-metadata';
import express, { Application } from 'express';
import compression from 'compression';
import morgan from 'morgan';
import { createServer } from 'http';
import { Server as SocketIOServer } from 'socket.io';

import { AppDataSource, IdentityDataSource } from '@database/data-source';
import { randomUUID } from 'crypto';
import { requestContext } from '@modules/auditoria/audit';
import { authenticate } from '@shared/middleware/authenticate.middleware';
import { businessContext } from '@shared/middleware/business-context.middleware';
import auditoriaRoutes from '@modules/auditoria/auditoria.routes';
import iaRoutes from '@modules/ia/ia.routes';
import { redisClient } from '@config/redis';
import { logger } from '@shared/utils/logger';
import { errorHandler } from '@shared/middleware/errorHandler.middleware';
import { setupSwagger } from '@config/swagger';

// Routes
import authRoutes from '@modules/auth/auth.routes';
import installationRoutes from '@modules/negocio/installation.routes';
import negocioRoutes from '@modules/negocio/negocio.routes';
import usuariosRoutes from '@modules/usuarios/usuarios.routes';
import productosRoutes from '@modules/productos/productos.routes';
import categoriasRoutes from '@modules/categorias/categorias.routes';
import proveedoresRoutes from '@modules/proveedores/proveedores.routes';
import ventasRoutes from '@modules/ventas/ventas.routes';
import cajasRoutes from '@modules/cajas/cajas.routes';
import comprasRoutes from '@modules/compras/compras.routes';
import inventarioRoutes from '@modules/inventario/inventario.routes';
import reportesRoutes from '@modules/reportes/reportes.routes';
import configuracionRoutes from '@modules/configuracion/configuracion.routes';
import unidadesRoutes from '@modules/unidades/unidades.routes';
import soporteRoutes from '@modules/soporte/soporte.routes';
import { setupWebSocket } from '@shared/websocket/socket.server';
import { encryptSecret } from '@shared/security/totp';
import { signHash } from '@modules/auditoria/chain';
import { missingSmtpVars } from '@config/mailer';
import { applyHttpSecurity, isAllowedOrigin, maskIp } from '@config/http-security';

const PORT = process.env.PORT || 3001;

async function bootstrap(): Promise<void> {
  if ((process.env.JWT_SECRET || '').length < 32) throw new Error('Configure JWT_SECRET con al menos 32 caracteres aleatorios');
  encryptSecret('startup-validation');
  signHash('startup-validation');
  if (!process.env.AUDIT_READER_DATABASE_URL || (process.env.IA_SERVICE_KEY || '').length < 32) {
    throw new Error('Configure AUDIT_READER_DATABASE_URL e IA_SERVICE_KEY; consulte MEJORAS_SEGURIDAD.md');
  }
  // ─── Inicializar Base de Datos ────────────────────────────
  try {
    await AppDataSource.initialize();
    if (IdentityDataSource !== AppDataSource && !IdentityDataSource.isInitialized) await IdentityDataSource.initialize();
    {
      const [role] = await AppDataSource.query('SELECT rolname,rolsuper,rolbypassrls FROM pg_roles WHERE rolname=current_user');
      const [identity] = await IdentityDataSource.query('SELECT rolname,rolsuper,rolbypassrls FROM pg_roles WHERE rolname=current_user');
      if (role.rolsuper || role.rolbypassrls || identity.rolsuper || identity.rolbypassrls || role.rolname === identity.rolname || !process.env.IDENTITY_DATABASE_URL) throw new Error('Se requieren cuentas comercial e identidad distintas, sin SUPERUSER/BYPASSRLS; consulte MEJORAS_SEGURIDAD.md');
    }
    logger.info('✅ Conexión a PostgreSQL establecida');
  } catch (err) {
    logger.error('❌ Error conectando a PostgreSQL', err);
    process.exit(1);
  }

  // ─── Inicializar Redis ────────────────────────────────────
  try {
    await redisClient.ping();
    logger.info('✅ Conexión a Redis establecida');
  } catch (err) {
    logger.warn('Redis no disponible. La expiración y revocación de sesiones siguen activas en PostgreSQL.');
  }

  // ─── Correo de recuperación (no bloquea el arranque) ─────
  const missingSmtp = missingSmtpVars();
  if (missingSmtp.length) {
    logger.warn(`Recuperación de contraseña sin correo: faltan ${missingSmtp.join(', ')} en backend/.env. ` +
      'El resto del sistema funciona; configure SMTP y verifique con "npm run smtp:test -- correo@destino".');
  }

  // ─── App Express ─────────────────────────────────────────
  const app: Application = express();
  const httpServer = createServer(app);

  // Seguridad: Helmet (sin HSTS), CORS por FRONTEND_URL, límite de body y uploads.
  applyHttpSecurity(app);

  app.use(compression() as any);
  app.use((req, res, next) => {
    const requestId = randomUUID();
    res.setHeader('X-Request-ID', requestId);
    if (!req.path.startsWith('/uploads/')) {
      res.setHeader('Cache-Control', 'no-store');
    }
    requestContext.run({ requestId }, next);
  });
  // Formato "combined" con la IP parcialmente oculta y sin cadena de consulta
  // (los filtros de búsqueda pueden contener datos del negocio).
  morgan.token('ip-oculta', (req: any) => maskIp(req.ip));
  morgan.token('ruta', (req: any) => String(req.originalUrl || req.url).split('?')[0]);
  app.use(morgan(':ip-oculta - - [:date[clf]] ":method :ruta HTTP/:http-version" :status :res[content-length] ":referrer" ":user-agent"', {
    stream: { write: (message) => logger.http(message.trim()) },
  }));

  // ─── WebSocket ────────────────────────────────────────────
  const io = new SocketIOServer(httpServer, {
    cors: { origin: (origin, cb) => cb(null, isAllowedOrigin(origin)), credentials: true },
  });
  setupWebSocket(io);
  app.set('io', io);

  // ─── Health Check ─────────────────────────────────────────
  app.get('/health', (_req, res) => {
    res.json({
      status: 'ok',
      timestamp: new Date().toISOString(),
      service: 'minimarket-api',
      version: '1.0.0',
    });
  });

  // ─── Rutas API ────────────────────────────────────────────
  app.use('/api/v1/auth', authRoutes);
  app.use('/api/v1/instalacion', installationRoutes);
  app.use('/api/v1/auditoria', auditoriaRoutes);
  // La IA puede tardar mientras calcula: su ruta no retiene la transacción de la
  // petición y audita en una transacción breve (ver ia.routes.ts).
  app.use('/api/v1/ia', iaRoutes);
  app.use('/api/v1', authenticate, businessContext);
  app.use('/api/v1/negocio', negocioRoutes);
  app.use('/api/v1/usuarios', usuariosRoutes);
  app.use('/api/v1/productos', productosRoutes);
  app.use('/api/v1/categorias', categoriasRoutes);
  app.use('/api/v1/proveedores', proveedoresRoutes);
  app.use('/api/v1/ventas', ventasRoutes);
  app.use('/api/v1/cajas', cajasRoutes);
  app.use('/api/v1/compras', comprasRoutes);
  app.use('/api/v1/inventario', inventarioRoutes);
  app.use('/api/v1/reportes', reportesRoutes);
  app.use('/api/v1/configuracion', configuracionRoutes);
  app.use('/api/v1/unidades-medida', unidadesRoutes);
  app.use('/api/v1/soporte', soporteRoutes);

  // ─── Swagger (solo fuera de producción: no publicar el mapa de la API) ──
  if (process.env.NODE_ENV !== 'production') setupSwagger(app);

  // ─── Error Handler ────────────────────────────────────────
  app.use(errorHandler);

  // ─── Iniciar servidor ─────────────────────────────────────
  httpServer.listen(Number(PORT), process.env.HOST || '0.0.0.0', () => {
    logger.info(`🚀 API PredictStock corriendo en http://localhost:${PORT}`);
    if (process.env.NODE_ENV !== 'production') logger.info(`📚 Swagger disponible en http://localhost:${PORT}/api/docs`);
  });

  // Graceful shutdown
  const shutdown = async () => {
    logger.info('🛑 Cerrando servidor...');
    io.close();
    httpServer.close();
    await AppDataSource.destroy();
    if (IdentityDataSource.isInitialized) await IdentityDataSource.destroy();
    redisClient.disconnect();
    process.exit(0);
  };
  process.once('SIGTERM', shutdown);
  process.once('SIGINT', shutdown);
}

bootstrap().catch((err) => {
  logger.error('Error crítico al iniciar la aplicación', err);
  process.exit(1);
});
