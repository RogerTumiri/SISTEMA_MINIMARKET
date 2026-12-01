import {Router} from 'express';
import rateLimit from 'express-rate-limit';
import {authenticate,AuthRequest} from '@shared/middleware/authenticate.middleware';
import {IdentityDataSource} from '@database/data-source';
import {AppError,successResponse} from '@shared/utils/AppError';
import {unlockAuditSession} from './audit-access';
import {audit} from './audit';
import {auditReader,verifyChain} from './audit-reader';
import {enrichAuditRows} from './audit-context';
import Joi from 'joi';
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
router.post('/desbloquear',rateLimit({windowMs:60000,max:5,standardHeaders:true,legacyHeaders:false,
 message:{success:false,error:{code:'MFA_LIMITE',message:'Demasiados intentos. Espera un minuto e introduce un código nuevo.'}}}),async(req:AuthRequest,res,next)=>{
 try{
  const code=String(req.body?.code||'');
  await unlockAuditSession(req.user!.id,req.user!.sessionId,code);
  return successResponse(res,{expiresIn:300});
 }catch(e){next(e);}
});
router.get('/acceso',async(req:AuthRequest,res,next)=>{
 try{
  const [session]=await IdentityDataSource.query("UPDATE auth_sessions SET auditor_hasta=LEAST(expira_en,now()+interval '5 minutes') WHERE id=$1 AND auditor_hasta>now() AND expira_en>now() AND NOT revocada RETURNING auditor_hasta",[req.user!.sessionId]);
  return successResponse(res,{unlocked:!!session,expiresIn:session?Math.max(0,Math.floor((new Date(session.auditor_hasta).getTime()-Date.now())/1000)):0});
 }catch(e){next(e);}
});
router.use(async(req:AuthRequest,_res,next)=>{
 try{
  const [s]=await IdentityDataSource.query("UPDATE auth_sessions SET auditor_hasta=LEAST(expira_en,now()+interval '5 minutes') WHERE id=$1 AND auditor_hasta>now() AND expira_en>now() AND NOT revocada RETURNING id",[req.user!.sessionId]);
  if(!s){await audit('AUDITORIA_ACCESO_RECHAZADO','auditoria',undefined,{resultado:'REAUTENTICACION_REQUERIDA'});throw new AppError('MFA_REQUERIDO','Valida un nuevo código TOTP para consultar auditoría',403);}
  next();
 }catch(e){next(e);}
});
router.get('/opciones',async(req:AuthRequest,res,next)=>{
 try {
  const users=await IdentityDataSource.query('SELECT id,username,nombre_completo FROM usuarios WHERE empresa_id=$1 ORDER BY nombre_completo',[req.user!.empresaId]);
  return successResponse(res,{usuarios:users});
 }catch(e){next(e);}
});
router.get('/',async(req:AuthRequest,res,next)=>{
 try{
  const {error,value:q}=Joi.object({before:Joi.string().pattern(/^\d{1,18}$/),usuario:Joi.string().uuid(),
   resultado:Joi.string().valid('ACEPTADO','RECHAZADO'),accion:Joi.string().pattern(/^[A-Z_]{1,100}$/),desde:Joi.date().iso(),hasta:Joi.date().iso()}).validate(req.query);
  if(error)throw new AppError('VALIDACION','Filtros de auditoría inválidos',400);
  if(q.desde && q.hasta && q.desde>=q.hasta)throw new AppError('VALIDACION','El final del período debe ser posterior al inicio',400);
  const db=await auditReader();
  const rows=await db.query(`SELECT secuencia,event_text,hash,hash_anterior,firma FROM audit_events
   WHERE (empresa_id=$1 OR empresa_id IS NULL) AND ($2::bigint IS NULL OR secuencia<$2)
   AND ($3::uuid IS NULL OR usuario_id=$3)
   AND ($4::text IS NULL OR event_text::jsonb->'payload'->>'resultado'=$4
     OR ($4='RECHAZADO' AND (event_text::jsonb->'payload'->>'resultado' IN ('REAUTENTICACION_REQUERIDA','CODIGO_REUTILIZADO','ALTERADA')
       OR event_text::jsonb->>'accion' LIKE '%RECHAZADO%')))
   AND ($5::text IS NULL OR starts_with(event_text::jsonb->>'accion',$5))
   AND ($6::timestamptz IS NULL OR ocurrido_en >= $6) AND ($7::timestamptz IS NULL OR ocurrido_en < $7)
   ORDER BY secuencia DESC LIMIT 101`,[req.user!.empresaId,q.before||null,q.usuario||null,q.resultado||null,q.accion||null,q.desde||null,q.hasta||null]);
  const page=rows.slice(0,100);
  await audit('AUDITORIA_CONSULTADA','auditoria',undefined,{consultados:page.length});
  return successResponse(res,await enrichAuditRows(page),'OK',200,{hasNextPage:rows.length>100});
 }catch(e){next(e);}
});
router.get('/evento/:sequence',async(req:AuthRequest,res,next)=>{
 try {
  if(!/^\d{1,18}$/.test(req.params.sequence))throw new AppError('VALIDACION','Evento inválido',400);
  const db=await auditReader();
  const [row]=await db.query('SELECT event_text FROM audit_events WHERE secuencia=$1 AND (empresa_id=$2 OR empresa_id IS NULL)',[req.params.sequence,req.user!.empresaId]);
  if(!row)throw new AppError('NO_ENCONTRADO','Evento no encontrado',404);
  const e=JSON.parse(row.event_text);
  const [detail]=await IdentityDataSource.query('SELECT audit_resource_detail($1,$2,$3,$4) AS detalle',[e.empresa_id,e.sucursal_id,e.recurso,e.recurso_id]);
  const related=await db.query('SELECT secuencia,event_text FROM audit_events WHERE solicitud_id=$1 AND (empresa_id=$2 OR empresa_id IS NULL) ORDER BY secuencia LIMIT 50',[e.solicitud_id,req.user!.empresaId]);
  await audit('AUDITORIA_DETALLE_CONSULTADO','auditoria',req.params.sequence,{resultado:'ACEPTADO'});
  const currentDetail=detail.detalle?{...detail.detalle}:null;
  if(currentDetail)delete currentDetail.sucursal;
  return successResponse(res,{detalle:currentDetail,relacionados:await enrichAuditRows(related)});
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
