import { Request, Response, NextFunction } from 'express';
import { AppError } from '@shared/utils/AppError';
import { logger } from '@shared/utils/logger';
import { audit, requestContext } from '@modules/auditoria/audit';
import { IdentityDataSource } from '@database/data-source';

export async function errorHandler(
  err: any,
  req: Request,
  res: Response,
  _next: NextFunction
): Promise<void> {
  const requestId = requestContext.getStore()?.requestId;
  if(err.name==='MulterError'){
    res.status(err.code==='LIMIT_FILE_SIZE'?413:400).json({success:false,error:{code:err.code,message:err.code==='LIMIT_FILE_SIZE'?'La imagen supera 5 MB':'Archivo no válido'}});
    return;
  }

  if (err instanceof AppError) {
    if (err.code === 'SIN_PERMISOS' && requestContext.getStore()?.userId &&
        !req.originalUrl.startsWith('/api/v1/auditoria')) {
      // Independent connection: rejected business requests roll back their own
      // transaction, but the access denial must remain in the audit trail.
      try {
        await audit('ACCESO_RECHAZADO', 'permisos',
          `${req.method} ${req.baseUrl}${req.route?.path || req.path}`.slice(0,200),
          {resultado:'RECHAZADO'}, IdentityDataSource.manager);
      } catch (failure) {
        logger.error('No se pudo registrar el acceso rechazado', {requestId,code:(failure as any)?.code});
      }
    }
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

  // Cuerpo JSON mal formado o demasiado grande (body-parser): error del cliente.
  if (err.type === 'entity.parse.failed' || err.type === 'entity.too.large') {
    const tooLarge = err.type === 'entity.too.large';
    res.status(tooLarge ? 413 : 400).json({
      success: false,
      error: { code: tooLarge ? 'CUERPO_DEMASIADO_GRANDE' : 'JSON_INVALIDO',
        message: tooLarge ? 'La solicitud supera el tamaño permitido' : 'El cuerpo de la solicitud no es JSON válido' },
      timestamp: new Date().toISOString(),
    });
    return;
  }

  // Identificador con formato inválido (p. ej. un UUID manipulado en la URL).
  if (err.code === '22P02') {
    res.status(400).json({
      success: false,
      error: { code: 'VALIDACION', message: 'Identificador o valor con formato no válido' },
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
