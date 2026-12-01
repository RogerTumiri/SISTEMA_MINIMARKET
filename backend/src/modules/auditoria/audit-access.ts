import {IdentityDataSource} from '@database/data-source';
import {AppError} from '@shared/utils/AppError';
import {decryptSecret,verifyTotp} from '@shared/security/totp';
import {audit} from './audit';

export async function unlockAuditSession(userId:string,sessionId:string,code:string) {
 const result=await IdentityDataSource.transaction(async m=>{
  const [u]=await m.query('SELECT * FROM usuarios WHERE id=$1 FOR UPDATE',[userId]);
  if(!u || !u.activo || u.deleted_at || !u.mfa_enabled)return 'invalid';
  if(u.bloqueado_hasta && new Date(u.bloqueado_hasta).getTime()>Date.now())return 'locked';
  const secret=decryptSecret(u.mfa_secret);
  const step=verifyTotp(secret,code,u.mfa_last_step===null?null:Number(u.mfa_last_step));
  if(step===null){
   // Reusing the login code is not a bad secret guess and must not lock the account.
   if(verifyTotp(secret,code,null)!==null){
    await audit('AUDITORIA_ACCESO_RECHAZADO','auditoria',undefined,{resultado:'CODIGO_REUTILIZADO'},m);
    return 'reused';
   }
   await m.query("UPDATE usuarios SET intentos_fallidos=LEAST(intentos_fallidos+1,5),bloqueado_hasta=CASE WHEN intentos_fallidos+1>=5 THEN now()+interval '15 minutes' ELSE bloqueado_hasta END WHERE id=$1",[u.id]);
   await audit('AUDITORIA_ACCESO_RECHAZADO','auditoria',undefined,{resultado:'RECHAZADO'},m);
   return 'invalid';
  }
  const sessions=await m.query("UPDATE auth_sessions SET auditor_hasta=LEAST(expira_en,now()+interval '5 minutes') WHERE id=$1 AND usuario_id=$2 AND expira_en>now() AND NOT revocada RETURNING id",[sessionId,userId]);
  if(!sessions.length)return 'expired';
  await m.query('UPDATE usuarios SET mfa_last_step=$2,intentos_fallidos=0,bloqueado_hasta=NULL WHERE id=$1',[u.id,step]);
  await audit('AUDITORIA_ACCESO_CONCEDIDO','auditoria',undefined,{resultado:'ACEPTADO'},m);
  return 'accepted';
 });
 if(result==='reused')throw new AppError('MFA_CODIGO_REUTILIZADO','Ese código ya se utilizó. Espera a que cambie en tu autenticador e introduce el nuevo código.',401);
 if(result==='locked')throw new AppError('ACCESO_BLOQUEADO','Cuenta bloqueada temporalmente por intentos fallidos. Espera 15 minutos antes de volver a intentar.',429);
 if(result==='expired')throw new AppError('TOKEN_REVOCADO','La sesión ya no está activa. Inicia sesión nuevamente.',401);
 if(result!=='accepted')throw new AppError('MFA_INVALIDO','Código incorrecto. Introduce el código actual de seis dígitos de tu autenticador.',401);
}
