import {Router} from 'express';
import axios from 'axios';
import {authenticate,AuthRequest} from '@shared/middleware/authenticate.middleware';
import {authorize} from '@shared/middleware/authorize.middleware';
import {withBusinessScope} from '@shared/middleware/business-context.middleware';
import {requestContext,audit} from '@modules/auditoria/audit';
import {AppError} from '@shared/utils/AppError';
const router=Router();
router.use(authenticate,authorize('ADMINISTRADOR'));
// Se monta antes de businessContext: mientras el servicio de IA calcula puede
// tardar varios segundos, y esa espera no debe ocupar una conexión de la base
// que necesitan las demás pantallas. La sucursal se valida al autenticar y de
// nuevo, con bloqueo, en la transacción breve que registra la auditoría.
router.use(async(req:AuthRequest,res,next)=>{
 try{
  const allowed=/^\/(predicciones(\/ejecutar|\/producto\/[a-f0-9-]+)?|sugerencias(\/resumen|\/[a-f0-9-]+\/(aprobar|rechazar))?)\/?$/;
  if(!allowed.test(req.path))throw new AppError('NO_ENCONTRADO','Ruta de predicción no encontrada',404);
  const key=process.env.IA_SERVICE_KEY;
  if(!key || key.length<32)throw new AppError('CONFIGURACION','Configure IA_SERVICE_KEY en ambos servicios',503);
  let response;
  try{
   response=await axios.request({baseURL:process.env.IA_SERVICE_URL||'http://localhost:8001',url:req.path,
    method:req.method,params:req.query,data:req.body,timeout:30000,
    headers:{'X-Service-Key':key,'X-Empresa-ID':req.user!.empresaId,'X-Sucursal-ID':req.user!.sucursalId,
      'X-Usuario-ID':req.user!.id,'X-Request-ID':requestContext.getStore()!.requestId}});
  }catch(e){
   if(axios.isAxiosError(e))throw new AppError('IA_NO_DISPONIBLE','El servicio de predicción no pudo completar la solicitud',e.response?.status||503);
   throw e;
  }
  await withBusinessScope(req,manager=>audit('IA_'+req.method,'predicciones',undefined,{resultado:'ACEPTADO'},manager));
  res.status(response.status).json(response.data);
 }catch(e){next(e);}
});
export default router;
