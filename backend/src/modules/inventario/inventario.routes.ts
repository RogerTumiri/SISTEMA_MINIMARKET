import { Router, Request, Response, NextFunction } from 'express';
import { authenticate } from '@shared/middleware/authenticate.middleware';
import { authorize } from '@shared/middleware/authorize.middleware';
import { AppDataSource } from '@database/data-source';
import { Producto } from '@database/entities/producto.entity';
import { MovimientoInventario } from '@database/entities/movimiento-inventario.entity';
import { successResponse, AppError } from '@shared/utils/AppError';
import { AuthRequest } from '@shared/middleware/authenticate.middleware';
import Joi from 'joi';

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
        motivo:      Joi.string().required(),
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
        motivo:       Joi.string().required(),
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
        where: { producto_id: req.params.productoId },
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
      const [data, total] = await movRepo.findAndCount({
        relations: ['producto', 'usuario'],
        order: { created_at: 'DESC' },
        skip: (page - 1) * limit,
        take: limit,
      });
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
  const lotes=await AppDataSource.query(`SELECT l.id,l.codigo,l.fecha_vencimiento,l.cantidad_disponible,ci.producto_id,p.nombre AS producto_nombre,
    l.fecha_vencimiento-(now() AT TIME ZONE 'America/La_Paz')::date AS dias_restantes
    FROM lotes l JOIN compra_items ci ON ci.id=l.compra_item_id JOIN productos p ON p.id=ci.producto_id
    WHERE l.cantidad_disponible>0 AND p.deleted_at IS NULL AND l.fecha_vencimiento<=(now() AT TIME ZONE 'America/La_Paz')::date+$1::integer
    ORDER BY l.fecha_vencimiento,p.nombre,l.codigo`,[value.dias]);
  const [unknown]=await AppDataSource.query('SELECT count(*)::int AS cantidad FROM lotes WHERE cantidad_disponible>0 AND fecha_vencimiento IS NULL');
  return successResponse(res,{dias:value.dias,lotes,sin_fecha:unknown.cantidad});
 }catch(e){next(e);}
});
