import { Request, Response, NextFunction } from 'express';
import { AppError } from '@shared/utils/AppError';
import { logger } from '@shared/utils/logger';
import { requestContext } from '@modules/auditoria/audit';

export function errorHandler(
  err: any,
  req: Request,
  res: Response,
  _next: NextFunction
): void {
  const requestId = requestContext.getStore()?.requestId;
  if(err.name==='MulterError'){
    res.status(err.code==='LIMIT_FILE_SIZE'?413:400).json({success:false,error:{code:err.code,message:err.code==='LIMIT_FILE_SIZE'?'La imagen supera 5 MB':'Archivo no válido'}});
    return;
  }

  if (err instanceof AppError) {
    logger.warn(`[${err.code}] ${err.message}`, {
      path: req.path,
      method: req.method,
      requestId,
    });

    res.status(err.statusCode).json({
      success: false,
      error: {
        code:    err.code,
        message: err.message,
        ...(err.details && { details: err.details }),
        ...(err.field   && { field: err.field }),
      },
      timestamp: new Date().toISOString(),
      requestId,
    });
    return;
  }

  // Error de validación de TypeORM / DB
  if (err.code === '23505') {
    res.status(409).json({
      success: false,
      error: {
        code:    err.constraint === 'productos_nombre_empresa' ? 'PRODUCTO_DUPLICADO' : 'DUPLICADO',
        message: err.constraint === 'productos_nombre_empresa' ? 'Este producto ya existe' : err.constraint === 'productos_codigo_empresa' ? 'Ese código de barras ya existe en esta empresa' : 'Ya existe un registro con esos datos únicos',
      },
      timestamp: new Date().toISOString(),
    });
    return;
  }

  // Error desconocido
  // TypeORM errors can include SQL parameters with credentials; do not serialize them.
  logger.error('Error interno del servidor', { code: err.code, name: err.name, path: req.path, requestId });
  res.status(500).json({
    success: false,
    error: {
      code:    'ERROR_INTERNO',
      message: 'Error interno del servidor',
    },
    timestamp: new Date().toISOString(),
    requestId,
  });
}
