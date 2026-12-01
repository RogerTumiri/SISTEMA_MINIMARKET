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
import { Proveedor } from '@database/entities/proveedor.entity';
import { UnidadMedida } from '@database/entities/unidad-medida.entity';
import { EntityManager } from 'typeorm';
import Joi from 'joi';
import { randomUUID } from 'crypto';
import {
  purchaseSchema, lineKey, toCents, toMilli, centsToDecimal, milliToDecimal,
  requiresWholeQuantity, assertWithinNumericRange, resolvePurchaseLine, PurchaseLineInput,
} from './purchase-rules';
import { toE4, e4ToDecimal, weightedAverageE4, reverseAverageE4, productLabel } from '@shared/utils/costing';

const router = Router();

async function lockAvailableProduct(manager: EntityManager, productId: string) {
  const producto = await manager.findOne(Producto, { where: { id: productId }, loadEagerRelations: false, lock: { mode: 'pessimistic_write' } });
  if (!producto) throw new AppError('PRODUCTO_NO_ENCONTRADO', 'Uno de los productos de la compra no existe', 404);
  if (!producto.activo) throw new AppError('PRODUCTO_INACTIVO', `El producto "${productLabel(producto)}" está desactivado`, 400);
  return producto;
}

const itemCostE4 = (item: { costo_unitario?: any; precio_unitario: any }) =>
  item.costo_unitario != null ? toE4(item.costo_unitario) : toCents(item.precio_unitario) * 100n;

// La recepción es el único punto que ingresa mercadería. En la misma transacción:
//   · el movimiento COMPRA (el trigger del kardex escribe productos.stock_actual),
//   · el último costo (precio_compra / ultimo_costo) y
//   · el costo promedio ponderado por unidad base.
// capture_business_audit registra el cambio de precio_compra en audit_outbox.
async function receiveLine(manager: EntityManager, producto: Producto,
  line: { cantidad: number | string; precio_unitario: number | string; costo_unitario?: number | string | null },
  usuarioId: string, compraId: string, observacion: string) {
  const previousMilli = toMilli(producto.stock_actual);
  const quantityMilli = toMilli(line.cantidad);
  const unitCents = toCents(line.precio_unitario);
  const costE4 = itemCostE4(line);
  const average = weightedAverageE4(previousMilli, producto.costo_promedio == null ? null : toE4(producto.costo_promedio), quantityMilli, costE4);
  const patch: Record<string, string> = {};
  if (toCents(producto.precio_compra) !== unitCents) patch.precio_compra = centsToDecimal(unitCents);
  if (producto.ultimo_costo == null || toE4(producto.ultimo_costo) !== costE4) patch.ultimo_costo = e4ToDecimal(costE4);
  if (producto.costo_promedio == null || toE4(producto.costo_promedio) !== average) patch.costo_promedio = e4ToDecimal(average);
  if (Object.keys(patch).length) await manager.update(Producto, producto.id, patch as any);
  await manager.save(MovimientoInventario, manager.create(MovimientoInventario, {
    producto_id: producto.id,
    usuario_id: usuarioId,
    compra_id: compraId,
    tipo_movimiento: 'COMPRA',
    cantidad_cambio: milliToDecimal(quantityMilli) as any,
    stock_anterior: milliToDecimal(previousMilli) as any,
    stock_resultante: milliToDecimal(previousMilli + quantityMilli) as any,
    precio_costo: centsToDecimal(unitCents) as any,
    observacion,
  }));
}

// POST /compras — BORRADOR no toca el stock; CONFIRMADA recibe en el acto.
router.post('/', authenticate, authorize('ADMINISTRADOR'),
  async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = purchaseSchema.validate(req.body, { abortEarly: true });
      if (error) throw new AppError('VALIDACION', error.message, 400);
      const lines = value.items as PurchaseLineInput[];
      const keys = new Set<string>();
      for (const line of lines) {
        const key = lineKey(line);
        if (keys.has(key)) throw new AppError('PRODUCTO_DUPLICADO', 'El mismo producto y lote aparece más de una vez en la compra', 400);
        keys.add(key);
      }

      const result = await AppDataSource.transaction(async (manager) => {
        if (value.proveedor_id) {
          const proveedor = await manager.findOne(Proveedor, { where: { id: value.proveedor_id } });
          if (!proveedor || !proveedor.activo) throw new AppError('PROVEEDOR_INVALIDO', 'El proveedor no existe o está inactivo', 400);
        }
        const compraId = randomUUID();
        let totalCents = 0n;
        const compraItems: Partial<CompraItem>[] = [];
        const sorted = [...lines].sort((a, b) => a.producto_id.localeCompare(b.producto_id));
        const products = new Map<string, Producto>();
        for (const line of sorted) {
          const producto = products.get(line.producto_id) || await lockAvailableProduct(manager, line.producto_id);
          products.set(producto.id, producto);
          let resolved;
          try { resolved = resolvePurchaseLine(line); }
          catch { throw new AppError('VALIDACION', `Las unidades de "${productLabel(producto)}" no resultan en una cantidad con 3 decimales como máximo`, 400); }
          const unit = await manager.findOne(UnidadMedida, { where: { id: producto.unidad_medida_id } });
          if (requiresWholeQuantity(unit) && resolved.quantityMilli % 1000n !== 0n)
            throw new AppError('VALIDACION', `"${productLabel(producto)}" se compra por unidades enteras`, 400);
          totalCents += resolved.subtotalCents;
          compraItems.push({
            producto_id: line.producto_id, variante_id: line.variante_id,
            lote_codigo: line.lote_codigo, fecha_vencimiento: line.fecha_vencimiento,
            cantidad: milliToDecimal(resolved.quantityMilli) as any,
            precio_unitario: centsToDecimal(resolved.unitCents) as any,
            costo_unitario: e4ToDecimal(resolved.costE4),
            subtotal: centsToDecimal(resolved.subtotalCents) as any,
            ...(resolved.presentation || {}),
          });
        }
        if (!assertWithinNumericRange(totalCents)) throw new AppError('VALIDACION', 'El total de la compra excede el máximo permitido', 400);

        const compra = manager.create(Compra, {
          id:             compraId,
          proveedor_id:   value.proveedor_id,
          usuario_id:     req.user!.id,
          numero_factura: value.numero_factura,
          fecha_compra:   value.fecha_compra,
          observaciones:  value.observaciones,
          subtotal:       centsToDecimal(totalCents) as any,
          impuesto_monto: 0,
          total:          centsToDecimal(totalCents) as any,
          estado:         value.estado,
          items:          compraItems as CompraItem[],
        });
        const saved = await manager.save(Compra, compra);
        if (value.estado === 'CONFIRMADA') {
          for (const item of saved.items) {
            // Reload after each line: two lots of one product accumulate correctly.
            const producto = await lockAvailableProduct(manager, item.producto_id);
            await receiveLine(manager, producto, item, req.user!.id, compraId, `Compra: ${value.numero_factura || 'sin factura'}`);
            await manager.query('INSERT INTO lotes(compra_item_id,codigo,fecha_vencimiento) VALUES($1,$2,$3)',
              [item.id, item.lote_codigo || 'LOTE-' + item.id.slice(0, 8), item.fecha_vencimiento || null]);
          }
        }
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
      const page  = Math.max(1, parseInt(req.query.page as string) || 1);
      const limit = Math.min(Math.max(1, parseInt(req.query.limit as string) || 25), 100);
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

// GET /compras/ultima-presentacion/:productoId — sugiere la presentación de la última compra.
router.get('/ultima-presentacion/:productoId', authenticate, authorize('ADMINISTRADOR'), async (req, res, next) => {
  try {
    const { error, value } = Joi.string().uuid().required().validate(req.params.productoId);
    if (error) throw new AppError('VALIDACION', 'Producto no válido', 400);
    const [last] = await AppDataSource.query(`SELECT ci.presentacion_nombre,ci.unidades_por_presentacion,ci.costo_presentacion,ci.precio_unitario,ci.costo_unitario
      FROM compra_items ci JOIN compras c ON c.id=ci.compra_id
      WHERE ci.producto_id=$1 AND c.estado<>'ANULADA' ORDER BY c.created_at DESC LIMIT 1`, [value]);
    return successResponse(res, last || null);
  } catch (e) { next(e); }
});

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
// La compra queda bloqueada mientras se recibe: un segundo intento encuentra
// el estado CONFIRMADA y se rechaza, así la entrada ocurre una única vez.
router.post('/:id/recibir',authenticate,authorize('ADMINISTRADOR'),async(req:AuthRequest,res,next)=>{
 try{
  const {error,value}=Joi.object({lotes:Joi.array().items(Joi.object({compra_item_id:Joi.string().uuid().required(),codigo:Joi.string().trim().max(80).required(),fecha_vencimiento:Joi.string().pattern(/^\d{4}-\d{2}-\d{2}$/).custom((v,h)=>{const d=new Date(v);return Number.isNaN(d.getTime())||d.toISOString().slice(0,10)!==v?h.error('any.invalid'):v;}).allow(null).optional()})).unique('compra_item_id').default([])}).validate(req.body);
  if(error)throw new AppError('VALIDACION',error.message,400);
  await AppDataSource.transaction(async m=>{
   const purchase=await m.findOne(Compra,{where:{id:req.params.id},loadEagerRelations:false,lock:{mode:'pessimistic_write'}});
   if(!purchase || purchase.estado!=='APROBADA')throw new AppError('ESTADO_INVALIDO','La compra debe estar aprobada y pendiente de recibir',409);
   const items=await m.find(CompraItem,{where:{compra_id:purchase.id},order:{producto_id:'ASC'}});
   if(value.lotes.some((l:any)=>!items.some(i=>i.id===l.compra_item_id)))throw new AppError('VALIDACION','Lote ajeno a la compra',400);
   for(const item of items){
    const product=await lockAvailableProduct(m,item.producto_id);
    await receiveLine(m,product,item,req.user!.id,purchase.id,'Recepción de compra aprobada');
    const lot=value.lotes.find((l:any)=>l.compra_item_id===item.id);
    await m.query('INSERT INTO lotes(compra_item_id,codigo,fecha_vencimiento) VALUES($1,$2,$3)',[item.id,lot?.codigo||item.lote_codigo||'LOTE-'+item.id.slice(0,8),lot?lot.fecha_vencimiento||null:item.fecha_vencimiento||null]);
   }
   await m.update(Compra,purchase.id,{estado:'CONFIRMADA'});
  });
  return successResponse(res,{id:req.params.id,estado:'CONFIRMADA'},'Compra recibida');
 }catch(e){next(e);}
});

// Anulación trazable. Un borrador o una compra aprobada no movieron stock.
// Una compra recibida solo se anula si sus lotes están intactos: se registra un
// movimiento compensatorio (nunca se borra el original) y se revierte el promedio.
router.post('/:id/anular',authenticate,authorize('ADMINISTRADOR'),async(req:AuthRequest,res,next)=>{
 try{
  const {error,value}=Joi.object({motivo:Joi.string().trim().min(5).max(500).required()
    .messages({'string.min':'Explica el motivo de la anulación (mínimo 5 caracteres)','any.required':'El motivo de la anulación es obligatorio','string.empty':'El motivo de la anulación es obligatorio'})}).validate(req.body);
  if(error)throw new AppError('VALIDACION',error.message,400);
  await AppDataSource.transaction(async m=>{
   const purchase=await m.findOne(Compra,{where:{id:req.params.id},loadEagerRelations:false,lock:{mode:'pessimistic_write'}});
   if(!purchase)throw new AppError('NO_ENCONTRADO','Compra no encontrada',404);
   if(purchase.estado==='ANULADA')throw new AppError('ESTADO_INVALIDO','La compra ya está anulada',409);
   if(purchase.estado==='CONFIRMADA'){
    const items=await m.find(CompraItem,{where:{compra_id:purchase.id},order:{producto_id:'ASC'}});
    // 1) Validar TODAS las líneas antes de mover nada: cada lote debe estar
    //    intacto y el stock debe cubrir lo comprado de cada producto (una
    //    compra puede traer varios lotes del mismo producto).
    const needed=new Map<string,bigint>();
    for(const item of items){
     const product=await lockAvailableProduct(m,item.producto_id);
     const [lot]=await m.query('SELECT coalesce(sum(cantidad_disponible),0) AS disponible FROM lotes WHERE compra_item_id=$1',[item.id]);
     const total=(needed.get(item.producto_id)||0n)+toMilli(item.cantidad);
     needed.set(item.producto_id,total);
     if(toMilli(lot?.disponible||0)<toMilli(item.cantidad) || toMilli(product.stock_actual)<total)
      throw new AppError('COMPRA_CON_SALIDAS',`No se puede anular: parte de "${productLabel(product)}" de esta compra ya se vendió o ajustó. Registra un ajuste de inventario con su motivo.`,409);
    }
    // 2) Registrar la salida compensatoria de cada línea.
    for(const item of items){
     const product=await lockAvailableProduct(m,item.producto_id);
     const quantityMilli=toMilli(item.cantidad),stockMilli=toMilli(product.stock_actual);
     const costE4=itemCostE4(item);
     const average=reverseAverageE4(stockMilli,product.costo_promedio==null?null:toE4(product.costo_promedio),quantityMilli,costE4);
     const [previous]=await m.query(`SELECT ci.precio_unitario,ci.costo_unitario FROM compra_items ci JOIN compras c ON c.id=ci.compra_id
       WHERE ci.producto_id=$1 AND c.estado='CONFIRMADA' AND c.id<>$2 ORDER BY c.created_at DESC LIMIT 1`,[item.producto_id,purchase.id]);
     const patch:Record<string,string|null>={};
     if(average!==null && (product.costo_promedio==null || toE4(product.costo_promedio)!==average))patch.costo_promedio=e4ToDecimal(average);
     if(previous){patch.ultimo_costo=e4ToDecimal(itemCostE4(previous));patch.precio_compra=centsToDecimal(toCents(previous.precio_unitario));}
     if(Object.keys(patch).length)await m.update(Producto,product.id,patch as any);
     await m.save(MovimientoInventario,m.create(MovimientoInventario,{
      producto_id:product.id,usuario_id:req.user!.id,compra_id:purchase.id,tipo_movimiento:'AJUSTE_SALIDA',referencia_tipo:'ANULACION_COMPRA',
      cantidad_cambio:milliToDecimal(-quantityMilli) as any,stock_anterior:milliToDecimal(stockMilli) as any,
      stock_resultante:milliToDecimal(stockMilli-quantityMilli) as any,precio_costo:centsToDecimal(toCents(item.precio_unitario)) as any,
      observacion:`Anulación de compra ${purchase.numero_factura||'sin factura'}: ${value.motivo}`}));
    }
   }
   await m.update(Compra,purchase.id,{estado:'ANULADA',motivo_anulacion:value.motivo,anulada_por:req.user!.id,anulada_en:new Date()});
  });
  return successResponse(res,{id:req.params.id,estado:'ANULADA'},'Compra anulada');
 }catch(e){next(e);}
});

router.get('/lotes',authenticate,authorize('ADMINISTRADOR'),async(_req,res,next)=>{
 try{return successResponse(res,await AppDataSource.query('SELECT l.*,ci.producto_id,ci.cantidad,ci.compra_id,p.nombre AS producto_nombre,p.presentacion AS producto_presentacion FROM lotes l JOIN compra_items ci ON ci.id=l.compra_item_id JOIN productos p ON p.id=ci.producto_id ORDER BY l.fecha_vencimiento NULLS LAST,l.created_at DESC LIMIT 200'));}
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

export default router;
