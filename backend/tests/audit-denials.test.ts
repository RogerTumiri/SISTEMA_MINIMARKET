import {test} from 'node:test';
import assert from 'node:assert/strict';
import {IdentityDataSource} from '../src/database/data-source';
import {requestContext} from '../src/modules/auditoria/audit';
import {AppError} from '../src/shared/utils/AppError';
import {errorHandler} from '../src/shared/middleware/errorHandler.middleware';

test('permission denial is audited independently before returning 403',async t=>{
  const recorded:any[]=[];
  t.mock.method(IdentityDataSource.manager,'query',async(sql:string,args:any[])=>{recorded.push({sql,args});return [];});
  let status:number|undefined,body:any;
  const response:any={status:(code:number)=>{status=code;return response;},json:(data:any)=>{body=data;}};
  const request:any={method:'POST',originalUrl:'/api/v1/usuarios',path:'/',baseUrl:'/api/v1/usuarios',route:{path:'/'}};
  await requestContext.run({requestId:'request',userId:'david',companyId:'store',branchId:'internal-store'},
    ()=>errorHandler(new AppError('SIN_PERMISOS','Acceso denegado',403),request,response,()=>{}));
  assert.equal(status,403);
  assert.equal(body.error.code,'SIN_PERMISOS');
  assert.equal(recorded.length,1);
  assert.deepEqual(recorded[0].args.slice(0,7),['david','store','internal-store','request','ACCESO_RECHAZADO','permisos','POST /api/v1/usuarios/']);
  assert.deepEqual(JSON.parse(recorded[0].args[7]),{resultado:'RECHAZADO'});
});
