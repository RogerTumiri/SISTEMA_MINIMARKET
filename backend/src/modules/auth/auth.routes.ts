import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import { AuthController } from './auth.controller';
import { authenticate } from '@shared/middleware/authenticate.middleware';

const router = Router();
const ctrl   = new AuthController();

// Rate limiting: 10 intentos por minuto por IP en login
const loginLimiter = rateLimit({
  windowMs: 60 * 1000,
  max: 10,
  message: {
    success: false,
    error: {
      code:    'DEMASIADAS_PETICIONES',
      message: 'Demasiados intentos. Espere un minuto.',
    },
  },
  standardHeaders: true,
  legacyHeaders: false,
});

// Recovery limits per IP (in memory: one API process per store). The limit of
// 3 codes per hour per account is enforced in PostgreSQL by AuthService.
const recoveryLimit = (windowMs: number, max: number) => rateLimit({
  windowMs, max, standardHeaders: true, legacyHeaders: false,
  message: { success: false, error: { code: 'DEMASIADAS_PETICIONES',
    message: 'Demasiados intentos de recuperación desde este equipo. Espera unos minutos e inténtalo de nuevo.' } },
});
export const recoveryRequestLimiter = recoveryLimit(60 * 60 * 1000, 10);
export const recoveryCodeLimiter = recoveryLimit(15 * 60 * 1000, 20);

/**
 * @swagger
 * /auth/login:
 *   post:
 *     summary: Iniciar sesión
 *     tags: [Auth]
 */
router.post('/login',           loginLimiter,   ctrl.login);
router.get('/sucursales', authenticate, ctrl.branches);
router.post('/sucursal', authenticate, ctrl.switchBranch);
router.post('/mfa/verify',      loginLimiter,   ctrl.verifyMfa);
router.post('/logout',          authenticate,   ctrl.logout);
router.post('/refresh',         loginLimiter,   ctrl.refresh);
router.post('/forgot-password', recoveryRequestLimiter, ctrl.forgotPassword);
router.post('/reset-password',  recoveryCodeLimiter,    ctrl.resetPassword);
router.get('/me',               authenticate,   ctrl.me);
router.patch('/change-password', authenticate,  ctrl.changePassword);

export default router;
