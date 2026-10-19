import {Router} from 'express';
import axios from 'axios';
import {authenticate,AuthRequest} from '@shared/middleware/authenticate.middleware';
import {authorize} from '@shared/middleware/authorize.middleware';
import {requestContext,audit} from '@modules/auditoria/audit';
import {AppError} from '@shared/utils/AppError';
const router=Router();
router.use(authenticate,authorize('ADMINISTRADOR'));
router.use(async(req:AuthRequest,res,next)=>{
 try{
  const allowed=/^\/(predicciones(\/ejecutar|\/producto\/[a-f0-9-]+)?|sugerencias(\/resumen|\/[a-f0-9-]+\/(aprobar|rechazar))?)\/?$/;
  if(!allowed.test(req.path))throw new AppError('NO_ENCONTRADO','Ruta de predicción no encontrada',404);
  const key=process.env.IA_SERVICE_KEY;
  if(!key || key.length<32)throw new AppError('CONFIGURACION','Configure IA_SERVICE_KEY en ambos servicios',503);
  const response=await axios.request({baseURL:process.env.IA_SERVICE_URL||'http://localhost:8001',url:req.path,
   method:req.method,params:req.query,data:req.body,timeout:30000,
   headers:{'X-Service-Key':key,'X-Empresa-ID':req.user!.empresaId,'X-Sucursal-ID':req.user!.sucursalId,
     'X-Usuario-ID':req.user!.id,'X-Request-ID':requestContext.getStore()!.requestId}});
  await audit('IA_'+req.method,'predicciones',undefined,{resultado:'ACEPTADO'});
  res.status(response.status).json(response.data);
 }catch(e){if(axios.isAxiosError(e))next(new AppError('IA_NO_DISPONIBLE','El servicio de predicción no pudo completar la solicitud',e.response?.status||503));else next(e);}
});
export default router;
