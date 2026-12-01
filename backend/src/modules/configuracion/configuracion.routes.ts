import { receiptProfile } from '../ventas/receipt-profile';
import { crearReciboPdf, ReceiptPaper } from '../ventas/recibo';
import { receiptBusiness } from '../ventas/receipt-business';
import { Router, Request, Response, NextFunction } from 'express';
import { authenticate } from '@shared/middleware/authenticate.middleware';
import { authorize } from '@shared/middleware/authorize.middleware';
import { AppDataSource } from '@database/data-source';
import { ConfiguracionNegocio } from '@database/entities/configuracion-negocio.entity';
import { successResponse, AppError } from '@shared/utils/AppError';
import multer from 'multer';
import path from 'path';
import fs from 'fs';
import sharp from 'sharp';
import Joi from 'joi';
import { randomUUID } from 'crypto';

const router = Router();
const repo   = AppDataSource.getRepository(ConfiguracionNegocio);
async function saveConfig(clave:string,valor:string) {
  await AppDataSource.query('INSERT INTO configuracion_negocio(clave,valor) VALUES($1,$2) ON CONFLICT(empresa_id,sucursal_id,clave) DO UPDATE SET valor=EXCLUDED.valor,updated_at=now()',[clave,valor]);
}

// Multer config for QR images
const qrUploadDir = path.join(__dirname, '../../../uploads/qr');
if (!fs.existsSync(qrUploadDir)) {
  fs.mkdirSync(qrUploadDir, { recursive: true });
}

// El QR se valida por su contenido (no por la extensión) y se guarda siempre
// como PNG con nombre aleatorio: no se conserva el nombre ni la extensión del cliente.
const upload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 5 * 1024 * 1024, files: 1 } });
export async function saveQrImage(input: Buffer, dir = qrUploadDir): Promise<string> {
  let png: Buffer;
  try {
    const source = sharp(input, { limitInputPixels: 40_000_000, failOn: 'error' });
    const meta = await source.metadata();
    if (!['jpeg', 'png', 'webp', 'gif'].includes(meta.format || '') || (meta.pages || 1) > 1) throw new Error('formato');
    png = await source.rotate().resize(1200, 1200, { fit: 'inside', withoutEnlargement: true }).png().toBuffer();
  } catch {
    throw new AppError('TIPO_INVALIDO', 'Solo se permiten imágenes JPG, PNG, GIF o WebP válidas', 400);
  }
  const name = `qr-negocio-${randomUUID()}.png`;
  await fs.promises.writeFile(path.join(dir, name), png, { flag: 'wx' });
  return name;
}

router.get('/', authenticate, async (_req: Request, res: Response, next: NextFunction) => {
  try {
    const items = await repo.find();
    const config: Record<string, string> = {};
    items.forEach(i => { config[i.clave] = i.valor; });
    const methods = await AppDataSource.query('SELECT metodo FROM metodos_pago_habilitados ORDER BY metodo');
    config.metodos_pago=methods.map((m:any)=>m.metodo).join(',');
    return successResponse(res, config);
  } catch (e) { next(e); }
});

// This test does not create a sale, payment or inventory movement.
router.get('/recibo-prueba', authenticate, authorize('ADMINISTRADOR'), async (req, res, next) => {
  try {
    const cfg = Object.fromEntries((await repo.find()).map(i => [i.clave, i.valor]));
    const profile = receiptProfile(cfg);
    const sale = {numero_recibo: 'PRUEBA - SIN VALOR COMERCIAL', created_at: new Date().toISOString(),
      total: 12.50, items: [{nombre_producto: 'Producto de prueba con nombre largo para verificar ajuste', cantidad: 2, precio_unitario: 6.25, subtotal: 12.50}],
      pagos: [{metodo_pago: 'EFECTIVO', monto: 12.50}]};
    const business = receiptBusiness(cfg);
    if (!req.query.format || req.query.format === 'json') return successResponse(res, {...sale,
      impresion: profile, negocio_nombre: business.nombre, negocio_direccion: business.direccion,
      negocio_telefono: business.telefono, negocio_mensaje: business.mensaje_recibo});
    const paper = String(req.query.paper || profile.paper);
    if (req.query.format !== 'pdf' || !['58mm','80mm','a4','letter'].includes(paper)) throw new AppError('VALIDACION', 'Formato inválido', 400);
    const doc = crearReciboPdf(sale, paper as ReceiptPaper, business);
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader('X-Receipt-Width', String(doc.page.width));
    res.setHeader('X-Receipt-Height', String(doc.page.height));
    res.setHeader('Content-Disposition', 'inline; filename=prueba-recibo.pdf');
    doc.pipe(res); doc.end();
  } catch (error) { next(error); }
});

router.put('/', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const updates = req.body as Record<string, string>;
      if (!updates || Array.isArray(updates) || typeof updates !== 'object') throw new AppError('VALIDACION', 'Configuración inválida', 400);
      for (const [key, value] of Object.entries(updates)) {
        if (typeof value !== 'string' || !/^[a-z0-9_]{1,100}$/.test(key) || value.length > 2000) throw new AppError('VALIDACION', 'Configuración inválida', 400);
      }
      const current = Object.fromEntries((await repo.find()).map(i => [i.clave, i.valor]));
      receiptProfile({...current, ...updates});
      for (const [clave, valor] of Object.entries(updates)) {
        if(typeof valor!=='string' || clave.length>100 || valor.length>2000)throw new AppError('VALIDACION','Configuración inválida',400);
        if(clave==='metodos_pago'){
          const methods=[...new Set(valor.split(',').map(v=>v.trim()).filter(Boolean))];
          if(!methods.length || methods.some(m=>!['EFECTIVO','TARJETA_DEBITO','TARJETA_CREDITO','QR','OTRO'].includes(m)))throw new AppError('VALIDACION','Métodos de pago inválidos',400);
          await AppDataSource.query('DELETE FROM metodos_pago_habilitados');
          for(const method of methods)await AppDataSource.query('INSERT INTO metodos_pago_habilitados(metodo) VALUES($1)',[method]);
        }else await saveConfig(clave,valor);
      }
      return successResponse(res, null, 'Configuración actualizada');
    } catch (e) { next(e); }
  }
);

// POST /configuracion/qr-upload — Subir imagen QR
router.post('/qr-upload', authenticate, authorize('ADMINISTRADOR'), upload.single('qr_image'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      if (!req.file) throw new AppError('ARCHIVO_REQUERIDO', 'Debe subir una imagen QR', 400);

      const { error, value: fechaExpiracion } = Joi.string().isoDate().allow('').optional().validate(req.body.fecha_expiracion);
      if (error) throw new AppError('VALIDACION', 'La fecha de expiración del QR no es válida', 400);
      const qrUrl = `/uploads/qr/${await saveQrImage(req.file.buffer)}`;
      await saveConfig('qr_image_url',qrUrl);

      if (fechaExpiracion) {
        await saveConfig('qr_fecha_expiracion',fechaExpiracion);
      }

      return successResponse(res, { qr_image_url: qrUrl, fecha_expiracion: fechaExpiracion }, 'QR subido exitosamente', 201);
    } catch (e) { next(e); }
  }
);

export default router;
