import {Router} from 'express';
import rateLimit from 'express-rate-limit';
import {authenticate,AuthRequest} from '@shared/middleware/authenticate.middleware';
import {IdentityDataSource} from '@database/data-source';
import {AppError,successResponse} from '@shared/utils/AppError';
import {decryptSecret,verifyTotp} from '@shared/security/totp';
import {audit} from './audit';
import {auditReader,verifyChain} from './audit-reader';
const router=Router();
router.use(authenticate);
router.use(async(req:AuthRequest,_res,next)=>{
 try{
  if(req.user!.rol!=='AUDITOR_GENERAL'){
   await audit('AUDITORIA_ACCESO_RECHAZADO','auditoria',undefined,{resultado:'RECHAZADO'});
   throw new AppError('SIN_PERMISOS','Acceso exclusivo del auditor general',403);
  }
  next();
 }catch(e){next(e);}
});
router.post('/desbloquear',rateLimit({windowMs:60000,max:5}),async(req:AuthRequest,res,next)=>{
 try{
  const code=String(req.body?.code||'');
  const ok=await IdentityDataSource.transaction(async m=>{
   const [u]=await m.query('SELECT * FROM usuarios WHERE id=$1 FOR UPDATE',[req.user!.id]);
   if(u.bloqueado_hasta && new Date(u.bloqueado_hasta).getTime()>Date.now())return false;
   const step=u.mfa_enabled?verifyTotp(decryptSecret(u.mfa_secret),code,u.mfa_last_step===null?null:Number(u.mfa_last_step)):null;
   if(step===null){
    await m.query("UPDATE usuarios SET intentos_fallidos=LEAST(intentos_fallidos+1,5),bloqueado_hasta=CASE WHEN intentos_fallidos+1>=5 THEN now()+interval '15 minutes' ELSE bloqueado_hasta END WHERE id=$1",[u.id]);
    await audit('AUDITORIA_ACCESO_RECHAZADO','auditoria',undefined,{resultado:'RECHAZADO'},m);
    return false;
   }
   await m.query('UPDATE usuarios SET mfa_last_step=$2,intentos_fallidos=0,bloqueado_hasta=NULL WHERE id=$1',[u.id,step]);
   await m.query("UPDATE auth_sessions SET auditor_hasta=LEAST(expira_en,now()+interval '5 minutes') WHERE id=$1",[req.user!.sessionId]);
   await audit('AUDITORIA_ACCESO_CONCEDIDO','auditoria',undefined,{resultado:'ACEPTADO'},m);
   return true;
  });
  if(!ok)throw new AppError('MFA_INVALIDO','Código inválido, reutilizado o cuenta bloqueada',401);
  return successResponse(res,{expiresIn:300});
 }catch(e){next(e);}
});
router.use(async(req:AuthRequest,_res,next)=>{
 try{
  const [s]=await IdentityDataSource.query('SELECT id FROM auth_sessions WHERE id=$1 AND auditor_hasta>now() AND expira_en>now() AND NOT revocada',[req.user!.sessionId]);
  if(!s){await audit('AUDITORIA_ACCESO_RECHAZADO','auditoria',undefined,{resultado:'REAUTENTICACION_REQUERIDA'});throw new AppError('MFA_REQUERIDO','Valida un nuevo código TOTP para consultar auditoría',403);}
  next();
 }catch(e){next(e);}
});
router.get('/',async(req,res,next)=>{
 try{
  const after=String(req.query.after||'0');
  if(!/^\d{1,18}$/.test(after))throw new AppError('VALIDACION','Cursor inválido',400);
  const db=await auditReader();
  const rows=await db.query('SELECT secuencia,event_text,hash,hash_anterior,firma FROM audit_events WHERE secuencia>$1 ORDER BY secuencia LIMIT 100',[after]);
  await audit('AUDITORIA_CONSULTADA','auditoria',undefined,{consultados:rows.length});
  return successResponse(res,rows.map((r:any)=>({...r,event:JSON.parse(r.event_text),event_text:undefined})));
 }catch(e){next(e);}
});
router.post('/verificar',async(_req,res,next)=>{
 try{
  const result=await verifyChain(await auditReader());
  await audit('AUDITORIA_VERIFICADA','auditoria',undefined,{resultado:result.valida?'VALIDA':'ALTERADA',consultados:result.consultados});
  return successResponse(res,result);
 }catch(e){next(e);}
});
router.get('/estado',async(_req,res,next)=>{
 try {
  const [queue]=await IdentityDataSource.query('SELECT * FROM audit_queue_status()');
  const [storage]=await (await auditReader()).query("SELECT count(*) AS eventos,pg_total_relation_size('audit_events') AS bytes FROM audit_events");
  await audit('AUDITORIA_ESTADO_CONSULTADO','auditoria',undefined,{resultado:'ACEPTADO'});
  return successResponse(res,{outbox:queue,auditoria:storage});
 }catch(e){next(e);}
});
export default router;
