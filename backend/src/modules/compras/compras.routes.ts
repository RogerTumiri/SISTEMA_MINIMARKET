import { Router, Request, Response, NextFunction } from 'express';
import { authenticate } from '@shared/middleware/authenticate.middleware';
import { authorize } from '@shared/middleware/authorize.middleware';
import { AppDataSource } from '@database/data-source';
import { Compra } from '@database/entities/compra.entity';
import { CompraItem } from '@database/entities/compra-item.entity';
import { Producto } from '@database/entities/producto.entity';
import { MovimientoInventario } from '@database/entities/movimiento-inventario.entity';
import { successResponse, AppError } from '@shared/utils/AppError';
import { AuthRequest } from '@shared/middleware/authenticate.middleware';
import Joi from 'joi';
import { randomUUID } from 'crypto';

const router = Router();

const schema = Joi.object({
  proveedor_id:    Joi.string().uuid().optional(),
  numero_factura:  Joi.string().optional(),
  fecha_compra:    Joi.string().optional(),
  observaciones:   Joi.string().optional(),
  estado:          Joi.string().valid('BORRADOR','CONFIRMADA').default('CONFIRMADA'),
  items: Joi.array().items(Joi.object({
    producto_id:    Joi.string().uuid().required(),
    variante_id:    Joi.string().uuid().optional(),
    lote_codigo: Joi.string().trim().max(80).optional(),
    fecha_vencimiento: Joi.string().pattern(/^\d{4}-\d{2}-\d{2}$/).custom((v,h)=>{const d=new Date(v);return Number.isNaN(d.getTime())||d.toISOString().slice(0,10)!==v?h.error('any.invalid'):v;}).optional(),
    cantidad:       Joi.number().positive().required(),
    precio_unitario: Joi.number().positive().required(),
  })).min(1).required(),
});

// POST /compras
router.post('/', authenticate, authorize('ADMINISTRADOR'),
  async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = schema.validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);

      const result = await AppDataSource.transaction(async (manager) => {
        const compraId = randomUUID();
        let subtotal = 0;
        const compraItems: Partial<CompraItem>[] = [];

        for (const item of [...value.items].sort((a,b)=>a.producto_id.localeCompare(b.producto_id))) {
          const producto = await manager.findOne(Producto, { where: { id: item.producto_id }, loadEagerRelations:false, lock: { mode: 'pessimistic_write' } });
          if (!producto) throw new AppError('PRODUCTO_NO_ENCONTRADO', `Producto ${item.producto_id} no encontrado`, 404);

          const itemSubtotal = item.cantidad * item.precio_unitario;
          subtotal += itemSubtotal;

          // Actualizar stock y precio de costo (promedio ponderado)
          const stockActual = Number(producto.stock_actual);
          const nuevoStock  = stockActual + item.cantidad;
          const precioPromedio = stockActual > 0
            ? (stockActual * Number(producto.precio_compra) + item.cantidad * item.precio_unitario) / nuevoStock
            : item.precio_unitario;

          if(value.estado==='CONFIRMADA') {
          await manager.update(Producto, item.producto_id, {

            precio_compra: precioPromedio,
          });

          await manager.save(MovimientoInventario, manager.create(MovimientoInventario, {
            producto_id:      item.producto_id,
            usuario_id:       req.user!.id,
            compra_id:        compraId,
            tipo_movimiento:  'COMPRA',
            cantidad_cambio:  item.cantidad,
            stock_anterior:   stockActual,
            stock_resultante: nuevoStock,
            precio_costo:     item.precio_unitario,
            observacion:      `Compra: ${value.numero_factura || 'sin factura'}`,
          }));
          }

          compraItems.push({ ...item, subtotal: itemSubtotal });
        }

        const compra = manager.create(Compra, {
          id:             compraId,
          proveedor_id:   value.proveedor_id,
          usuario_id:     req.user!.id,
          numero_factura: value.numero_factura,
          fecha_compra:   value.fecha_compra,
          observaciones:  value.observaciones,
          subtotal,
          impuesto_monto: 0,
          total:          subtotal,
          estado:         value.estado,
          items:          compraItems as CompraItem[],
        });
        const saved=await manager.save(Compra, compra);
        if(value.estado==='CONFIRMADA')for(const item of saved.items)await manager.query('INSERT INTO lotes(compra_item_id,codigo,fecha_vencimiento) VALUES($1,$2,$3)',[item.id,item.lote_codigo||'LOTE-'+item.id.slice(0,8),item.fecha_vencimiento||null]);
        return saved;
      });

      return successResponse(res, result, 'Compra registrada', 201);
    } catch (e) { next(e); }
  }
);

// GET /compras
router.get('/', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const page  = parseInt(req.query.page as string) || 1;
      const limit = parseInt(req.query.limit as string) || 25;
      const compraRepo = AppDataSource.getRepository(Compra);
      const [data, total] = await compraRepo.findAndCount({
        relations: ['proveedor', 'usuario', 'items', 'items.producto'],
        order: { created_at: 'DESC' },
        skip: (page - 1) * limit,
        take: limit,
      });
      return res.json({ success: true, data, meta: { total, page, limit }, timestamp: new Date().toISOString() });
    } catch (e) { next(e); }
  }
);

export default router;



// Explicit purchase lifecycle; the legacy POST still receives immediately.
router.post('/:id/aprobar',authenticate,authorize('ADMINISTRADOR'),async(req:AuthRequest,res,next)=>{
 try{
  const repo=AppDataSource.getRepository(Compra);
  const purchase=await repo.findOne({where:{id:req.params.id},loadEagerRelations:false,lock:{mode:'pessimistic_write'}});
  if(!purchase || purchase.estado!=='BORRADOR')throw new AppError('ESTADO_INVALIDO','La compra debe estar en borrador',409);
  await repo.update(purchase.id,{estado:'APROBADA'});
  return successResponse(res,{id:purchase.id,estado:'APROBADA'},'Compra aprobada');
 }catch(e){next(e);}
});
router.post('/:id/recibir',authenticate,authorize('ADMINISTRADOR'),async(req:AuthRequest,res,next)=>{
 try{
  const {error,value}=Joi.object({lotes:Joi.array().items(Joi.object({compra_item_id:Joi.string().uuid().required(),codigo:Joi.string().trim().max(80).required(),fecha_vencimiento:Joi.string().pattern(/^\d{4}-\d{2}-\d{2}$/).custom((v,h)=>{const d=new Date(v);return Number.isNaN(d.getTime())||d.toISOString().slice(0,10)!==v?h.error('any.invalid'):v;}).allow(null).optional()})).unique('compra_item_id').default([])}).validate(req.body);
  if(error)throw new AppError('VALIDACION',error.message,400);
  const m=AppDataSource.manager;
  const purchase=await m.findOne(Compra,{where:{id:req.params.id},loadEagerRelations:false,lock:{mode:'pessimistic_write'}});
  if(!purchase || purchase.estado!=='APROBADA')throw new AppError('ESTADO_INVALIDO','La compra debe estar aprobada y pendiente de recibir',409);
  const items=await m.find(CompraItem,{where:{compra_id:purchase.id},order:{producto_id:'ASC'}});
  if(value.lotes.some((l:any)=>!items.some(i=>i.id===l.compra_item_id)))throw new AppError('VALIDACION','Lote ajeno a la compra',400);
  for(const item of items){
   const product=await m.findOne(Producto,{where:{id:item.producto_id},loadEagerRelations:false,lock:{mode:'pessimistic_write'}});
   if(!product)throw new AppError('NO_ENCONTRADO','Producto no disponible',404);
   const previous=Number(product.stock_actual),quantity=Number(item.cantidad);
   const cost=(previous*Number(product.precio_compra)+quantity*Number(item.precio_unitario))/(previous+quantity);
   await m.update(Producto,product.id,{precio_compra:Math.round(cost*100)/100});
   await m.save(MovimientoInventario,m.create(MovimientoInventario,{producto_id:product.id,usuario_id:req.user!.id,compra_id:purchase.id,tipo_movimiento:'COMPRA',cantidad_cambio:quantity,stock_anterior:previous,stock_resultante:previous+quantity,precio_costo:Number(item.precio_unitario),observacion:'Recepción de compra aprobada'}));
   const lot=value.lotes.find((l:any)=>l.compra_item_id===item.id);
   await m.query('INSERT INTO lotes(compra_item_id,codigo,fecha_vencimiento) VALUES($1,$2,$3)',[item.id,lot?.codigo||item.lote_codigo||'LOTE-'+item.id.slice(0,8),lot?lot.fecha_vencimiento||null:item.fecha_vencimiento||null]);
  }
  await m.update(Compra,purchase.id,{estado:'CONFIRMADA'});
  return successResponse(res,{id:purchase.id,estado:'CONFIRMADA'},'Compra recibida');
 }catch(e){next(e);}
});
router.get('/lotes',authenticate,authorize('ADMINISTRADOR'),async(_req,res,next)=>{
 try{return successResponse(res,await AppDataSource.query('SELECT l.*,ci.producto_id,ci.cantidad,ci.compra_id,p.nombre AS producto_nombre FROM lotes l JOIN compra_items ci ON ci.id=l.compra_item_id JOIN productos p ON p.id=ci.producto_id ORDER BY l.fecha_vencimiento NULLS LAST,l.created_at DESC LIMIT 200'));}
 catch(e){next(e);}
});

router.put('/lotes/:id',authenticate,authorize('ADMINISTRADOR'),async(req,res,next)=>{
 try {
  const {error,value}=Joi.object({codigo:Joi.string().trim().max(80).required(),fecha_vencimiento:Joi.string().pattern(/^\d{4}-\d{2}-\d{2}$/).custom((v,h)=>{const d=new Date(v);return Number.isNaN(d.getTime())||d.toISOString().slice(0,10)!==v?h.error('any.invalid'):v;}).allow(null).required()}).validate(req.body);
  if(error)throw new AppError('VALIDACION',error.message,400);
  const [lot]=await AppDataSource.query('SELECT ci.producto_id FROM lotes l JOIN compra_items ci ON ci.id=l.compra_item_id WHERE l.id=$1',[req.params.id]);
  if(!lot)throw new AppError('NO_ENCONTRADO','Lote no encontrado',404);
  await AppDataSource.getRepository(Producto).findOne({where:{id:lot.producto_id},loadEagerRelations:false,lock:{mode:'pessimistic_write'}});
  const [updated]=await AppDataSource.query('UPDATE lotes SET codigo=$1,fecha_vencimiento=$2 WHERE id=$3 RETURNING *',[value.codigo,value.fecha_vencimiento,req.params.id]);
  return successResponse(res,updated,'Lote actualizado');
 }catch(e){next(e);}
});
