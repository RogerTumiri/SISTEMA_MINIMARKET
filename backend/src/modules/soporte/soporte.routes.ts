import { Router } from 'express';
import fs from 'fs';
import path from 'path';
import { randomBytes } from 'crypto';
import Joi from 'joi';
import rateLimit from 'express-rate-limit';
import { AuthRequest } from '@shared/middleware/authenticate.middleware';
import { AppDataSource } from '@database/data-source';
import { successResponse, AppError } from '@shared/utils/AppError';
import { emailDeliveryConfigured, sendSupportRequest, sendSupportAcknowledgement, SupportRequestMail } from '@config/mailer';
import { supportContact } from '@config/support';
import { audit, requestContext } from '@modules/auditoria/audit';

/** Manual de usuario publicado en el Centro de ayuda (se distribuye con el backend). */
export const MANUAL_PDF = path.resolve(__dirname, '../../../assets/ayuda/Manual_de_Usuario_PredictStock.pdf');

export const CATEGORIAS: Record<string, string> = {
  PROBLEMA_TECNICO: 'Problema técnico',
  CONSULTA_USO: 'Consulta de uso',
  ERROR_DATOS: 'Error en datos o reportes',
  ACCESO: 'Acceso o contraseña',
  SUGERENCIA: 'Sugerencia de mejora',
};
export const PRIORIDADES: Record<string, string> = {
  BAJA: 'Baja',
  MEDIA: 'Media',
  ALTA: 'Alta (impide trabajar)',
};
const TECNICO: Record<string, string> = {
  modulo: 'Módulo en uso', navegador: 'Navegador', pantalla: 'Tamaño de pantalla',
  direccion: 'Dirección del sistema', version: 'Versión de la aplicación',
};

export const supportSchema = Joi.object({
  categoria: Joi.string().valid(...Object.keys(CATEGORIAS)).required(),
  prioridad: Joi.string().valid(...Object.keys(PRIORIDADES)).required(),
  asunto: Joi.string().trim().min(5).max(120).required(),
  descripcion: Joi.string().trim().min(20).max(3000).required(),
  telefono: Joi.string().trim().pattern(/^[0-9 +()-]{6,20}$/).allow('', null),
  tecnico: Joi.object(Object.fromEntries(Object.keys(TECNICO).map(k => [k, Joi.string().trim().max(300).allow('')]))).default({}),
}).options({ stripUnknown: true });

const ROLES: Record<string, string> = { ADMINISTRADOR: 'Administrador', VENDEDOR: 'Vendedor' };
const laPaz = (options: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat('es-BO', { timeZone: 'America/La_Paz', ...options });

export function supportTicket(now = new Date()) {
  const parts = Object.fromEntries(laPaz({ year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(now).map(p => [p.type, p.value]));
  return `SOP-${parts.year}${parts.month}${parts.day}-${randomBytes(3).toString('hex').toUpperCase()}`;
}

const router = Router();
// Cinco solicitudes por usuario y hora: evita envíos repetidos por error o abuso.
const requestLimit = rateLimit({
  windowMs: 60 * 60 * 1000, max: 5, standardHeaders: true, legacyHeaders: false,
  keyGenerator: (req: any) => 'soporte:' + (req.user?.id || 'anonimo'),
  message: { success: false, error: { code: 'LIMITE_SOPORTE', message: 'Ya enviaste varias solicitudes en la última hora. Espera un momento o comunícate por WhatsApp.' } },
});

router.get('/contacto', (_req, res) => {
  const manual = fs.existsSync(MANUAL_PDF) ? fs.statSync(MANUAL_PDF) : null;
  return successResponse(res, {
    ...supportContact(),
    envio_correo_disponible: emailDeliveryConfigured(),
    manual: manual ? { disponible: true, bytes: manual.size, actualizado: manual.mtime.toISOString() } : { disponible: false },
  });
});

router.get('/manual', (_req, res, next) => {
  if (!fs.existsSync(MANUAL_PDF)) return next(new AppError('MANUAL_NO_DISPONIBLE', 'El manual de usuario todavía no está publicado en este servidor.', 404));
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Cache-Control', 'no-store');
  return res.download(MANUAL_PDF, 'Manual_de_Usuario_PredictStock.pdf', error => { if (error && !res.headersSent) next(error); });
});

router.post('/solicitudes', requestLimit, async (req: AuthRequest, res, next) => {
  try {
    const { value, error } = supportSchema.validate(req.body);
    if (error) throw new AppError('VALIDACION', 'Revisa la solicitud: el asunto debe tener entre 5 y 120 caracteres y la descripción al menos 20.', 400);
    if (!emailDeliveryConfigured()) {
      throw new AppError('CORREO_NO_DISPONIBLE', 'El envío por correo no está configurado en este servidor. Comunícate por WhatsApp o por teléfono con el soporte técnico.', 503);
    }
    const [user] = await AppDataSource.query(`SELECT u.nombre_completo,u.username,u.email,r.nombre AS rol,s.nombre AS sucursal,e.nombre AS empresa
      FROM usuarios u JOIN roles r ON r.id=u.rol_id JOIN sucursales s ON s.id=$2 JOIN empresas e ON e.id=s.empresa_id
      WHERE u.id=$1 AND u.deleted_at IS NULL`, [req.user!.id, req.user!.sucursalId]);
    if (!user) throw new AppError('SIN_PERMISOS', 'No se encontró tu cuenta en esta sucursal.', 403);
    const contacto = supportContact();
    const tecnico: Record<string, string> = {};
    for (const [key, label] of Object.entries(TECNICO)) if (value.tecnico?.[key]) tecnico[label] = value.tecnico[key];
    tecnico['Identificador de la solicitud HTTP'] = requestContext.getStore()?.requestId || '';
    const mail: SupportRequestMail = {
      ticket: supportTicket(),
      categoria: CATEGORIAS[value.categoria],
      prioridad: PRIORIDADES[value.prioridad],
      asunto: value.asunto,
      descripcion: value.descripcion,
      fecha: laPaz({ dateStyle: 'long', timeStyle: 'short' }).format(new Date()),
      usuario: { nombre: user.nombre_completo, username: user.username, rol: ROLES[user.rol] || user.rol, email: user.email, telefono: value.telefono || null },
      negocio: { empresa: user.empresa, sucursal: user.sucursal },
      tecnico,
    };
    await sendSupportRequest(contacto.correo, mail);
    const acuse = user.email ? await sendSupportAcknowledgement(user.email, mail, contacto) : false;
    await audit('SOPORTE_SOLICITUD', 'soporte', mail.ticket, { resultado: 'ACEPTADO', estado: value.prioridad });
    return successResponse(res, { ticket: mail.ticket, acuse, correo_respuesta: user.email || null }, 'Solicitud enviada al soporte técnico', 201);
  } catch (e) { next(e); }
});

export default router;
