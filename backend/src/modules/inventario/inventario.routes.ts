import { Router, Request, Response, NextFunction } from 'express';
import { authenticate } from '@shared/middleware/authenticate.middleware';
import { authorize } from '@shared/middleware/authorize.middleware';
import { AppDataSource } from '@database/data-source';
import { Producto } from '@database/entities/producto.entity';
import { MovimientoInventario } from '@database/entities/movimiento-inventario.entity';
import { successResponse, AppError } from '@shared/utils/AppError';
import { AuthRequest } from '@shared/middleware/authenticate.middleware';
import Joi from 'joi';
import { IsNull, Not } from 'typeorm';

const router      = Router();
const productoRepo = AppDataSource.getRepository(Producto);
const movRepo      = AppDataSource.getRepository(MovimientoInventario);

// POST /inventario/egreso — Merma/Egreso
router.post('/egreso', authenticate, authorize('ADMINISTRADOR'),
  async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = Joi.object({
        producto_id: Joi.string().uuid().required(),
        cantidad:    Joi.number().positive().required(),
        motivo:      Joi.string().trim().min(3).max(500).required(),
        observacion: Joi.string().optional(),
      }).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);

      const producto = await productoRepo.findOne({ where: { id: value.producto_id }, loadEagerRelations:false, lock: { mode: 'pessimistic_write' } });
      if (!producto) throw new AppError('PRODUCTO_NO_ENCONTRADO', 'Producto no encontrado', 404);
      if (Number(producto.stock_actual) < value.cantidad) {
        throw new AppError('STOCK_INSUFICIENTE', 'Stock insuficiente', 400);
      }

      const stockAnterior = Number(producto.stock_actual);


      const mov = movRepo.create({
        producto_id:      value.producto_id,
        usuario_id:       req.user!.id,
        tipo_movimiento:  'MERMA',
        cantidad_cambio:  -value.cantidad,
        stock_anterior:   stockAnterior,
        stock_resultante: stockAnterior - value.cantidad,
        observacion:      `${value.motivo}${value.observacion ? ': ' + value.observacion : ''}`,
      });
      await movRepo.save(mov);

      return successResponse(res, mov, 'Egreso registrado', 201);
    } catch (e) { next(e); }
  }
);

// POST /inventario/ajuste — Ajuste de inventario
router.post('/ajuste', authenticate, authorize('ADMINISTRADOR'),
  async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = Joi.object({
        producto_id:  Joi.string().uuid().required(),
        stock_fisico: Joi.number().min(0).required(),
        motivo:       Joi.string().trim().min(3).max(500).required(),
      }).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);

      const producto = await productoRepo.findOne({ where: { id: value.producto_id }, loadEagerRelations:false, lock: { mode: 'pessimistic_write' } });
      if (!producto) throw new AppError('PRODUCTO_NO_ENCONTRADO', 'Producto no encontrado', 404);

      const stockSistema  = Number(producto.stock_actual);
      const diferencia    = value.stock_fisico - stockSistema;
      const tipoMovimiento = diferencia >= 0 ? 'AJUSTE_ENTRADA' : 'AJUSTE_SALIDA';
      await AppDataSource.query('INSERT INTO ajustes_inventario(usuario_id,producto_id,stock_sistema,stock_fisico,motivo) VALUES($1,$2,$3,$4,$5)',[req.user!.id,value.producto_id,stockSistema,value.stock_fisico,value.motivo]);



      const mov = movRepo.create({
        producto_id:      value.producto_id,
        usuario_id:       req.user!.id,
        tipo_movimiento:  tipoMovimiento,
        cantidad_cambio:  diferencia,
        stock_anterior:   stockSistema,
        stock_resultante: value.stock_fisico,
        observacion:      `Ajuste: ${value.motivo}`,
      });
      await movRepo.save(mov);

      if (producto.stock_requiere_conteo) await productoRepo.update(producto.id,{stock_requiere_conteo:false});
      return successResponse(res, {
        stock_sistema:  stockSistema,
        stock_fisico:   value.stock_fisico,
        diferencia,
        movimiento:     mov,
      }, 'Ajuste registrado', 201);
    } catch (e) { next(e); }
  }
);

// GET /inventario/movimientos/:productoId — Kardex
router.get('/movimientos/:productoId', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const page  = parseInt(req.query.page as string) || 1;
      const limit = parseInt(req.query.limit as string) || 50;
      const [data, total] = await movRepo.findAndCount({
        where: [{ producto_id: req.params.productoId, referencia_tipo: IsNull() }, { producto_id: req.params.productoId, referencia_tipo: Not('DEMO_IA') }],
        relations: ['usuario'],
        order: { created_at: 'DESC' },
        skip: (page - 1) * limit,
        take: limit,
      });
      return res.json({ success: true, data, meta: { total, page, limit }, timestamp: new Date().toISOString() });
    } catch (e) { next(e); }
  }
);

// GET /inventario/ajustes — Listar últimos ajustes/movimientos
router.get('/ajustes', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const page  = parseInt(req.query.page as string) || 1;
      const limit = parseInt(req.query.limit as string) || 50;
      const [data, total] = await movRepo.createQueryBuilder('m')
        .where("m.referencia_tipo IS DISTINCT FROM 'DEMO_IA'")
        .withDeleted()
        .leftJoinAndSelect('m.producto', 'producto')
        .leftJoinAndSelect('m.usuario', 'usuario')
        .orderBy('m.created_at', 'DESC')
        .skip((page - 1) * limit)
        .take(limit)
        .getManyAndCount();
      const mapped = data.map(m => ({
        id: m.id,
        producto: m.producto ? { id: m.producto.id, nombre: m.producto.nombre, imagen_url: m.producto.imagen_url } : null,
        tipo: Number(m.cantidad_cambio) >= 0 ? 'ENTRADA' : 'SALIDA',
        cantidad: Math.abs(Number(m.cantidad_cambio)),
        motivo: m.observacion || m.tipo_movimiento,
        usuario: m.usuario ? { nombre_completo: m.usuario.nombre_completo } : null,
        created_at: m.created_at,
      }));
      return res.json({ success: true, data: mapped, meta: { total, page, limit }, timestamp: new Date().toISOString() });
    } catch (e) { next(e); }
  }
);

// POST /inventario/ajustes — Registrar ajuste con tipo + cantidad
router.post('/ajustes', authenticate, authorize('ADMINISTRADOR'),
  async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = Joi.object({
        producto_id: Joi.string().uuid().required(),
        tipo:        Joi.string().valid('ENTRADA', 'SALIDA', 'AJUSTE').required(),
        cantidad:    Joi.when('tipo',{is:'AJUSTE',then:Joi.number().min(0).required(),otherwise:Joi.number().positive().required()}),
        motivo:      Joi.string().trim().min(3).max(500).required(),
      }).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);

      const producto = await productoRepo.findOne({ where: { id: value.producto_id }, loadEagerRelations:false, lock: { mode: 'pessimistic_write' } });
      if (!producto) throw new AppError('PRODUCTO_NO_ENCONTRADO', 'Producto no encontrado', 404);

      const stockAnterior = Number(producto.stock_actual);
      const cambio = value.tipo === 'AJUSTE' ? value.cantidad-stockAnterior : value.tipo === 'ENTRADA' ? value.cantidad : -value.cantidad;
      const nuevoStock = stockAnterior + cambio;

      if (nuevoStock < 0) {
        throw new AppError('STOCK_INSUFICIENTE', `Stock insuficiente. Actual: ${stockAnterior}`, 400);
      }

      // El trigger del kardex actualiza el stock al guardar el movimiento.
      const tipoMov = cambio >= 0 ? 'AJUSTE_ENTRADA' : 'AJUSTE_SALIDA';
      const mov = movRepo.create({
        producto_id:      value.producto_id,
        usuario_id:       req.user!.id,
        tipo_movimiento:  tipoMov,
        cantidad_cambio:  cambio,
        stock_anterior:   stockAnterior,
        stock_resultante: nuevoStock,
        observacion:      value.motivo || `Ajuste ${value.tipo.toLowerCase()}`,
      });
      await movRepo.save(mov);

      if (value.tipo === 'AJUSTE' && producto.stock_requiere_conteo) await productoRepo.update(producto.id,{stock_requiere_conteo:false});
      return successResponse(res, {
        movimiento: mov,
        stock_anterior: stockAnterior,
        stock_nuevo: nuevoStock,
      }, 'Ajuste registrado', 201);
    } catch (e) { next(e); }
  }
);

export default router;

router.get('/vencimientos',authenticate,authorize('ADMINISTRADOR'),async(req,res,next)=>{
 try {
  const {error,value}=Joi.object({dias:Joi.number().integer().min(1).max(365).default(30)}).validate(req.query);
  if(error)throw new AppError('VALIDACION',error.message,400);
  const lotes=await AppDataSource.query(`SELECT l.id,l.codigo,l.fecha_vencimiento,l.cantidad_disponible,ci.producto_id,CASE WHEN p.presentacion IS NULL THEN p.nombre ELSE p.nombre||' '||p.presentacion END AS producto_nombre,
    l.fecha_vencimiento-(now() AT TIME ZONE 'America/La_Paz')::date AS dias_restantes
    FROM lotes l JOIN compra_items ci ON ci.id=l.compra_item_id JOIN productos p ON p.id=ci.producto_id
    WHERE l.cantidad_disponible>0 AND p.deleted_at IS NULL AND l.fecha_vencimiento<=(now() AT TIME ZONE 'America/La_Paz')::date+$1::integer
    ORDER BY l.fecha_vencimiento,p.nombre,l.codigo`,[value.dias]);
  const [unknown]=await AppDataSource.query('SELECT count(*)::int AS cantidad FROM lotes WHERE cantidad_disponible>0 AND fecha_vencimiento IS NULL');
  return successResponse(res,{dias:value.dias,lotes,sin_fecha:unknown.cantidad});
 }catch(e){next(e);}
});

// ── Existencias: stock en unidad base, mínimo y estado ──────────────────────
const SEARCH_TEXT="normalize_product_name(p.nombre||' '||coalesce(p.presentacion,''))";
const ESTADO="CASE WHEN p.stock_requiere_conteo THEN 'REQUIERE_CONTEO' WHEN p.stock_actual<=0 THEN 'AGOTADO' WHEN p.stock_actual<=p.stock_minimo THEN 'BAJO' ELSE 'NORMAL' END";
router.get('/existencias',authenticate,authorize('ADMINISTRADOR'),async(req,res,next)=>{
 try{
  const {error,value}=Joi.object({search:Joi.string().trim().max(100).allow(''),categoriaId:Joi.number().integer().positive(),
    estado:Joi.string().valid('NORMAL','BAJO','AGOTADO','REQUIERE_CONTEO'),page:Joi.number().integer().min(1).default(1),limit:Joi.number().integer().min(1).max(200).default(50)}).validate(req.query);
  if(error)throw new AppError('VALIDACION',error.message,400);
  const where=['p.deleted_at IS NULL','p.activo'];const args:any[]=[];
  const tokens=String(value.search||'').split(/\s+/).filter(Boolean).slice(0,6);
  if(tokens.length){
   const byName=tokens.map(t=>{args.push(t);return SEARCH_TEXT+" LIKE '%'||normalize_product_name($"+args.length+")||'%'";}).join(' AND ');
   args.push('%'+value.search+'%');
   where.push('(('+byName+') OR p.codigo_barras ILIKE $'+args.length+')');
  }
  if(value.categoriaId){args.push(value.categoriaId);where.push('p.categoria_id=$'+args.length);}
  const scope=' FROM productos p LEFT JOIN unidades_medida u ON u.id=p.unidad_medida_id LEFT JOIN categorias c ON c.id=p.categoria_id WHERE '+where.join(' AND ');
  // El resumen cubre todo el filtro de búsqueda, no solo la página visible.
  const summarySql="SELECT count(*)::int AS total,count(*) FILTER (WHERE "+ESTADO+"='NORMAL')::int AS normal,"+
    "count(*) FILTER (WHERE "+ESTADO+"='BAJO')::int AS bajo,count(*) FILTER (WHERE "+ESTADO+"='AGOTADO')::int AS agotado,"+
    "coalesce(sum(p.stock_actual*p.costo_promedio),0)::numeric(14,2) AS valor_costo,"+
    "count(*) FILTER (WHERE p.costo_promedio IS NULL AND p.stock_actual>0)::int AS sin_costo"+scope;
  const [resumen]=await AppDataSource.query(summarySql,args);
  const stateFilter=value.estado?' AND '+ESTADO+'=$'+(args.length+1):'';
  const listArgs=value.estado?[...args,value.estado]:[...args];
  const [{total}]=await AppDataSource.query('SELECT count(*)::int AS total'+scope+stateFilter,listArgs);
  const listSql='SELECT p.id,p.nombre,p.presentacion,p.codigo_barras,p.imagen_url,p.stock_requiere_conteo,p.stock_actual,p.stock_minimo,p.costo_promedio,p.ultimo_costo,'+
    'u.simbolo AS unidad,c.nombre AS categoria,'+ESTADO+' AS estado'+scope+stateFilter+
    ' ORDER BY normalize_product_name(p.nombre),p.presentacion NULLS FIRST,p.id LIMIT $'+(listArgs.length+1)+' OFFSET $'+(listArgs.length+2);
  const rows=await AppDataSource.query(listSql,[...listArgs,value.limit,(value.page-1)*value.limit]);
  return res.json({success:true,data:rows.map((r:any)=>({id:r.id,nombre:r.nombre,presentacion:r.presentacion,
    nombre_completo:r.presentacion?r.nombre+' '+r.presentacion:r.nombre,codigo_barras:r.codigo_barras,imagen_url:r.imagen_url,
    stock_actual:r.stock_requiere_conteo?null:Number(r.stock_actual),stock_requiere_conteo:r.stock_requiere_conteo,stock_minimo:r.stock_minimo==null?null:Number(r.stock_minimo),unidad:r.unidad,categoria:r.categoria,estado:r.estado,
    costo_promedio:r.costo_promedio==null?null:Number(r.costo_promedio),ultimo_costo:r.ultimo_costo==null?null:Number(r.ultimo_costo)})),
   resumen:{total:resumen.total,normal:resumen.normal,bajo:resumen.bajo,agotado:resumen.agotado,valor_costo:Number(resumen.valor_costo),productos_sin_costo:resumen.sin_costo},
   meta:{total,page:value.page,limit:value.limit,hasNextPage:value.page*value.limit<total},timestamp:new Date().toISOString()});
 }catch(e){next(e);}
});

// ── Kardex general: signo, cantidad, causa, fecha, usuario y referencia ─────
const CAUSA="CASE WHEN m.referencia_tipo='ANULACION_COMPRA' THEN 'Anulación de compra' WHEN m.referencia_tipo='EXISTENCIA_INICIAL' THEN 'Existencia inicial' "+
  "WHEN m.tipo_movimiento='VENTA' THEN 'Venta' WHEN m.tipo_movimiento='COMPRA' THEN 'Compra recibida' WHEN m.tipo_movimiento='DEVOLUCION' THEN 'Anulación de venta' "+
  "WHEN m.tipo_movimiento='MERMA' THEN 'Merma' WHEN m.tipo_movimiento='AJUSTE_ENTRADA' THEN 'Ajuste de entrada' ELSE 'Ajuste de salida' END";
router.get('/movimientos',authenticate,authorize('ADMINISTRADOR'),async(req,res,next)=>{
 try{
  const {error,value}=Joi.object({producto_id:Joi.string().uuid(),tipo:Joi.string().valid('VENTA','COMPRA','AJUSTE_ENTRADA','AJUSTE_SALIDA','MERMA','DEVOLUCION'),
    sentido:Joi.string().valid('ENTRADA','SALIDA'),desde:Joi.date().iso(),hasta:Joi.date().iso(),
    page:Joi.number().integer().min(1).default(1),limit:Joi.number().integer().min(1).max(200).default(50)}).validate(req.query);
  if(error)throw new AppError('VALIDACION',error.message,400);
  const where=["m.referencia_tipo IS DISTINCT FROM 'DEMO_IA'"];const args:any[]=[];
  const add=(sql:string,v:any)=>{args.push(v);where.push(sql+'$'+args.length);};
  if(value.producto_id)add('m.producto_id=',value.producto_id);
  if(value.tipo)add('m.tipo_movimiento=',value.tipo);
  if(value.desde)add('m.created_at>=',value.desde);
  if(value.hasta)add('m.created_at<=',value.hasta);
  if(value.sentido)where.push(value.sentido==='ENTRADA'?'m.cantidad_cambio>0':'m.cantidad_cambio<0');
  const filter=' WHERE '+where.join(' AND ');
  const [{total}]=await AppDataSource.query('SELECT count(*)::int AS total FROM movimientos_inventario m'+filter,args);
  const listSql='SELECT m.id,m.created_at,m.tipo_movimiento,m.cantidad_cambio,m.stock_anterior,m.stock_resultante,m.precio_costo,m.observacion,'+
    'm.producto_id,p.nombre,p.presentacion,p.imagen_url,un.simbolo AS unidad,us.nombre_completo AS usuario,'+CAUSA+' AS causa,'+
    "CASE WHEN m.venta_id IS NOT NULL THEN v.numero_recibo WHEN m.compra_id IS NOT NULL THEN coalesce('Compra '||c.numero_factura,'Compra sin comprobante') END AS referencia,"+
    'coalesce(v.es_simulada,false) AS es_simulada '+
    'FROM movimientos_inventario m JOIN productos p ON p.id=m.producto_id JOIN unidades_medida un ON un.id=p.unidad_medida_id '+
    'LEFT JOIN usuarios us ON us.id=m.usuario_id LEFT JOIN ventas v ON v.id=m.venta_id LEFT JOIN compras c ON c.id=m.compra_id'+filter+
    ' ORDER BY m.created_at DESC,m.id DESC LIMIT $'+(args.length+1)+' OFFSET $'+(args.length+2);
  const rows=await AppDataSource.query(listSql,[...args,value.limit,(value.page-1)*value.limit]);
  return res.json({success:true,data:rows.map((r:any)=>({id:r.id,fecha:r.created_at,tipo_movimiento:r.tipo_movimiento,causa:r.causa,
    cantidad:Number(r.cantidad_cambio),stock_anterior:Number(r.stock_anterior),stock_resultante:Number(r.stock_resultante),
    producto:{id:r.producto_id,nombre:r.presentacion?r.nombre+' '+r.presentacion:r.nombre,imagen_url:r.imagen_url,unidad:r.unidad},
    usuario:r.usuario,referencia:r.referencia,motivo:r.observacion,es_simulada:r.es_simulada})),
   meta:{total,page:value.page,limit:value.limit,hasNextPage:value.page*value.limit<total},timestamp:new Date().toISOString()});
 }catch(e){next(e);}
});
