import 'reflect-metadata';
import express, { Application } from 'express';
import cors from 'cors';
import helmet from 'helmet';
import compression from 'compression';
import morgan from 'morgan';
import path from 'path';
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
import { setupWebSocket } from '@shared/websocket/socket.server';
import { encryptSecret } from '@shared/security/totp';
import { signHash } from '@modules/auditoria/chain';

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

  // ─── App Express ─────────────────────────────────────────
  const app: Application = express();
  const httpServer = createServer(app);

  // Seguridad
  app.use(helmet({
    crossOriginResourcePolicy: { policy: 'cross-origin' },
  }));

  // CORS
  const allowedOrigins = (process.env.FRONTEND_URL || 'http://localhost').split(',').map(s => s.trim());
  app.use(cors({
    origin: (origin, callback) => {
      // Allow requests with no origin (curl, mobile apps, Postman)
      if (!origin) return callback(null, true);
      // In development, allow all localhost origins (Flutter web uses random ports)
      if (process.env.NODE_ENV === 'development' && /^https?:\/\/localhost(:\d+)?$/.test(origin)) {
        return callback(null, true);
      }
      if (allowedOrigins.includes(origin)) {
        return callback(null, true);
      }
      callback(new Error(`CORS bloqueado para origen: ${origin}`));
    },
    credentials: true,
    methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
    allowedHeaders: ['Content-Type', 'Authorization', 'X-Request-ID'],
  }));

  app.use(compression() as any);
  app.use(express.json({ limit: '10mb' }));
  app.use(express.urlencoded({ extended: true }));
  app.use((_req, res, next) => {
    const requestId = randomUUID();
    res.setHeader('X-Request-ID', requestId);
    res.setHeader('Cache-Control', 'no-store');
    requestContext.run({ requestId }, next);
  });
  app.use(morgan('combined', {
    stream: { write: (message) => logger.http(message.trim()) },
  }));

  // ─── WebSocket ────────────────────────────────────────────
  const io = new SocketIOServer(httpServer, {
    cors: { origin: allowedOrigins, credentials: true },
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

  // ─── Static files (uploads) ────────────────────────────────
  app.use('/uploads/img', express.static(path.join(__dirname, '../uploads/img'),{maxAge:'1y',immutable:true}));
  app.use('/uploads', express.static(path.join(__dirname, '../uploads')));

  // ─── Rutas API ────────────────────────────────────────────
  app.use('/api/v1/auth', authRoutes);
  app.use('/api/v1/auditoria', auditoriaRoutes);
  app.use('/api/v1', authenticate, businessContext);
  app.use('/api/v1/ia', iaRoutes);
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

  // ─── Swagger ──────────────────────────────────────────────
  setupSwagger(app);

  // ─── Error Handler ────────────────────────────────────────
  app.use(errorHandler);

  // ─── Iniciar servidor ─────────────────────────────────────
  httpServer.listen(Number(PORT), process.env.HOST || '0.0.0.0', () => {
    logger.info(`🚀 API MiniMarket corriendo en http://localhost:${PORT}`);
    logger.info(`📚 Swagger disponible en http://localhost:${PORT}/api/docs`);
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
