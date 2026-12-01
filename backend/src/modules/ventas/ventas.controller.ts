import { receiptProfile } from './receipt-profile';
import { crearReciboPdf, ReceiptPaper } from './recibo';
import { receiptBusiness } from './receipt-business';
import { Request, Response, NextFunction } from 'express';
import { VentasService } from './ventas.service';
import { AppDataSource } from '@database/data-source';
import { ConfiguracionNegocio } from '@database/entities/configuracion-negocio.entity';
import { AuthRequest } from '@shared/middleware/authenticate.middleware';
import { successResponse, AppError } from '@shared/utils/AppError';
import Joi from 'joi';
import {emitToBranch} from '@shared/websocket/socket.server';

const svc = new VentasService();

const ventaSchema = Joi.object({
  items: Joi.array().items(Joi.object({
    producto_id:   Joi.string().uuid().required(),
    variante_id:   Joi.string().uuid().optional(),
    presentacion_id: Joi.string().uuid().optional(),
    cantidad:      Joi.number().positive().max(100000).precision(3).required(),
    descuento_item: Joi.number().min(0).max(1000000).precision(2).default(0),
  })).min(1).max(500).required(),
  pagos: Joi.array().items(Joi.object({
    metodo_pago: Joi.string().valid('EFECTIVO','TARJETA_DEBITO','TARJETA_CREDITO','QR','OTRO').required(),
    monto:       Joi.number().positive().max(10000000).precision(2).required(),
    referencia:  Joi.string().trim().max(100).allow('').optional(),
  })).min(1).required(),
  descuento_global: Joi.number().min(0).max(100).default(0),
  observaciones:    Joi.string().trim().max(500).allow('').optional(),
  // Identifica un intento de cobro: repetirlo devuelve la misma venta.
  clave_idempotencia: Joi.string().uuid().optional(),
});

export class VentasController {
  crear = async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = ventaSchema.validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);
      // El precio sale siempre de la base de datos. El POS no ofrece descuentos:
      // un descuento enviado por un vendedor es una petición manipulada.
      if (req.user!.rol !== 'ADMINISTRADOR' &&
          (value.descuento_global > 0 || value.items.some((i: any) => i.descuento_item > 0)))
        throw new AppError('SIN_PERMISOS', 'Solo un administrador puede aplicar descuentos', 403);

      const venta = await svc.crearVenta(
        value.items,
        value.pagos,
        req.user!.id,
        value.descuento_global,
        value.observaciones,
        value.clave_idempotencia,
      );
      if (venta.duplicada) return successResponse(res, venta, 'Esta venta ya estaba registrada', 200);

      // Emit WebSocket event
      const io = req.app.get('io');
      if (io) {
        res.once('finish',()=>{if(res.statusCode>=400)return;void emitToBranch(io,req.user!.empresaId+':'+req.user!.sucursalId,'venta.nueva', {
          venta_id:   venta.id,
          total:      venta.total,
          vendedor:   req.user!.username,
          timestamp:  venta.created_at,
        }).catch(()=>{});});
      }

      return successResponse(res, venta, 'Venta registrada exitosamente', 201);
    } catch (err) { next(err); }
  };

  listar = async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const result = await svc.listar({
        page:       parseInt(req.query.page as string) || 1,
        limit:      Math.min(parseInt(req.query.limit as string) || 25, 100),
        vendedorId: req.user!.rol === 'VENDEDOR' ? req.user!.id : req.query.vendedor_id as string,
        desde:      req.query.desde as string,
        hasta:      req.query.hasta as string,
        origen:     ['real','simulado','todos'].includes(String(req.query.origen)) ? String(req.query.origen) : undefined,
      });
      return res.json({ success: true, ...result, timestamp: new Date().toISOString() });
    } catch (err) { next(err); }
  };

  obtener = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const data = await svc.obtener(req.params.id);
      return successResponse(res, data);
    } catch (err) { next(err); }
  };

  anular = async (req: AuthRequest, res: Response, next: NextFunction) => {
    try {
      const { error, value } = Joi.object({
        motivo: Joi.string().trim().min(5).max(500).required(),
      }).validate(req.body);
      if (error) throw new AppError('VALIDACION', error.message, 400);

      const result = await svc.anular(req.params.id, value.motivo, req.user!.id);
      const io = req.app.get('io');
      if (io) res.once('finish',()=>{if(res.statusCode<400)void emitToBranch(io,req.user!.empresaId+':'+req.user!.sucursalId,'venta.anulada',{venta_id:req.params.id}).catch(()=>{});});
      return successResponse(res, result, 'Venta anulada');
    } catch (err) { next(err); }
  };

  recibo = async (req: Request, res: Response, next: NextFunction) => {
    try {
      const venta = await svc.obtener(req.params.id);
      const format = req.query.format || 'json';

      // Fetch business configuration from the database
      const configRepo = AppDataSource.getRepository(ConfiguracionNegocio);
      const configItems = await configRepo.find();
      const cfg: Record<string, string> = {};
      configItems.forEach(i => { cfg[i.clave] = i.valor; });

      const profile = receiptProfile(cfg);
      const negocio = receiptBusiness(cfg, venta.usuario?.username || '');

      if (format === 'json') {
        return successResponse(res, {
          ...venta,
          impresion: profile,
          negocio_nombre:   negocio.nombre,
          negocio_direccion: negocio.direccion,
          negocio_telefono:  negocio.telefono,
          negocio_mensaje:   negocio.mensaje_recibo,
          vendedor_nombre:   negocio.vendedor_nombre,
        });
      }

      if (format !== 'pdf') throw new AppError('VALIDACION', 'Formato de recibo inválido.', 400);
      const {error, value: paper} = Joi.string().valid('58mm', '80mm', 'a4', 'letter').default(profile.paper).validate(req.query.paper);
      if (error) throw new AppError('VALIDACION', 'Selecciona papel de 58 mm, 80 mm, A4 o Carta.', 400);
      const doc = crearReciboPdf(venta, paper as ReceiptPaper, negocio);
      res.setHeader('Content-Type', 'application/pdf');
      res.setHeader('X-Receipt-Width', doc.page.width.toString());
      res.setHeader('X-Receipt-Height', doc.page.height.toString());
      res.setHeader('Content-Disposition', `inline; filename=recibo-${venta.numero_recibo}.pdf`);
      doc.pipe(res);
      doc.end();
    } catch (err) { next(err); }
  };
}
