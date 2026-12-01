import {Router} from 'express';
import Joi from 'joi';
import {AppDataSource} from '@database/data-source';
import {authorize} from '@shared/middleware/authorize.middleware';
import {AppError,successResponse} from '@shared/utils/AppError';

export const businessDetailsSchema=Joi.object({
 nombre:Joi.string().trim().min(1).max(150).required(),
 direccion:Joi.string().trim().allow('').max(300).default(''),
 telefono:Joi.string().trim().allow('').max(50).default(''),
});
const branchSchema=businessDetailsSchema.keys({activa:Joi.boolean().default(true)});
const router=Router();
router.use(authorize('ADMINISTRADOR'));
function dbError(error:any) {
 if(error.code==='P0001')return new AppError('SUCURSAL_NO_DISPONIBLE',error.message,409);
 if(error.code==='P0002')return new AppError('NO_ENCONTRADO','Sucursal no encontrada',404);
 if(error.code==='42501')return new AppError('SIN_PERMISOS','Se requiere administrador del negocio',403);
 return error;
}
router.get('/',async(_req,res,next)=>{
 try{
  const [business]=await AppDataSource.query('SELECT id,nombre,direccion,telefono,moneda FROM empresas');
  const branches=await AppDataSource.query('SELECT id,nombre,direccion,telefono,activa FROM sucursales ORDER BY activa DESC,nombre');
  const singleStore=true;
  return successResponse(res,{negocio:business,sucursales:singleStore?branches.filter((b:any)=>b.activa):branches,single_store:singleStore});
 }catch(e){next(e);}
});
router.put('/',async(req,res,next)=>{
 try{
  const {value,error}=businessDetailsSchema.validate(req.body);if(error)throw new AppError('VALIDACION',error.message,400);
  await AppDataSource.query('SELECT save_business($1,$2,$3)',[value.nombre,value.direccion,value.telefono]);
  return successResponse(res,null,'Datos del negocio guardados');
 }catch(e){next(dbError(e));}
});
for(const method of ['post','put'] as const)router[method](method==='post'?'/sucursales':'/sucursales/:id',async(req,res,next)=>{
 try{
  const {value,error}=branchSchema.validate(req.body);if(error)throw new AppError('VALIDACION',error.message,400);
  const id=method==='post'?null:(req.params as Record<string,string>).id;
  {
    await AppDataSource.query("SELECT pg_advisory_xact_lock(hashtextextended(current_setting('app.empresa_id'),7))");
    const active=await AppDataSource.query('SELECT id FROM sucursales WHERE activa');
    if(method==='post' || active.length!==1 || id!==active[0].id || !value.activa) {
      throw new AppError('TIENDA_UNICA','Esta instalación utiliza una sola tienda. No se pueden crear ni reactivar otras tiendas.',409);
    }
  }
  if(id&&Joi.string().uuid().validate(id).error)throw new AppError('VALIDACION','Sucursal inválida',400);
  const [row]=await AppDataSource.query('SELECT save_branch($1,$2,$3,$4,$5) AS id',[id,value.nombre,value.direccion,value.telefono,value.activa]);
  return successResponse(res,row,'Datos de la tienda actualizados');
 }catch(e){next(dbError(e));}
});
export default router;
