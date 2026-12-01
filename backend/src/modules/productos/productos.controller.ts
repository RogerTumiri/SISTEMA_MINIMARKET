import { Request, Response, NextFunction } from 'express';
import { ProductosService } from './productos.service';
import { AuthRequest } from '@shared/middleware/authenticate.middleware';
import { successResponse, AppError } from '@shared/utils/AppError';
import Joi from 'joi';
import { saveProductImage, removeProductImage } from './product-images';
import {emitToBranch} from '@shared/websocket/socket.server';

const svc = new ProductosService();

const presentacionSchema = Joi.object({
  id:            Joi.string().uuid().optional(),
  nombre:        Joi.string().trim().min(1).max(60).required(),
  unidades:      Joi.number().greater(0).max(100000).precision(3).required(),
  precio_venta:  Joi.number().min(0).max(10000000).precision(2).required(),
  codigo_barras: Joi.string().trim().max(50).allow(null, '').optional(),
});

// "precio_compra" es opcional: el costo real lo fija cada compra recibida.
// "stock_actual" no se acepta: las existencias cambian solo con movimientos.
const productoSchema = Joi.object({
  codigo_barras:       Joi.string().trim().max(200).allow(null).optional(),
  nombre:              Joi.string().trim().min(1).max(200).required(),
  presentacion:        Joi.string().trim().max(60).allow(null, '').optional(),
  descripcion:         Joi.string().max(2000).allow(null, '').optional(),
  categoria_id:        Joi.number().integer().allow(null).optional(),
  proveedor_id:        Joi.string().uuid().allow(null).optional(),
  unidad_medida_id:    Joi.number().integer().required(),
  precio_compra:       Joi.number().min(0).max(1000000).optional(),
  precio_venta:        Joi.number().min(0).max(10000000).required(),
  stock_inicial:       Joi.number().min(0).max(1000000).default(0),
  motivo_stock_inicial: Joi.string().trim().max(200).allow('').optional(),
  stock_actual:        Joi.any().forbidden().messages({ 'any.unknown': 'El stock no se edita en la ficha; registra un ajuste de inventario con su motivo' }),
  stock_minimo:        Joi.number().min(0).default(5),
  stock_maximo:        Joi.number().min(0).allow(null).optional(),
  aplica_impuesto:     Joi.boolean().default(false),
  porcentaje_impuesto: Joi.number().min(0).max(100).default(0),
  activo:              Joi.boolean().default(true),
  presentaciones:      Joi.array().items(presentacionSchema).max(10).optional(),
});

export class ProductosController {
  private notifyChange(req:AuthRequest,res:Response,id:string) {
    const io=req.app.get('io');
    if(io)res.once('finish',()=>{
      if(res.statusCode<400)void emitToBranch(io,req.user!.empresaId+':'+req.user!.sucursalId,
        'producto.actualizado',{producto_id:id}).catch(()=>{});
    });
  }
  imagen = async(req:AuthRequest,res:Response,next:NextFunction)=>{
    let newUrl:string|undefined;
    try {
      await svc.obtener(req.params.id);
      if(req.method!=='DELETE'&&!req.file)throw new AppError('IMAGEN_REQUERIDA','Selecciona una foto',400);
      const saved=req.method==='DELETE'?null:await saveProductImage(req.file!.buffer,req.user!.empresaId);
      newUrl=saved?.url;
      const result=await svc.imagen(req.params.id,newUrl||null);
      this.notifyChange(req,res,req.params.id);
      // businessContext envía JSON únicamente después de confirmar la transacción.
      res.once('finish',()=>{void removeProductImage(res.statusCode<400?result.previous:newUrl).catch(()=>{});});
      return successResponse(res,{...result.producto,imagen_bytes:saved?.bytes},'Foto actualizada');
    }catch(e){await removeProductImage(newUrl).catch(()=>{});next(e);}
  };
  duplicado = async (req:Request,res:Response,next:NextFunction)=>{
    try{
      const {error,value}=Joi.object({nombre:Joi.string().trim().min(1).max(200).required(),presentacion:Joi.string().trim().max(60).allow(''),excludeId:Joi.string().uuid()}).validate(req.query);
      if(error)throw new AppError('VALIDACION',error.message,400);
      return successResponse(res,await svc.duplicado(value.nombre,value.excludeId,value.presentacion));
    }catch(e){next(e);}
  };
  reactivar = async(req:AuthRequest,res:Response,next:NextFunction)=>{
    try{const product=await svc.reactivar(req.params.id);this.notifyChange(req,res,req.params.id);return successResponse(res,product,'Producto reactivado');}catch(e){next(e);}
  };
  listar = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const result = await svc.listar({
        page:        parseInt(req.query.page as string) || 1,
        limit:       Math.min(parseInt(req.query.limit as string) || 25, 100),
        search:      req.query.search as string,
        categoriaId: req.query.categoriaId ? parseInt(req.query.categoriaId as string) : undefined,
        proveedorId: req.query.proveedorId as string,
        stockBajo:   req.query.stockBajo === 'true',
        fotoPendiente: req.query.fotoPendiente === 'true',
        activo:      req.query.activo !== 'false',
        orderBy:     req.query.orderBy as string,
        order:       (req.query.order as 'asc' | 'desc') || 'asc',
      });
      return res.json({ success: true, ...result, timestamp: new Date().toISOString() });
    } catch (err) { next(err); }
  };

  catalogo = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const {error,value}=Joi.object({filtro:Joi.string().valid('todos','frecuentes').default('todos'),categoriaId:Joi.number().integer().positive(),
        search:Joi.string().trim().max(100).allow(''),page:Joi.number().integer().min(1).default(1),limit:Joi.number().integer().min(1).max(200).default(60)}).validate(req.query);
      if(error)throw new AppError('VALIDACION',error.message,400);
      const result = await svc.catalogo(value);
      return res.json({ success: true, ...result, timestamp: new Date().toISOString() });
    } catch (err) { next(err); }
  };

  buscarBarcode = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const data = await svc.buscarPorBarcode(req.params.codigo);
      return successResponse(res, data);
    } catch (err) { next(err); }
  };

  obtener = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const data = await svc.obtener(req.params.id);
      return successResponse(res, data);
    } catch (err) { next(err); }
  };

  crear = async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = productoSchema.validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);
      const data = await svc.crear(value);
      this.notifyChange(req,res,data.id);
      return successResponse(res, data, 'Producto creado', 201);
    } catch (err) { next(err); }
  };

  actualizar = async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = productoSchema.fork(
        ['nombre', 'unidad_medida_id', 'precio_compra', 'precio_venta'],
        (s) => s.optional()
      ).fork(['stock_inicial', 'motivo_stock_inicial'], (s) => s.forbidden()).validate(req.body, { noDefaults: true });
      if (error) throw new AppError('VALIDACION', error.message, 400);
      const data = await svc.actualizar(req.params.id, value, req.user!.id);
      this.notifyChange(req,res,req.params.id);
      return successResponse(res, data, 'Producto actualizado');
    } catch (err) { next(err); }
  };

  eliminar = async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      await svc.eliminar(req.params.id);
      this.notifyChange(req,res,req.params.id);
      return successResponse(res, null, 'Producto eliminado');
    } catch (err) { next(err); }
  };

  kardex = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const result = await svc.kardex(
        req.params.id,
        parseInt(req.query.page as string) || 1,
        parseInt(req.query.limit as string) || 50,
      );
      return res.json({ success: true, ...result, timestamp: new Date().toISOString() });
    } catch (err) { next(err); }
  };

  exportar = async (_req: Request, res: Response, next: NextFunction) => {
    try {
      // TODO: Implement Excel export with exceljs
      res.status(501).json({ success: false, error: { code: 'NOT_IMPLEMENTED', message: 'Exportación aún no implementada' } });
    } catch (err) { next(err); }
  };

  importar = async (_req: Request, res: Response, next: NextFunction) => {
    try {
      // TODO: Implement CSV/Excel import
      res.status(501).json({ success: false, error: { code: 'NOT_IMPLEMENTED', message: 'Importación aún no implementada' } });
    } catch (err) { next(err); }
  };
}
