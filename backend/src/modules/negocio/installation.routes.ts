import {Router} from 'express';
import rateLimit from 'express-rate-limit';
import Joi from 'joi';
import {readFileSync} from 'fs';
import path from 'path';
import {createHash,timingSafeEqual} from 'crypto';
import {IdentityDataSource} from '@database/data-source';
import {hashPassword} from '@shared/security/password';
import {AppError,successResponse} from '@shared/utils/AppError';
import {businessDetailsSchema} from './negocio.routes';

export const installationSchema=Joi.object({
 codigo:Joi.string().min(32).max(128).required(),
 negocio:businessDetailsSchema.required(),sucursal:businessDetailsSchema.required(),
 administrador:Joi.object({
  nombre_completo:Joi.string().trim().min(2).max(150).required(),
  username:Joi.string().trim().pattern(/^[a-zA-Z0-9_.-]{3,50}$/).required(),
  email:Joi.string().trim().email().max(150).required(),
  password:Joi.string().min(12).max(72).pattern(/[A-Z]/).pattern(/[a-z]/).pattern(/[0-9]/).required(),
 }).required(),
});
async function pending(){return (await IdentityDataSource.query('SELECT installation_is_pending() AS pendiente'))[0].pendiente===true;}
export function validSetupCode(value:string) {
 let configured=process.env.INSTALLATION_SETUP_KEY||'';
 if(!configured)try{configured=readFileSync(path.resolve(__dirname,'../../../../.runtime/setup-code.txt'),'utf8').trim();}catch{}
 if(configured.length<32)return false;
 return timingSafeEqual(createHash('sha256').update(value).digest(),createHash('sha256').update(configured).digest());
}
const router=Router();
router.get('/',async(_req,res,next)=>{try{return successResponse(res,{pendiente:await pending()});}catch(e){next(e);}});
router.post('/',rateLimit({windowMs:60000,max:5,standardHeaders:true,legacyHeaders:false}),async(req,res,next)=>{
 try{
  if(!await pending())throw new AppError('INSTALACION_COMPLETA','La instalación ya está configurada. Inicia sesión para administrar el negocio.',409);
  const {value,error}=installationSchema.validate(req.body);
  if(error)throw new AppError('VALIDACION','Revisa los datos. La contraseña debe tener entre 12 y 72 caracteres, mayúscula, minúscula y número.',400);
  if(!validSetupCode(value.codigo))throw new AppError('CODIGO_INSTALACION_INVALIDO','El código de instalación no es válido.',403);
  const b=value.negocio,s=value.sucursal,a=value.administrador;
  const hash=await hashPassword(a.password);
  const [row]=await IdentityDataSource.query('SELECT initialize_installation($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) AS resultado',
   [b.nombre,b.direccion,b.telefono,s.nombre,s.direccion,s.telefono,a.nombre_completo,a.username,a.email,hash]);
  return successResponse(res,row.resultado,'Negocio configurado. Inicia sesión y vincula tu autenticador.',201);
 }catch(e:any){next(e.code==='P0001'?new AppError('INSTALACION_COMPLETA','La instalación ya está configurada.',409):e);}
});
export default router;
