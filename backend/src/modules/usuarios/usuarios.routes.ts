import { Router } from 'express';
import { authenticate } from '@shared/middleware/authenticate.middleware';
import { authorize } from '@shared/middleware/authorize.middleware';
import { AppDataSource } from '@database/data-source';
import { Usuario } from '@database/entities/usuario.entity';
import { Rol } from '@database/entities/rol.entity';
import { successResponse, AppError } from '@shared/utils/AppError';
import { AuthRequest } from '@shared/middleware/authenticate.middleware';
import Joi from 'joi';
import { hashPassword } from '@shared/security/password';
import { IsNull } from 'typeorm';
import { Request, Response, NextFunction } from 'express';
import rateLimit from 'express-rate-limit';
import { EmailVerificationService } from './email-verification';
import { emailDeliveryConfigured } from '@config/mailer';

const router  = Router();
const repo    = AppDataSource.getRepository(Usuario);
const rolRepo = AppDataSource.getRepository(Rol);
const emailVerification = new EmailVerificationService();
const emailRequestLimit = rateLimit({ windowMs: 60 * 60 * 1000, max: 30,
  standardHeaders: true, legacyHeaders: false,
  message: {success:false,error:{code:'LIMITE_CORREO',message:'Demasiadas solicitudes de código. Espera una hora.'}} });

async function requireUniqueAccount(email: string, username: string, exceptId?: string) {
  const [existing] = await AppDataSource.query(`SELECT id FROM usuarios
    WHERE (lower(email)=$1 OR username=$2) AND ($3::uuid IS NULL OR id<>$3::uuid) LIMIT 1`, [email, username, exceptId || null]);
  if (existing) throw new AppError('USUARIO_DUPLICADO', 'El correo o el nombre de usuario ya está registrado.', 409);
}

async function lockAdministrators() {
  await AppDataSource.query("SELECT pg_advisory_xact_lock(hashtextextended(current_setting('app.empresa_id'),31))");
}

async function requireReplacement(user: Usuario) {
  if (!user.activo || user.rol.nombre !== 'ADMINISTRADOR') return;
  const [replacement] = await AppDataSource.query(`SELECT u.id FROM usuarios u JOIN roles r ON r.id=u.rol_id
    JOIN sucursales s ON s.id=u.sucursal_id AND s.activa
    WHERE u.id<>$1 AND u.activo AND u.deleted_at IS NULL AND r.nombre='ADMINISTRADOR'
    AND u.mfa_enabled AND u.ultimo_login IS NOT NULL LIMIT 1`,[user.id]);
  if (!replacement) throw new AppError('ADMINISTRADOR_REQUERIDO',
    'Antes de deshabilitar o cambiar el rol de este administrador, otro administrador debe iniciar sesión y configurar su autenticador.',409);
}

async function manageableUser(id: string) {
  const user = await repo.findOne({where:{id,deleted_at:IsNull() as any},relations:['rol']});
  if (!user) throw new AppError('NO_ENCONTRADO','Usuario no encontrado',404);
  if (user.rol.nombre === 'AUDITOR_GENERAL') throw new AppError('SIN_PERMISOS','La cuenta de auditor se administra mediante el procedimiento controlado',403);
  const [scope]=await AppDataSource.query("SELECT s.nombre,u.sucursal_id=nullif(current_setting('app.sucursal_id',true),'')::uuid AS editable FROM usuarios u JOIN sucursales s ON s.id=u.sucursal_id WHERE u.id=$1",[id]);
  if(!scope?.editable)throw new AppError('SIN_PERMISOS',`Esta cuenta compartida se administra desde la sucursal ${scope?.nombre || 'de origen'}.`,403);
  return user;
}

export const userSchema = Joi.object({
  nombre_completo: Joi.string().max(150).required(),
  email:           Joi.string().trim().lowercase().email().max(150).required(),
  username:        Joi.string().min(3).max(50).required(),
  password:        Joi.string().min(8).max(72).pattern(/[A-Z]/).pattern(/[a-z]/).pattern(/[0-9]/).required()
    .messages({'string.pattern.base':'La contraseña debe incluir mayúsculas, minúsculas y números'}),
  password_confirmation: Joi.string().valid(Joi.ref('password')).when('password', {
    is: Joi.exist(), then: Joi.required(), otherwise: Joi.forbidden(),
  }).messages({'any.only':'Las contraseñas no coinciden','any.required':'Confirma la contraseña de PredictStock'}),
  email_verification_code: Joi.string().trim().pattern(/^\d{6}$/).required()
    .messages({'any.required':'Confirma el correo con el código recibido','string.pattern.base':'El código del correo tiene 6 dígitos'}),
  rol:             Joi.string().valid('ADMINISTRADOR', 'VENDEDOR').required(),
  activo:          Joi.boolean().default(true),
});

// GET /usuarios
router.get('/', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const page  = parseInt(req.query.page as string) || 1;
      const limit = parseInt(req.query.limit as string) || 25;
      const [data, total] = await repo.findAndCount({
        where: { deleted_at: IsNull() as any },
        relations: ['rol'],
        order: { created_at: 'DESC' },
        skip: (page - 1) * limit,
        take: limit,
      });
      const users = data.map(u => ({
        id: u.id, nombre_completo: u.nombre_completo, email: u.email,
        username: u.username, rol: u.rol?.nombre, activo: u.activo,
        email_verificado_en: u.email_verificado_en,
        ultimo_login: u.ultimo_login, created_at: u.created_at,
      }));
      return res.json({ success: true, data: users, meta: { total, page, limit }, timestamp: new Date().toISOString() });
    } catch (e) { next(e); }
  }
);

// GET /usuarios/email-status: solo indica si el envío de correo está configurado
// (sí/no). Nunca devuelve la cuenta remitente ni la contraseña.
router.get('/email-status', authenticate, authorize('ADMINISTRADOR'),
  (_req: Request, res: Response) =>
    successResponse(res, { disponible: emailDeliveryConfigured() }));

// Administrator starts verification before creating an account or changing its email.
router.post('/email-verification', authenticate, authorize('ADMINISTRADOR'), emailRequestLimit,
  async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const {error,value} = Joi.object({email:Joi.string().trim().lowercase().email().max(150).required()}).validate(req.body);
      if (error) throw new AppError('VALIDACION', 'Introduce un correo válido', 400);
      await emailVerification.request(req.user!.id, value.email);
      return successResponse(res, null, 'Código enviado. Revisa el correo y la carpeta de spam; vence en 15 minutos.');
    } catch (e) { next(e); }
  });

// POST /usuarios
router.post('/', authenticate, authorize('ADMINISTRADOR'),
  async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = userSchema.validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);
      const rol = await rolRepo.findOne({ where: { nombre: value.rol } });
      if (!rol) throw new AppError('ROL_NO_ENCONTRADO', 'Rol inválido', 400);
      await requireUniqueAccount(value.email, value.username);
      const hash = await hashPassword(value.password);
      const verifiedAt = await emailVerification.consume(req.user!.id, value.email, value.email_verification_code);
      const u = repo.create({ nombre_completo: value.nombre_completo, email: value.email, email_verificado_en: verifiedAt, username: value.username, activo: value.activo, password_hash: hash, rol_id: rol.id });
      const saved = await repo.save(u);
      return successResponse(res, { id: saved.id, username: saved.username, rol: rol.nombre, email_verificado_en: saved.email_verificado_en }, 'Usuario creado con correo verificado', 201);
    } catch (e) { next(e); }
  }
);

// GET /usuarios/:id
router.get('/:id', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const u = await repo.findOne({ where: { id: req.params.id, deleted_at: IsNull() as any }, relations: ['rol'] });
      if (!u) throw new AppError('NO_ENCONTRADO', 'Usuario no encontrado', 404);
      return successResponse(res, { id: u.id, nombre_completo: u.nombre_completo, email: u.email, email_verificado_en: u.email_verificado_en, username: u.username, rol: u.rol?.nombre, activo: u.activo, ultimo_login: u.ultimo_login });
    } catch (e) { next(e); }
  }
);

// PUT /usuarios/:id
router.put('/:id', authenticate, authorize('ADMINISTRADOR'),
  async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = userSchema.fork(['password','email_verification_code'], s => s.optional()).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);
      const updates: any = { nombre_completo: value.nombre_completo, email: value.email, username: value.username, updated_at: new Date() };
      await lockAdministrators();
      const current = await manageableUser(req.params.id);
      await requireUniqueAccount(value.email, value.username, current.id);
      const emailChanged = current.email.trim().toLowerCase() !== value.email;
      if (emailChanged) {
        updates.reset_token = null;
        updates.reset_token_expira = null;
      }
      if (value.rol !== 'ADMINISTRADOR') await requireReplacement(current);
      if (value.password) updates.password_hash = await hashPassword(value.password);
      if (value.rol) {
        const rol = await rolRepo.findOne({ where: { nombre: value.rol } });
        if (rol) updates.rol_id = rol.id;
      }
      if (emailChanged || value.email_verification_code) {
        updates.email_verificado_en = await emailVerification.consume(req.user!.id, value.email, value.email_verification_code);
      }
      await repo.update(req.params.id, updates);
      return successResponse(res, null, 'Usuario actualizado');
    } catch (e) { next(e); }
  }
);

// PATCH /usuarios/:id/toggle-activo
router.patch('/:id/toggle-activo', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      await lockAdministrators();
      const u = await manageableUser(req.params.id);
      if (u.activo) await requireReplacement(u);
      await repo.update(req.params.id, { activo: !u.activo });
      return successResponse(res, { activo: !u.activo }, `Usuario ${!u.activo ? 'activado' : 'desactivado'}`);
    } catch (e) { next(e); }
  }
);

// POST /usuarios/:id/reset-password
router.post('/:id/reset-password', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const { error, value } = Joi.object({ newPassword: Joi.string().min(8).max(128).required() }).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);
      await manageableUser(req.params.id);
      const hash = await hashPassword(value.newPassword);
      await repo.update(req.params.id, { password_hash: hash, intentos_fallidos: 0, bloqueado_hasta: null as any });
      return successResponse(res, null, 'Contraseña restablecida');
    } catch (e) { next(e); }
  }
);

export default router;
