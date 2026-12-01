import { Request, Response, NextFunction } from 'express';
import { verifyAccessToken } from '@config/jwt';
import { IdentityDataSource as AppDataSource } from '@database/data-source';
import { AppError } from '@shared/utils/AppError';
import { requestContext } from '@modules/auditoria/audit';
export interface AuthRequest extends Request {
  user?: {id:string;username:string;rol:string;sessionId:string;empresaId:string;sucursalId:string};
}
export async function sessionUser(token:string) {
  const p=verifyAccessToken(token);
  const [u]=await AppDataSource.query(`SELECT u.id,u.username,r.nombre AS rol,u.empresa_id,s.sucursal_id
    FROM usuarios u JOIN roles r ON r.id=u.rol_id JOIN auth_sessions s ON s.usuario_id=u.id
    JOIN sucursales b ON b.id=s.sucursal_id AND b.empresa_id=u.empresa_id
    WHERE u.id=$1 AND s.id=$2 AND u.activo AND u.mfa_enabled AND u.deleted_at IS NULL AND NOT s.revocada AND b.activa
      AND s.sucursal_id=u.sucursal_id
      AND s.expira_en>now() AND s.session_version=u.session_version AND u.session_version=$3`,[p.sub,p.sid,p.version]);
  if(!u)throw new AppError('TOKEN_REVOCADO','Sesión expirada o revocada',401);
  return {id:u.id,username:u.username,rol:u.rol,sessionId:p.sid,empresaId:u.empresa_id,sucursalId:u.sucursal_id};
}
export async function authenticate(req:AuthRequest,_res:Response,next:NextFunction):Promise<void> {
  try {
    if(req.user){next();return;}
    const header=req.headers.authorization;
    if(!header?.startsWith('Bearer '))throw new AppError('TOKEN_REQUERIDO','Se requiere autenticación',401);
    req.user=await sessionUser(header.slice(7));
    // A second tab can replace browser credentials. Never execute a request
    // for a different branch than the one currently displayed in the UI.
    const displayedBranch=req.headers['x-sucursal-id'];
    if(displayedBranch && displayedBranch!==req.user.sucursalId)
      throw new AppError('SUCURSAL_SESION_CAMBIADA','La sesión corresponde a otra sucursal. Vuelve a iniciar sesión en la sucursal que deseas utilizar.',409);
    const ctx=requestContext.getStore();
    if(ctx){ctx.userId=req.user.id;ctx.companyId=req.user.empresaId;ctx.branchId=req.user.sucursalId;}
    next();
  }catch(err:any){
    if(['TokenExpiredError','JsonWebTokenError','NotBeforeError'].includes(err.name))next(new AppError('TOKEN_INVALIDO','Sesión inválida o expirada',401));
    else next(err);
  }
}
