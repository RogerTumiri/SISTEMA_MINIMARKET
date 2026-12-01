import { historicalLines } from '../reportes/jumbo-history';
import { successResponse } from '@shared/utils/AppError';
import { Router } from 'express';
import { authenticate } from '@shared/middleware/authenticate.middleware';
import { authorize } from '@shared/middleware/authorize.middleware';
import { VentasController } from './ventas.controller';

const router = Router();
const ctrl   = new VentasController();

router.post('/',           authenticate,                             ctrl.crear);
router.get('/',            authenticate, authorize('ADMINISTRADOR', 'VENDEDOR'), ctrl.listar);
router.get('/historicas', authenticate, authorize('ADMINISTRADOR'), async(req,res,next)=>{
  try {const result=await historicalLines(req.query); return successResponse(res,result.data,'OK',200,result.meta);} catch(e){next(e);}
});
router.get('/:id',         authenticate,                             ctrl.obtener);
router.post('/:id/anular', authenticate, authorize('ADMINISTRADOR'), ctrl.anular);
router.get('/:id/recibo',  authenticate,                             ctrl.recibo);

export default router;
