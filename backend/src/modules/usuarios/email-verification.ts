import { createHmac, timingSafeEqual } from 'crypto';
import { EntityManager } from 'typeorm';
import { IdentityDataSource } from '@database/data-source';
import { assertPasswordResetEmailAvailable, sendEmailVerificationCode } from '@config/mailer';
import { generateResetCode } from '@modules/auth/password-reset';
import { audit, requestContext } from '@modules/auditoria/audit';
import { AppError } from '@shared/utils/AppError';

const MINUTES = 15;
const invalidCode = () => new AppError('CODIGO_CORREO_INVALIDO',
  'El código del correo es incorrecto, venció o ya se utilizó. Revisa el último correo; después de 5 intentos debes solicitar otro código.', 400);

// Separate purpose from password reset and bind the proof to email + administrator.
export function emailCodeHash(actorId: string, email: string, code: string) {
  const secret = process.env.MFA_ENCRYPTION_KEY || process.env.JWT_SECRET || '';
  if (secret.length < 32) throw new AppError('CONFIGURACION', 'Falta configurar la clave del servidor', 503);
  return createHmac('sha256', secret).update(JSON.stringify(['email-verification', actorId, email, code])).digest('hex');
}

async function context(m: EntityManager, actorId: string) {
  const ctx = requestContext.getStore();
  await m.query("SELECT set_config('app.usuario_id',$1,true),set_config('app.empresa_id',$2,true),set_config('app.sucursal_id',$3,true),set_config('app.solicitud_id',$4,true)",
    [actorId, ctx?.companyId || '', ctx?.branchId || '', ctx?.requestId || '']);
  // Serialize requests per administrator and per destination, including concurrent resends.
  await m.query('SELECT pg_advisory_xact_lock(hashtextextended($1,24))', [actorId]);
}

export class EmailVerificationService {
  async request(actorId: string, rawEmail: string) {
    const email = rawEmail.trim().toLowerCase();
    await assertPasswordResetEmailAvailable();
    const code = generateResetCode();
    const id = await IdentityDataSource.transaction(async m => {
      await context(m, actorId);
      await m.query('SELECT pg_advisory_xact_lock(hashtextextended($1,25))', [email]);
      const [counts] = await m.query(`SELECT
        count(*) FILTER (WHERE email=$1) AS destination,
        count(*) FILTER (WHERE solicitado_por=$2) AS actor
        FROM email_verification_codes WHERE creado_en>now()-interval '1 hour' AND (email=$1 OR solicitado_por=$2)`, [email, actorId]);
      if (Number(counts.destination) >= 3 || Number(counts.actor) >= 20) {
        throw new AppError('LIMITE_CORREO', 'Se alcanzó el límite de códigos. Espera una hora antes de solicitar otro.', 429);
      }
      await m.query(`UPDATE email_verification_codes SET invalidado_en=now()
        WHERE solicitado_por=$1 AND email=$2 AND usado_en IS NULL AND invalidado_en IS NULL`, [actorId, email]);
      const [created] = await m.query(`INSERT INTO email_verification_codes(solicitado_por,email,code_hash,expira_en)
        VALUES($1,$2,$3,now()+$4*interval '1 minute') RETURNING id`, [actorId, email, emailCodeHash(actorId, email, code), MINUTES]);
      await audit('CORREO_VERIFICACION_SOLICITADA', 'usuarios', undefined, {resultado:'SOLICITADO'}, m, actorId);
      return created.id;
    });
    try { await sendEmailVerificationCode(email, code, MINUTES); }
    catch (e) {
      await IdentityDataSource.query('UPDATE email_verification_codes SET invalidado_en=now() WHERE id=$1', [id]);
      throw e;
    }
  }

  async consume(actorId: string, rawEmail: string, code?: string): Promise<Date> {
    if (!code || !/^\d{6}$/.test(code)) throw invalidCode();
    const email = rawEmail.trim().toLowerCase();
    // Isolated identity transaction: failed attempts persist when the user-save request rolls back.
    const verified = await IdentityDataSource.transaction(async m => {
      await context(m, actorId);
      const [entry] = await m.query(`SELECT id,code_hash,intentos,expira_en FROM email_verification_codes
        WHERE solicitado_por=$1 AND email=$2 AND usado_en IS NULL AND invalidado_en IS NULL
        ORDER BY creado_en DESC LIMIT 1 FOR UPDATE`, [actorId, email]);
      if (!entry || entry.intentos >= 5 || new Date(entry.expira_en).getTime() <= Date.now()) return false;
      const expected = Buffer.from(emailCodeHash(actorId, email, code), 'hex');
      const stored = Buffer.from(entry.code_hash.trim(), 'hex');
      if (stored.length !== expected.length || !timingSafeEqual(stored, expected)) {
        await m.query(`UPDATE email_verification_codes SET intentos=intentos+1,
          invalidado_en=CASE WHEN intentos+1>=5 THEN now() ELSE NULL END WHERE id=$1`, [entry.id]);
        await audit('CORREO_VERIFICACION_FALLIDA', 'usuarios', undefined, {resultado:'RECHAZADO'}, m, actorId);
        return false;
      }
      await m.query('UPDATE email_verification_codes SET usado_en=now() WHERE id=$1', [entry.id]);
      await audit('CORREO_VERIFICADO', 'usuarios', undefined, {resultado:'ACEPTADO'}, m, actorId);
      return true;
    });
    if (!verified) throw invalidCode();
    return new Date();
  }
}
