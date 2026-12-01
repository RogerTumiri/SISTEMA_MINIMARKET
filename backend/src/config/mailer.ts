import nodemailer from 'nodemailer';
import { logger } from '@shared/utils/logger';
import { AppError } from '@shared/utils/AppError';

/** SMTP variables (names kept from .env.example). */
export const SMTP_REQUIRED_VARS = ['SMTP_HOST', 'SMTP_USER', 'SMTP_PASS'] as const;

export function missingSmtpVars(): string[] {
  const missing: string[] = SMTP_REQUIRED_VARS.filter(key => !process.env[key]?.trim());
  // The sample address is not a configured sender, even though it is nonempty.
  if (process.env.SMTP_USER?.trim().toLowerCase() === 'tu_email@gmail.com') missing.push('SMTP_USER');
  const port = Number(process.env.SMTP_PORT || 587);
  if (!Number.isInteger(port) || port < 1 || port > 65535) missing.push('SMTP_PORT');
  return missing;
}

/** true si hay cuenta remitente real (no los valores de ejemplo). */
export function emailDeliveryConfigured(): boolean {
  return missingSmtpVars().length === 0;
}

function unavailable(reason?: 'configuration' | 'authentication') {
  return new AppError('CORREO_NO_DISPONIBLE',
    reason === 'configuration'
      ? 'No se pudo enviar el código. Falta configurar la cuenta remitente del sistema.'
      : reason === 'authentication'
        ? 'No se pudo enviar el código. La cuenta remitente no pudo autenticarse; el administrador debe actualizar la configuración de envío.'
        : 'No se pudo enviar el código. El servicio de correo no está disponible; contacta al administrador para revisar su configuración.', 503);
}

/** Shared by the API and `npm run smtp:test`. Never logs credentials. */
export function createSmtpTransport() {
  if (missingSmtpVars().length) throw unavailable('configuration');
  const port = Number(process.env.SMTP_PORT || 587);
  return nodemailer.createTransport({
    host: process.env.SMTP_HOST,
    port,
    secure: port === 465,
    requireTLS: port !== 465,
    auth: { user: process.env.SMTP_USER, pass: process.env.SMTP_PASS },
    connectionTimeout: 10000, greetingTimeout: 10000, socketTimeout: 15000,
  });
}

// Check service availability before looking up an account: a broken SMTP
// configuration gives the same response for registered and unknown addresses.
export async function assertPasswordResetEmailAvailable(): Promise<void> {
  if (missingSmtpVars().length) {
    logger.error('Servicio de correo no configurado', { faltan: missingSmtpVars().join(',') });
    throw unavailable('configuration');
  }
  const transport = createSmtpTransport();
  try { await transport.verify(); }
  catch (err) {
    logger.error('Servicio de correo no disponible', { code: (err as any)?.code, responseCode: (err as any)?.responseCode });
    throw unavailable((err as any)?.code === 'EAUTH' ? 'authentication' : undefined);
  } finally { transport.close(); }
}

const escapeHtml = (value: string) => value.replace(/[&<>"']/g, char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]!));

/** Sends the 6-digit code. The code is only in the message, never in logs. */
export async function sendPasswordResetCode(to: string, code: string, nombre: string, minutes: number): Promise<void> {
  const html = `
    <!DOCTYPE html>
    <html lang="es">
    <head><meta charset="UTF-8"></head>
    <body style="font-family: Arial, sans-serif; background:#F5F7FB; padding: 40px;">
      <div style="max-width: 480px; margin: auto; background: #fff; border-radius: 12px;
                  padding: 32px; box-shadow: 0 2px 12px rgba(59,111,240,0.12);">
        <h1 style="color:#3B6FF0; margin:0 0 24px; font-size:24px; text-align:center;">PredictStock</h1>
        <h2 style="color:#1A1F36;">Código para restablecer tu contraseña</h2>
        <p style="color:#5A6478;">Hola <strong>${escapeHtml(nombre)}</strong>,</p>
        <p style="color:#5A6478;">Ingresa este código en la pantalla de recuperación. Vence en ${minutes} minutos y solo se puede usar una vez.</p>
        <p style="text-align:center; margin: 28px 0; font-size: 34px; letter-spacing: 10px; font-weight: bold; color:#1A1F36;">${escapeHtml(code)}</p>
        <p style="color:#68758A; font-size:13px;">Si no lo solicitaste, ignora este mensaje: tu contraseña no cambiará. No compartas este código con nadie.</p>
      </div>
    </body>
    </html>
  `;
  const transporter = createSmtpTransport();
  try {
    const result = await transporter.sendMail({
      from: `"PredictStock" <${process.env.SMTP_USER}>`,
      to,
      subject: 'Código de recuperación — PredictStock',
      text: `Hola ${nombre}. Tu código para restablecer la contraseña es ${code}. Vence en ${minutes} minutos y solo se puede usar una vez. Si no lo solicitaste, ignora este mensaje.`,
      html,
    });
    if (!result.accepted?.length || result.rejected?.length) throw Object.assign(new Error('Destinatario rechazado'), { code: 'EENVELOPE' });
    logger.info('Correo de recuperación enviado');
  } catch (err) {
    logger.error('No se pudo enviar el correo de recuperación', { code: (err as any)?.code, responseCode: (err as any)?.responseCode });
    throw unavailable();
  } finally { transporter.close(); }
}

export interface SupportRequestMail {
  ticket: string;
  categoria: string;
  prioridad: string;
  asunto: string;
  descripcion: string;
  fecha: string;
  usuario: { nombre: string; username: string; rol: string; email?: string | null; telefono?: string | null };
  negocio: { empresa: string; sucursal: string };
  tecnico: Record<string, string>;
}

const row = (label: string, value: string) =>
  `<tr><td style="padding:6px 10px;border:1px solid #D5DAE3;background:#F5F7FB;width:34%;font-weight:bold">${escapeHtml(label)}</td><td style="padding:6px 10px;border:1px solid #D5DAE3">${escapeHtml(value)}</td></tr>`;

/** Envía una solicitud de soporte al responsable técnico; responder llega al usuario. */
export async function sendSupportRequest(to: string, data: SupportRequestMail): Promise<void> {
  const transport = createSmtpTransport();
  const detalle = escapeHtml(data.descripcion).replace(/\r?\n/g, '<br>');
  const tecnico = Object.entries(data.tecnico).map(([k, v]) => row(k, v)).join('');
  try {
    const result = await transport.sendMail({
      from: `"PredictStock · Soporte" <${process.env.SMTP_USER}>`, to,
      ...(data.usuario.email ? { replyTo: data.usuario.email } : {}),
      subject: `[Soporte PredictStock] ${data.ticket} · ${data.prioridad} · ${data.asunto}`,
      text: [`Solicitud ${data.ticket} (${data.categoria}, prioridad ${data.prioridad})`, `Asunto: ${data.asunto}`, '',
        data.descripcion, '', `Usuario: ${data.usuario.nombre} (${data.usuario.username}, ${data.usuario.rol})`,
        `Correo: ${data.usuario.email || 'no registrado'} · Teléfono: ${data.usuario.telefono || 'no indicado'}`,
        `Negocio: ${data.negocio.empresa} · ${data.negocio.sucursal}`, `Fecha: ${data.fecha}`, '',
        ...Object.entries(data.tecnico).map(([k, v]) => `${k}: ${v}`)].join('\n'),
      html: `<div style="font-family:Arial,sans-serif;max-width:640px;margin:auto;color:#1A1F36">
        <h2 style="color:#1F4E79;margin:0 0 4px">Solicitud de soporte ${escapeHtml(data.ticket)}</h2>
        <p style="margin:0 0 16px;color:#5A6478">${escapeHtml(data.categoria)} · Prioridad ${escapeHtml(data.prioridad)} · ${escapeHtml(data.fecha)}</p>
        <h3 style="margin:0 0 6px">${escapeHtml(data.asunto)}</h3>
        <p style="padding:12px;border:1px solid #D5DAE3;border-radius:6px;background:#FAFBFD">${detalle}</p>
        <h3 style="margin:18px 0 6px">Quién solicita</h3>
        <table style="border-collapse:collapse;width:100%;font-size:13px">
          ${row('Nombre', data.usuario.nombre)}${row('Usuario', data.usuario.username)}${row('Rol', data.usuario.rol)}
          ${row('Correo', data.usuario.email || 'No registrado')}${row('Teléfono de contacto', data.usuario.telefono || 'No indicado')}
          ${row('Negocio', data.negocio.empresa)}${row('Sucursal', data.negocio.sucursal)}
        </table>
        <h3 style="margin:18px 0 6px">Datos técnicos</h3>
        <table style="border-collapse:collapse;width:100%;font-size:13px">${tecnico || row('Datos técnicos', 'El usuario no los adjuntó')}</table>
        <p style="color:#68758A;font-size:12px;margin-top:16px">Responda a este correo para contestar directamente al usuario.</p></div>`,
    });
    if (!result.accepted?.length || result.rejected?.length) throw Object.assign(new Error('Destinatario rechazado'), { code: 'EENVELOPE' });
    logger.info('Solicitud de soporte enviada', { ticket: data.ticket });
  } catch (err) {
    logger.error('No se pudo enviar la solicitud de soporte', { code: (err as any)?.code, responseCode: (err as any)?.responseCode });
    throw new AppError('CORREO_NO_DISPONIBLE', 'No se pudo enviar la solicitud por correo. Comunícate por WhatsApp o por teléfono con el soporte técnico.', 503);
  } finally { transport.close(); }
}

/** Acuse de recibo al usuario. Un fallo aquí no anula la solicitud ya enviada. */
export async function sendSupportAcknowledgement(to: string, data: SupportRequestMail, contacto: { correo: string; telefono: string }): Promise<boolean> {
  const transport = createSmtpTransport();
  try {
    await transport.sendMail({
      from: `"PredictStock · Soporte" <${process.env.SMTP_USER}>`, to, replyTo: contacto.correo,
      subject: `Recibimos tu solicitud ${data.ticket} — PredictStock`,
      text: `Hola ${data.usuario.nombre}. Registramos tu solicitud ${data.ticket}: «${data.asunto}». El soporte técnico te responderá a este correo. Si es urgente, comunícate al ${contacto.telefono} indicando el número de solicitud.`,
      html: `<div style="font-family:Arial,sans-serif;max-width:560px;margin:auto;color:#1A1F36">
        <h2 style="color:#1F4E79">Recibimos tu solicitud</h2>
        <p>Hola <strong>${escapeHtml(data.usuario.nombre)}</strong>, registramos tu solicitud de soporte:</p>
        <table style="border-collapse:collapse;width:100%;font-size:13px">
          ${row('Número de solicitud', data.ticket)}${row('Asunto', data.asunto)}${row('Categoría', data.categoria)}${row('Prioridad', data.prioridad)}${row('Fecha', data.fecha)}
        </table>
        <p>El soporte técnico te responderá a este correo. Si es urgente, comunícate al <strong>${escapeHtml(contacto.telefono)}</strong> indicando el número de solicitud.</p>
        <p style="color:#68758A;font-size:12px">No compartas contraseñas ni códigos de verificación con nadie, tampoco con el soporte técnico.</p></div>`,
    });
    return true;
  } catch (err) {
    logger.warn('No se envió el acuse de la solicitud de soporte', { code: (err as any)?.code });
    return false;
  } finally { transport.close(); }
}

/** Confirm ownership of the address without asking for the recipient's email password. */
export async function sendEmailVerificationCode(to: string, code: string, minutes: number): Promise<void> {
  const transport = createSmtpTransport();
  try {
    const result = await transport.sendMail({
      from: `"PredictStock" <${process.env.SMTP_USER}>`, to,
      subject: 'Verifica tu correo — PredictStock',
      text: `Tu código para confirmar este correo en PredictStock es ${code}. Vence en ${minutes} minutos y solo se puede usar una vez. Escríbelo en el formulario de usuario. Si no esperabas este registro, ignora el mensaje.`,
      html: `<div style="font-family:Arial,sans-serif;max-width:480px;margin:auto;padding:32px">
        <h1 style="color:#3B6FF0">PredictStock</h1><h2>Confirma tu correo</h2>
        <p>Escribe este código en el formulario de usuario:</p>
        <p style="font-size:34px;font-weight:bold;letter-spacing:8px">${escapeHtml(code)}</p>
        <p>Vence en ${minutes} minutos y solo se puede usar una vez. Este correo te permitirá recuperar tu contraseña de PredictStock.</p>
        <p>Si no esperabas este registro, ignora el mensaje.</p></div>`,
    });
    if (!result.accepted?.length || result.rejected?.length) throw Object.assign(new Error('Destinatario rechazado'), {code:'EENVELOPE'});
    logger.info('Correo de verificación enviado');
  } catch (err) {
    logger.error('No se pudo enviar la verificación del correo', {code:(err as any)?.code, responseCode:(err as any)?.responseCode});
    throw unavailable();
  } finally { transport.close(); }
}
