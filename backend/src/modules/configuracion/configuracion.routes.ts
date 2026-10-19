import { Router, Request, Response, NextFunction } from 'express';
import { authenticate } from '@shared/middleware/authenticate.middleware';
import { authorize } from '@shared/middleware/authorize.middleware';
import { AppDataSource } from '@database/data-source';
import { ConfiguracionNegocio } from '@database/entities/configuracion-negocio.entity';
import { successResponse, AppError } from '@shared/utils/AppError';
import multer from 'multer';
import path from 'path';
import fs from 'fs';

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

const storage = multer.diskStorage({
  destination: (_req, _file, cb) => cb(null, qrUploadDir),
  filename: (_req, file, cb) => {
    const ext = path.extname(file.originalname) || '.png';
    cb(null, `qr-negocio-${Date.now()}${ext}`);
  },
});
const upload = multer({
  storage,
  limits: { fileSize: 5 * 1024 * 1024 },
  fileFilter: (_req, file, cb) => {
    if (/\.(jpg|jpeg|png|gif|webp)$/i.test(file.originalname)) {
      cb(null, true);
    } else {
      cb(new AppError('TIPO_INVALIDO', 'Solo se permiten imágenes (jpg, png, gif, webp)', 400) as any);
    }
  },
});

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

router.put('/', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const updates = req.body as Record<string, string>;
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

      const qrUrl = `/uploads/qr/${req.file.filename}`;
      await saveConfig('qr_image_url',qrUrl);

      // Save expiration date if provided
      const fechaExpiracion = req.body.fecha_expiracion;
      if (fechaExpiracion) {
        await saveConfig('qr_fecha_expiracion',fechaExpiracion);
      }

      return successResponse(res, { qr_image_url: qrUrl, fecha_expiracion: fechaExpiracion }, 'QR subido exitosamente', 201);
    } catch (e) { next(e); }
  }
);

export default router;
