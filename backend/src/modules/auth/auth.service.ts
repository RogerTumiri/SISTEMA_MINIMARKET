import { IdentityDataSource as AppDataSource } from '@database/data-source';
import { EntityManager } from 'typeorm';
import { signAccessToken } from '@config/jwt';
import { assertPasswordResetEmailAvailable, sendPasswordResetCode } from '@config/mailer';
import {
  RESET_CODE_MINUTES, RESET_CODE_MAX_ATTEMPTS, RESET_REQUESTS_PER_HOUR,
  generateResetCode, resetCodeHash, resetCodeMatches, invalidResetCode,
} from './password-reset';
import { AppError } from '@shared/utils/AppError';
import { hashPassword, verifyPassword } from '@shared/security/password';
import { newSecret, encryptSecret, decryptSecret, opaqueToken, tokenHash, verifyTotp, recoveryCode, recoveryHash } from '@shared/security/totp';
import { audit, requestContext } from '@modules/auditoria/audit';
import { logger } from '@shared/utils/logger';

function sessionIdleSeconds() {
  const seconds=Number(process.env.SESSION_IDLE_SECONDS || 604800);
  if(!Number.isInteger(seconds) || seconds<1800 || seconds>2592000) throw new Error('SESSION_IDLE_SECONDS debe estar entre 1800 y 2592000');
  return seconds;
}

const invalid = (message = 'Credenciales o código incorrectos') => new AppError('CREDENCIALES_INVALIDAS', message, 401);
const publicUser = (u: any) => ({
  id:u.id, nombre_completo:u.nombre_completo, username:u.username, email:u.email, rol:u.rol,
  ultimo_login:u.ultimo_login, created_at:u.created_at,
  empresa_id:u.empresa_id, sucursal_id:u.sucursal_id, sucursal_nombre:u.sucursal_nombre,
});
let dummyHash: Promise<string> | undefined;
export class AuthService {
  private async setContext(m: EntityManager, u: any) {
    const ctx = requestContext.getStore();
    if (ctx) { ctx.userId=u.id; ctx.companyId=u.empresa_id; ctx.branchId=u.sucursal_id; }
    await m.query("SELECT set_config('app.usuario_id',$1,true),set_config('app.empresa_id',$2,true),set_config('app.sucursal_id',$3,true),set_config('app.solicitud_id',$4,true)",
      [u.id,u.empresa_id,u.sucursal_id,ctx?.requestId || '']);
  }
  async branches(userId: string, manager: EntityManager = AppDataSource.manager) {
    return manager.query(`SELECT b.id,b.nombre FROM sucursales b JOIN usuarios u ON u.empresa_id=b.empresa_id JOIN roles r ON r.id=u.rol_id
      WHERE u.id=$1 AND u.activo AND u.deleted_at IS NULL AND b.activa
      AND b.id=u.sucursal_id ORDER BY b.nombre`,[userId]);
  }
  private async selectBranch(m: EntityManager,u: any,branchId?: string) {
    if(branchId && branchId!==u.sucursal_id)
      throw new AppError('TIENDA_UNICA','Esta cuenta pertenece a una instalación independiente.',403);
    let selected=branchId || u.sucursal_id;
    if(!branchId && ['ADMINISTRADOR','AUDITOR_GENERAL'].includes(u.rol)) {
      const available=await this.branches(u.id,m);
      if(available.length && !available.some((b:any)=>b.id===selected))selected=available[0].id;
    }
    const [branch]=await m.query('SELECT id,nombre FROM sucursales WHERE id=$1 AND empresa_id=$2 AND activa',[selected,u.empresa_id]);
    if(!branch || (!['ADMINISTRADOR','AUDITOR_GENERAL'].includes(u.rol) && selected!==u.sucursal_id))
      throw new AppError('SUCURSAL_NO_AUTORIZADA','Tu cuenta no tiene acceso a esta sucursal. Selecciona la sucursal donde fue creada.',403);
    u.sucursal_id=branch.id;u.sucursal_nombre=branch.nombre;
    await this.setContext(m,u);
  }
  private async failure(m: EntityManager, u: any, action: string) {
    await m.query(`UPDATE usuarios SET
      bloqueado_hasta=CASE WHEN intentos_fallidos+1>=5 THEN now()+interval '15 minutes' ELSE bloqueado_hasta END,
      intentos_fallidos=LEAST(intentos_fallidos+1,5) WHERE id=$1`,[u.id]);
    await audit(action,'usuarios',u.id,{resultado:'RECHAZADO'},m,u.id);
  }
  private available(u: any) {
    return u && u.activo && !u.deleted_at && (!u.bloqueado_hasta || new Date(u.bloqueado_hasta).getTime()<=Date.now());
  }
  private async session(m: EntityManager, u: any) {
    const refresh = opaqueToken();
    const [s] = await m.query(`INSERT INTO auth_sessions(usuario_id,refresh_hash,session_version,expira_en,sucursal_id)
      VALUES($1,$2,$3,now()+$4*interval '1 second',$5) RETURNING *`,[u.id,tokenHash(refresh),u.session_version,sessionIdleSeconds(),u.sucursal_id]);
    await m.query('UPDATE usuarios SET intentos_fallidos=0,bloqueado_hasta=NULL,ultimo_login=now() WHERE id=$1',[u.id]);
    await audit('LOGIN_EXITOSO','usuarios',u.id,{resultado:'ACEPTADO'},m,u.id);
    return {accessToken:signAccessToken({sub:u.id,username:u.username,rol:u.rol,sid:s.id,version:u.session_version}),
      refreshToken:refresh,expiresIn:900,usuario:publicUser(u),sucursales:await this.branches(u.id,m)};
  }
  async login(username: string, password: string, branchId?: string) {
    const result = await AppDataSource.transaction(async m => {
      const [u] = await m.query(`SELECT u.*,r.nombre AS rol FROM usuarios u JOIN roles r ON r.id=u.rol_id
        WHERE (u.username=$1 OR u.email=$1) AND u.deleted_at IS NULL FOR UPDATE OF u`,[username]);
      if (!u) {
        dummyHash ||= hashPassword(opaqueToken());
        await verifyPassword(await dummyHash,password);
        await audit('LOGIN_RECHAZADO','usuarios',undefined,{resultado:'RECHAZADO'},m);
        return null;
      }
      await this.setContext(m,u);
      if (!this.available(u)) {
        await audit('LOGIN_RECHAZADO','usuarios',u.id,{resultado:'RECHAZADO'},m,u.id);
        // Solo confirmar el bloqueo después de validar la contraseña. No revelar
        // el estado de una cuenta a quien no conoce sus credenciales.
        if (u.activo && !u.deleted_at && await verifyPassword(u.password_hash,password)) {
          return {locked:true as const,retryAfterSeconds:Math.max(1,Math.ceil((new Date(u.bloqueado_hasta).getTime()-Date.now())/1000))};
        }
        return null;
      }
      if (u.bloqueado_hasta) await m.query('UPDATE usuarios SET intentos_fallidos=0,bloqueado_hasta=NULL WHERE id=$1',[u.id]);
      if (!await verifyPassword(u.password_hash,password)) { await this.failure(m,u,'LOGIN_RECHAZADO'); return null; }
      await this.selectBranch(m,u,branchId);
      if (!u.password_hash.startsWith('$argon2id$')) await m.query('UPDATE usuarios SET password_hash=$2 WHERE id=$1',[u.id,await hashPassword(password)]);
      // Todas las cuentas completan MFA, incluidos los vendedores nuevos.
      {
        const token = opaqueToken();
        const secret = u.mfa_enabled ? null : newSecret();
        // Cada navegador conserva su desafío hasta que vence o se completa MFA.
        // Abrir el acceso en la PC no debe cancelar el formulario del teléfono.
        await m.query(`INSERT INTO auth_challenges(usuario_id,token_hash,secret_encrypted,session_version,expira_en,sucursal_id)
          VALUES($1,$2,$3,$4,now()+interval '5 minutes',$5)`,[u.id,tokenHash(token),secret?encryptSecret(secret):null,u.session_version,u.sucursal_id]);
        const uri = secret ? 'otpauth://totp/'+encodeURIComponent('PredictStock:'+u.username)+
          '?secret='+secret+'&issuer=PredictStock&algorithm=SHA1&digits=6&period=30' : undefined;
        await audit('MFA_DESAFIO','usuarios',u.id,{resultado:secret?'ENROLAMIENTO':'VALIDACION'},m,u.id);
        return {mfaRequired:true,challengeToken:token,enrollmentRequired:!!secret,otpauthUri:uri,expiresIn:300};
      }
    });
    if (!result) throw invalid('Usuario o contraseña incorrectos. Revisa mayúsculas y espacios. El código del autenticador se pide en el siguiente paso.');
    if ('locked' in result && result.locked === true) throw new AppError('ACCESO_BLOQUEADO',
      `Acceso bloqueado temporalmente por varios intentos fallidos. Espera ${Math.ceil(result.retryAfterSeconds/60)} minuto(s) antes de volver a intentar.`,
      429,{retryAfterSeconds:result.retryAfterSeconds});
    return result;
  }
  async verifyMfa(challengeToken: string, code: string) {
    const result = await AppDataSource.transaction(async m => {
      const [candidate] = await m.query('SELECT usuario_id FROM auth_challenges WHERE token_hash=$1',[tokenHash(challengeToken)]);
      if (!candidate) { await audit('MFA_RECHAZADO','usuarios',undefined,{resultado:'RECHAZADO'},m); return null; }
      const [u] = await m.query('SELECT u.*,r.nombre AS rol FROM usuarios u JOIN roles r ON r.id=u.rol_id WHERE u.id=$1 FOR UPDATE OF u',[candidate.usuario_id]);
      await this.setContext(m,u);
      const [c] = await m.query('SELECT * FROM auth_challenges WHERE token_hash=$1 FOR UPDATE',[tokenHash(challengeToken)]);
      if (!this.available(u)) {
        await audit('MFA_RECHAZADO','usuarios',u.id,{resultado:'RECHAZADO'},m,u.id);
        if (u.activo && !u.deleted_at) return {locked:true as const,retryAfterSeconds:Math.max(1,Math.ceil((new Date(u.bloqueado_hasta).getTime()-Date.now())/1000))};
        return null;
      }
      if (!c || c.consumido || c.intentos>=5 || new Date(c.expira_en).getTime()<=Date.now() || c.session_version!==u.session_version) {
        await audit('MFA_RECHAZADO','usuarios',u.id,{resultado:'RECHAZADO'},m,u.id);
        return {mfaFailure:'expired' as const};
      }
      await this.selectBranch(m,u,c.sucursal_id);
      const secret = decryptSecret(u.mfa_enabled?u.mfa_secret:c.secret_encrypted);
      const step = verifyTotp(secret,code,u.mfa_last_step===null?null:Number(u.mfa_last_step));
      if (step===null && verifyTotp(secret,code,null)!==null) {
        await audit('MFA_RECHAZADO','usuarios',u.id,{resultado:'RECHAZADO'},m,u.id);
        return {mfaFailure:'reused' as const};
      }
      let recovered = false;
      if (step===null && u.mfa_enabled && /^[a-fA-F0-9-]{24,29}$/.test(code)) {
        const [recovery] = await m.query('SELECT id FROM mfa_recovery_codes WHERE usuario_id=$1 AND code_hash=$2 AND usado_en IS NULL FOR UPDATE',[u.id,recoveryHash(code)]);
        if (recovery) {
          await m.query('UPDATE mfa_recovery_codes SET usado_en=now() WHERE id=$1',[recovery.id]);
          recovered=true;
        }
      }
      if (step===null && !recovered) {
        await m.query('UPDATE auth_challenges SET intentos=intentos+1 WHERE id=$1',[c.id]);
        await this.failure(m,u,'MFA_RECHAZADO');
        return null;
      }
      let recoveryCodes: string[] | undefined;
      if (!u.mfa_enabled) {
        recoveryCodes=Array.from({length:10},recoveryCode);
        await m.query('UPDATE auth_sessions SET revocada=true WHERE usuario_id=$1',[u.id]);
        await m.query('UPDATE usuarios SET mfa_enabled=true,mfa_secret=$2 WHERE id=$1',[u.id,c.secret_encrypted]);
        for (const item of recoveryCodes) await m.query('INSERT INTO mfa_recovery_codes(usuario_id,code_hash) VALUES($1,$2)',[u.id,recoveryHash(item)]);
        await audit('MFA_ENROLADO','usuarios',u.id,{resultado:'ACEPTADO'},m,u.id);
      }
      if (step!==null) await m.query('UPDATE usuarios SET mfa_last_step=$2 WHERE id=$1',[u.id,step]);
      await m.query('UPDATE auth_challenges SET consumido=true,secret_encrypted=NULL WHERE usuario_id=$1',[u.id]);
      await audit(recovered?'MFA_RECUPERACION':'MFA_VALIDADO','usuarios',u.id,{resultado:'ACEPTADO'},m,u.id);
      return {...await this.session(m,u),...(recoveryCodes?{recoveryCodes}:{})};
    });
    if (!result) throw invalid('Código de verificación incorrecto. Introduce el código actual del autenticador o un código de recuperación sin usar.');
    if ('locked' in result && result.locked === true) throw new AppError('ACCESO_BLOQUEADO',
      `Acceso bloqueado temporalmente. Espera ${Math.ceil(result.retryAfterSeconds/60)} minuto(s) y vuelve a iniciar sesión.`,429,
      {retryAfterSeconds:result.retryAfterSeconds});
    if ('mfaFailure' in result && result.mfaFailure==='expired') throw new AppError('MFA_DESAFIO_VENCIDO',
      'La verificación venció o ya se completó. Vuelve a iniciar sesión para obtener una nueva verificación.',401);
    if ('mfaFailure' in result && result.mfaFailure==='reused') throw new AppError('MFA_CODIGO_REUTILIZADO',
      'Ese código ya se utilizó. Espera a que cambie en tu autenticador e introduce el nuevo código.',401);
    return result;
  }
  async refresh(token: string) {
    const result=await AppDataSource.transaction(async m=>{
      const [s]=await m.query(`SELECT s.*,u.username,u.activo,u.deleted_at,u.mfa_enabled,u.empresa_id,u.sucursal_id AS account_branch,u.session_version AS current_version,r.nombre AS rol
        FROM auth_sessions s JOIN usuarios u ON u.id=s.usuario_id JOIN roles r ON r.id=u.rol_id
        WHERE s.refresh_hash=$1 FOR UPDATE OF s`,[tokenHash(token)]);
      if(!s || s.revocada || !s.activo || !s.mfa_enabled || s.deleted_at || s.current_version!==s.session_version || new Date(s.expira_en).getTime()<=Date.now()) return null;
      const [branch]=await m.query('SELECT id FROM sucursales WHERE id=$1 AND empresa_id=$2 AND activa',[s.sucursal_id,s.empresa_id]);
      if(!branch || s.account_branch!==s.sucursal_id) return null;
      const refresh=opaqueToken();
      await m.query("UPDATE auth_sessions SET refresh_hash=$2,expira_en=now()+$3*interval '1 second' WHERE id=$1",[s.id,tokenHash(refresh),sessionIdleSeconds()]);
      return {accessToken:signAccessToken({sub:s.usuario_id,username:s.username,rol:s.rol,sid:s.id,version:s.session_version}),
        refreshToken:refresh,expiresIn:900};
    });
    if(!result) { logger.info('session_ended',{reason:'refresh_expired_or_revoked'}); throw new AppError('TOKEN_INVALIDO','Su sesión expiró, inicie sesión nuevamente',401); }
    return result;
  }
  async logout(_token: string,userId: string,sessionId?:string) {
    logger.info('session_ended',{reason:'explicit_logout',userId});
    await AppDataSource.transaction(async m=>{
      await m.query('UPDATE auth_sessions SET revocada=true WHERE usuario_id=$1 AND ($2::uuid IS NULL OR id=$2)',[userId,sessionId || null]);
      await m.query('UPDATE auth_challenges SET consumido=true WHERE usuario_id=$1',[userId]);
      await audit('LOGOUT','usuarios',userId,{resultado:'ACEPTADO'},m,userId);
    });
  }
  async switchBranch(userId:string,sessionId:string,branchId:string) {
    throw new AppError('TIENDA_UNICA','Esta instalación administra una sola tienda; no permite cambiar de sucursal.',409);

  }
  /**
   * Issues a 6-digit code. The caller always answers with the same generic
   * message: unknown address, per-account limit and delivery failure are
   * indistinguishable from success. Only an SMTP outage (checked before any
   * account lookup) is reported, equally for every address.
   */
  async forgotPassword(email: string) {
    await assertPasswordResetEmailAvailable();
    const normalized = email.trim().toLowerCase();
    const issued = await AppDataSource.transaction(async m => {
      const [u] = await m.query('SELECT id,email,nombre_completo,empresa_id,sucursal_id FROM usuarios WHERE lower(btrim(email))=$1 AND activo AND deleted_at IS NULL FOR UPDATE', [normalized]);
      if (!u) return null;
      await this.setContext(m, u);
      const [{ recent }] = await m.query(
        "SELECT count(*)::int AS recent FROM password_reset_codes WHERE usuario_id=$1 AND creado_en>now()-interval '1 hour'", [u.id]);
      if (recent >= RESET_REQUESTS_PER_HOUR) {
        await audit('PASSWORD_RECUPERACION_LIMITADA', 'usuarios', u.id, { resultado: 'RECHAZADO' }, m, u.id);
        return null;
      }
      // A new request invalidates every previous code of the account.
      await m.query('UPDATE password_reset_codes SET invalidado_en=now() WHERE usuario_id=$1 AND usado_en IS NULL AND invalidado_en IS NULL', [u.id]);
      const code = generateResetCode();
      const [row] = await m.query(
        'INSERT INTO password_reset_codes(usuario_id,code_hash,expira_en) VALUES($1,$2,now()+make_interval(mins=>$3)) RETURNING id',
        [u.id, resetCodeHash(u.id, code), RESET_CODE_MINUTES]);
      await audit('PASSWORD_RECUPERACION_SOLICITADA', 'usuarios', u.id, { resultado: 'ACEPTADO' }, m, u.id);
      return { id: row.id as string, code, user: u };
    });
    if (!issued) return;
    try {
      await sendPasswordResetCode(issued.user.email, issued.code, issued.user.nombre_completo, RESET_CODE_MINUTES);
    } catch {
      // Technical cause already logged by the mailer; the unsent code must not stay usable.
      await AppDataSource.query('UPDATE password_reset_codes SET invalidado_en=now() WHERE id=$1 AND usado_en IS NULL', [issued.id]);
    }
  }

  async resetPassword(email: string, code: string, newPassword: string) {
    const outcome = await AppDataSource.transaction(async m => {
      const [u] = await m.query('SELECT * FROM usuarios WHERE lower(btrim(email))=$1 AND deleted_at IS NULL FOR UPDATE', [email.trim().toLowerCase()]);
      if (!u?.activo) { resetCodeHash('00000000-0000-0000-0000-000000000000', code); return 'invalid'; }
      const [c] = await m.query(
        'SELECT id,code_hash,intentos,expira_en FROM password_reset_codes WHERE usuario_id=$1 AND usado_en IS NULL AND invalidado_en IS NULL ORDER BY creado_en DESC LIMIT 1 FOR UPDATE', [u.id]);
      if (!c || new Date(c.expira_en).getTime() <= Date.now() || c.intentos >= RESET_CODE_MAX_ATTEMPTS) return 'invalid';
      await this.setContext(m, u);
      if (!resetCodeMatches(c.code_hash, u.id, code)) {
        const attempts = Number(c.intentos) + 1;
        // Fifth failure burns the code; the attempt counter is committed with this transaction.
        await m.query('UPDATE password_reset_codes SET intentos=$2,invalidado_en=CASE WHEN $2>=$3 THEN now() END WHERE id=$1',
          [c.id, attempts, RESET_CODE_MAX_ATTEMPTS]);
        await audit('PASSWORD_RECUPERACION_FALLIDA', 'usuarios', u.id, { resultado: 'RECHAZADO' }, m, u.id);
        return 'invalid';
      }
      await m.query('UPDATE password_reset_codes SET usado_en=now() WHERE id=$1', [c.id]);
      await m.query('UPDATE password_reset_codes SET invalidado_en=now() WHERE usuario_id=$1 AND usado_en IS NULL AND invalidado_en IS NULL', [u.id]);
      // Hashes the password, revokes sessions/challenges and audits PASSWORD_CAMBIADA.
      await this.replacePassword(m, u.id, newPassword);
      return 'ok';
    });
    if (outcome !== 'ok') throw invalidResetCode();
  }
  private async replacePassword(m:EntityManager,id:string,password:string) {
    await m.query(`UPDATE usuarios SET password_hash=$2,reset_token=NULL,reset_token_expira=NULL,
      intentos_fallidos=0,bloqueado_hasta=NULL,session_version=session_version+1,updated_at=now() WHERE id=$1`,[id,await hashPassword(password)]);
    await m.query('UPDATE auth_sessions SET revocada=true WHERE usuario_id=$1',[id]);
    await m.query('UPDATE auth_challenges SET consumido=true WHERE usuario_id=$1',[id]);
    await audit('PASSWORD_CAMBIADA','usuarios',id,{resultado:'ACEPTADO'},m,id);
  }
  async changePassword(userId:string,currentPassword:string,newPassword:string) {
    await AppDataSource.transaction(async m=>{
      const [u]=await m.query('SELECT * FROM usuarios WHERE id=$1 FOR UPDATE',[userId]);
      if(!u || !await verifyPassword(u.password_hash,currentPassword))throw invalid();
      await this.replacePassword(m,userId,newPassword);
    });
  }
  async me(userId:string,branchId?:string) {
    const [u]=await AppDataSource.query('SELECT u.*,r.nombre AS rol,b.id AS sucursal_id,b.nombre AS sucursal_nombre FROM usuarios u JOIN roles r ON r.id=u.rol_id JOIN sucursales b ON b.id=coalesce($2::uuid,u.sucursal_id) AND b.empresa_id=u.empresa_id WHERE u.id=$1',[userId,branchId || null]);
    if(!u)throw new AppError('NO_ENCONTRADO','Usuario no encontrado',404);
    return publicUser(u);
  }
}
