import { Response, NextFunction } from 'express';
import { EntityManager } from 'typeorm';
import { DatabaseConnection } from '@database/data-source';
import { databaseScope } from '@database/request-scope';
import { AuthRequest } from './authenticate.middleware';
import { AppError } from '@shared/utils/AppError';
import { requestContext } from '@modules/auditoria/audit';

type Query = (sql: string, args?: any[]) => Promise<any>;

// Fija empresa, sucursal y usuario de la petición (RLS) y bloquea la sucursal activa.
async function applyBusinessContext(query: Query, req: AuthRequest) {
  await query("SELECT set_config('app.empresa_id',$1,true),set_config('app.sucursal_id',$2,true),set_config('app.usuario_id',$3,true),set_config('app.solicitud_id',$4,true)",
    [req.user!.empresaId, req.user!.sucursalId, req.user!.id, requestContext.getStore()!.requestId]);
  const [branch] = await query('SELECT lock_active_branch($1) AS activa', [req.user!.sucursalId]);
  if (!branch?.activa) throw new AppError('SUCURSAL_INACTIVA', 'La sucursal está desactivada. Inicia sesión en una sucursal disponible.', 403);
}

/**
 * Transacción breve con el mismo contexto que businessContext. La usan las rutas
 * que esperan a otro servicio (por ejemplo, la IA) para no retener una conexión
 * de la base durante esa espera.
 */
export async function withBusinessScope<T>(req: AuthRequest, work: (manager: EntityManager) => Promise<T>): Promise<T> {
  if (req.user?.rol === 'AUDITOR_GENERAL') throw new AppError('SIN_PERMISOS', 'El auditor sólo puede consultar auditoría', 403);
  return DatabaseConnection.transaction(async manager => {
    await applyBusinessContext((sql, args) => manager.query(sql, args), req);
    return databaseScope.run(manager, () => work(manager));
  });
}

// JSON is sent only after commit. Existing service transactions become savepoints.
export async function businessContext(req:AuthRequest,res:Response,next:NextFunction) {
  if(req.user?.rol==='AUDITOR_GENERAL')return next(new AppError('SIN_PERMISOS','El auditor sólo puede consultar auditoría',403));
  const runner=DatabaseConnection.createQueryRunner();
  try {
    await runner.connect();
    await runner.startTransaction();
    await applyBusinessContext((sql,args)=>runner.query(sql,args),req);
    const original=res.json.bind(res);
    let completed=false;
    res.json=((body:any)=>{
      if(completed)return res;
      completed=true;
      const finish=async()=>{
        try {
          if(res.statusCode>=400)await runner.rollbackTransaction();
          else await runner.commitTransaction();
          original(body);
        }catch(e){
          if(runner.isTransactionActive)await runner.rollbackTransaction();
          res.json=original;next(e);
        }
        finally{await runner.release();}
      };
      void finish();
      return res;
    }) as typeof res.json;
    // Streaming read-only exports release their snapshot when the response ends.
    const cleanup=async()=>{
      if(completed)return;
      completed=true;
      try {if(runner.isTransactionActive)await runner.rollbackTransaction();}
      finally {if(!runner.isReleased)await runner.release();}
    };
    res.once('close',()=>{void cleanup().catch(()=>{});});
    databaseScope.run(runner.manager,()=>next());
  }catch(e){
    if(runner.isTransactionActive)await runner.rollbackTransaction();
    if(!runner.isReleased)await runner.release();
    next(e);
  }
}
