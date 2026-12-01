import 'dotenv/config';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {DatabaseConnection,IdentityDataSource} from '../src/database/data-source';
import {databaseScope} from '../src/database/request-scope';
import {requestContext} from '../src/modules/auditoria/audit';
import {ProductosService} from '../src/modules/productos/productos.service';
async function main(){
 const rollback=new Error('ROLLBACK_QA');
 try{
  await DatabaseConnection.initialize();await IdentityDataSource.initialize();
  const [admin]=await IdentityDataSource.query("SELECT u.id,u.empresa_id FROM usuarios u JOIN roles r ON r.id=u.rol_id WHERE r.nombre='ADMINISTRADOR' AND u.activo AND u.deleted_at IS NULL ORDER BY u.created_at LIMIT 1");
  assert.ok(admin);
  const branches=await IdentityDataSource.query('SELECT id,nombre FROM sucursales WHERE empresa_id=$1 ORDER BY nombre',[admin.empresa_id]);
  await IdentityDataSource.query('SELECT sucursal_id FROM auth_sessions LIMIT 0');
  await IdentityDataSource.query('SELECT sucursal_id FROM auth_challenges LIMIT 0');
  for(const branch of branches){
   try{
    await requestContext.run({requestId:randomUUID(),userId:admin.id,companyId:admin.empresa_id,branchId:branch.id},()=>DatabaseConnection.transaction(async m=>{
     await m.query("SELECT set_config('app.empresa_id',$1,true),set_config('app.sucursal_id',$2,true),set_config('app.usuario_id',$3,true)",[admin.empresa_id,branch.id,admin.id]);
     await databaseScope.run(m,async()=>{
      const [unit]=await m.query('SELECT id FROM unidades_medida LIMIT 1');assert.ok(unit,'No hay unidades de medida');
      const svc=new ProductosService();
      const name='QA transaccional '+randomUUID();
      const product=await svc.crear({nombre:name,unidad_medida_id:unit.id,precio_compra:8,precio_venta:10,stock_actual:0});
      assert.equal((await svc.obtener(product.id)).nombre,name);
      await assert.rejects(()=>svc.crear({nombre:name.toUpperCase(),unidad_medida_id:unit.id,precio_compra:8,precio_venta:10,stock_actual:0}),(e:any)=>e.code==='PRODUCTO_DUPLICADO');
     });
     throw rollback;
    }));
   }catch(e){if(e!==rollback)throw e;}
   console.log('PASS: '+branch.nombre+' permite crear/consultar, rechaza duplicado; transacción revertida sin productos QA guardados');
  }
  for(const path of ['/health-local','/api/v1/auth/sucursales']){
   const response=await fetch('http://127.0.0.1:8080'+path);assert.equal(response.status,200);console.log('PASS: HTTP 200 '+path);
  }
 }finally{
  if(DatabaseConnection.isInitialized)await DatabaseConnection.destroy();
  if(IdentityDataSource.isInitialized)await IdentityDataSource.destroy();
 }
}
main().catch(e=>{console.error('FAIL readiness:',e.code||'',e.message);process.exitCode=1;});
