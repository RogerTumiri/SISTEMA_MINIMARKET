import 'reflect-metadata';
import assert from 'node:assert/strict';
import {readFileSync,readdirSync} from 'node:fs';
import {join} from 'node:path';
import {randomUUID} from 'node:crypto';
const {Client}=require('pg');
async function main(){
 const root=process.env.TEST_POSTGRES_URL;
 if(!root)throw new Error('Se requiere TEST_POSTGRES_URL a un servidor de pruebas desechable');
 const suffix=Date.now().toString();
 const core='mm_test_core_'+suffix,auditDb='mm_test_audit_'+suffix;
 const admin=new Client({connectionString:root});
 await admin.connect();
 const databases:string[]=[];
 const roles:string[]=[];
 let business:any,identity:any,source:any,destination:any,reader:any;
 try{
  for(const name of [core,auditDb]){await admin.query('CREATE DATABASE '+name);databases.push(name);}
  const urlFor=(db:string,user?:string)=>{
   const url=new URL(root);url.pathname='/'+db;
   if(user){url.username=user;url.password='isolated-test-only';}
   return url.toString();
  };
  for(const [db,folder] of [[core,'migrations'],[auditDb,'audit-migrations']]){
   const client=new Client({connectionString:urlFor(db)});await client.connect();
   try{
    for(const file of readdirSync(join(__dirname,'../src/database',folder)).filter(f=>f.endsWith('.sql')).sort()){
     await client.query('BEGIN');
     try{await client.query(readFileSync(join(__dirname,'../src/database',folder,file),'utf8'));await client.query('COMMIT');}
     catch(e){await client.query('ROLLBACK');console.error('Migration failed:',folder,file);throw e;}
    }
   }finally{await client.end();}
  }
  console.log('PASS: commercial and audit SQL migrations');
  for(const [kind,group] of [['runtime','minimarket_runtime'],['identity','minimarket_identity'],['reader','minimarket_audit_reader'],['writer','minimarket_audit_writer']]){
   const role='mm_test_'+kind+'_'+suffix;
   await admin.query("CREATE USER "+role+" PASSWORD 'isolated-test-only' NOSUPERUSER NOBYPASSRLS");
   await admin.query('GRANT '+group+' TO '+role);roles.push(role);
  }
  const url=new URL(urlFor(core,roles[0]));
  process.env.DB_HOST=url.hostname;process.env.DB_PORT=url.port;process.env.DB_NAME=core;
  process.env.DB_USER=url.username;process.env.DB_PASSWORD=url.password;
  process.env.IDENTITY_DATABASE_URL=urlFor(core,roles[1]);
  process.env.JWT_SECRET='test-jwt-secret-only-'.repeat(4);
  process.env.MFA_ENCRYPTION_KEY='11'.repeat(32);
  process.env.AUDIT_HMAC_KEY='22'.repeat(32);
  const {DataSource}=require('typeorm');
  const sources=require('../src/database/data-source');
  business=sources.DatabaseConnection;identity=sources.IdentityDataSource;
  await business.initialize();await identity.initialize();
  source=new DataSource({type:'postgres',url:urlFor(core)});await source.initialize();
  destination=new DataSource({type:'postgres',url:urlFor(auditDb,roles[3])});await destination.initialize();
  reader=new DataSource({type:'postgres',url:urlFor(auditDb,roles[2])});await reader.initialize();
  const {hashPassword}=require('../src/shared/security/password');
  const {AuthService}=require('../src/modules/auth/auth.service');
  const {totp}=require('../src/shared/security/totp');
  const {sessionUser}=require('../src/shared/middleware/authenticate.middleware');
  const {requestContext}=require('../src/modules/auditoria/audit');
  const {databaseScope}=require('../src/database/request-scope');
  const {relayBatch}=require('../src/modules/auditoria/worker');
  const {verifyChain}=require('../src/modules/auditoria/audit-reader');
  const password='Test-password-123';
  await source.query("INSERT INTO usuarios(rol_id,nombre_completo,email,username,password_hash,empresa_id,sucursal_id) SELECT id,'Test Admin','admin@test.invalid','admin',$1,'00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002' FROM roles WHERE nombre='ADMINISTRADOR'",[await hashPassword(password)]);
  const auth=new AuthService();
  console.log('CHECK: password login'); const first=await auth.login('admin',password);
  assert.equal(first.mfaRequired,true);assert.equal(first.accessToken,undefined);
  const secret=new URL(first.otpauthUri).searchParams.get('secret');
  const code=totp(secret,Math.floor(Date.now()/30000));
  console.log('CHECK: enrollment'); const enrolled=await auth.verifyMfa(first.challengeToken,code);
  assert.equal(enrolled.recoveryCodes.length,10);
  assert.ok((await sessionUser(enrolled.accessToken)).id);
  await assert.rejects(()=>auth.verifyMfa(first.challengeToken,code));
  const again=await auth.login('admin',password);
  await assert.rejects(()=>auth.verifyMfa(again.challengeToken,code));
  console.log('CHECK: recovery'); const recovered=await auth.verifyMfa(again.challengeToken,enrolled.recoveryCodes[0]);
  const third=await auth.login('admin',password);
  await assert.rejects(()=>auth.verifyMfa(third.challengeToken,enrolled.recoveryCodes[0]));
  console.log('PASS: enrollment, mandatory MFA, replay rejection, one-use recovery');
  const me=await sessionUser(recovered.accessToken);
  const company=me.empresaId,branch=me.sucursalId;
  async function scoped(fn:(m:any)=>Promise<any>,scopeBranch:string=branch){
   return requestContext.run({requestId:randomUUID(),userId:me.id,companyId:company,branchId:scopeBranch},()=>business.transaction(async(m:any)=>{
    await m.query("SELECT set_config('app.empresa_id',$1,true),set_config('app.sucursal_id',$2,true),set_config('app.usuario_id',$3,true),set_config('app.solicitud_id',$4,true)",[company,scopeBranch,me.id,randomUUID()]);
    return databaseScope.run(m,()=>fn(m));
   }));
  }
  // Tienda única (migración 018): la base trae la tienda activa ...0002 y la tienda de
  // ejemplo ...0003 («Líder», migración 013) desactivada. No se puede crear ni activar otra.
  const inactiveBranch='00000000-0000-4000-8000-000000000003';
  assert.equal(company,'00000000-0000-4000-8000-000000000001');assert.equal(branch,'00000000-0000-4000-8000-000000000002');
  assert.deepEqual((await source.query('SELECT id FROM sucursales WHERE activa')).map((r:any)=>r.id),[branch]);
  assert.equal((await source.query('SELECT activa FROM sucursales WHERE id=$1',[inactiveBranch]))[0].activa,false);
  const singleStore=(e:any)=>/una sola tienda|cambiar la tienda/.test(e.message);
  const otherCompany=randomUUID();
  await source.query('INSERT INTO empresas(id,nombre) VALUES($1,$2)',[otherCompany,'Other']);
  await assert.rejects(()=>source.query('INSERT INTO sucursales(id,empresa_id,nombre) VALUES($1,$2,$3)',[randomUUID(),otherCompany,'Other']),singleStore);
  await assert.rejects(()=>source.query('INSERT INTO sucursales(id,empresa_id,nombre,activa) VALUES($1,$2,$3,false)',[randomUUID(),company,'Other']),singleStore);
  await assert.rejects(()=>source.query('UPDATE sucursales SET activa=true WHERE id=$1',[inactiveBranch]),singleStore);
  console.log('PASS: single active store, no second store, inactive sample store cannot be reactivated');
  assert.equal((await business.query('SELECT * FROM productos')).length,0);
  // El stock inicial entra por un movimiento de ajuste (EXISTENCIA_INICIAL), nunca por la ficha.
  const p=await scoped(async(m:any)=>{
   const [unit]=await m.query('SELECT id FROM unidades_medida LIMIT 1');
   const {ProductosService}=require('../src/modules/productos/productos.service');
   return new ProductosService().crear({nombre:'Prueba',unidad_medida_id:unit.id,precio_venta:10,precio_compra:4,stock_inicial:10,motivo_stock_inicial:'Conteo inicial de prueba'});
  });
  assert.equal(Number(p.stock_actual),10);
  const [initialMove]=await source.query("SELECT tipo_movimiento,referencia_tipo,cantidad_cambio FROM movimientos_inventario WHERE producto_id=$1",[p.id]);
  assert.equal(initialMove.tipo_movimiento,'AJUSTE_ENTRADA');assert.equal(initialMove.referencia_tipo,'EXISTENCIA_INICIAL');assert.equal(Number(initialMove.cantidad_cambio),10);
  // RLS sin contexto: el rol de la aplicación no ve filas aunque existan.
  assert.equal((await source.query('SELECT * FROM productos')).length,1);
  assert.equal((await business.query('SELECT * FROM productos')).length,0);
  // RLS por sucursal: un contexto de la tienda inactiva no ve los datos de la activa, y viceversa.
  await scoped(async(m:any)=>{assert.equal((await m.query('SELECT * FROM productos')).length,0);},inactiveBranch);
  await source.query('INSERT INTO proveedores(empresa_id,sucursal_id,nombre_empresa) VALUES($1,$2,$3)',[company,inactiveBranch,'Other supplier']);
  await scoped(async(m:any)=>{assert.equal((await m.query("SELECT * FROM proveedores WHERE nombre_empresa='Other supplier'")).length,0);});
  const [foreign]=await source.query("SELECT id FROM proveedores WHERE nombre_empresa='Other supplier'");
  await assert.rejects(()=>scoped((m:any)=>m.query('UPDATE productos SET proveedor_id=$1 WHERE id=$2',[foreign.id,p.id])));
  await assert.rejects(()=>scoped((m:any)=>m.query('INSERT INTO proveedores(empresa_id,sucursal_id,nombre_empresa) VALUES($1,$2,$3)',[company,inactiveBranch,'Forged supplier'])));
  await assert.rejects(()=>scoped((m:any)=>m.query('UPDATE productos SET stock_actual=30 WHERE id=$1',[p.id])));
  await assert.rejects(()=>scoped((m:any)=>m.query('UPDATE producto_precios SET precio_venta=1 WHERE producto_id=$1',[p.id])));
  await assert.rejects(()=>scoped((m:any)=>m.query('INSERT INTO producto_precios(empresa_id,sucursal_id,producto_id,precio_compra,precio_venta) VALUES($1,$2,$3,1,1)',[company,branch,p.id])));
  console.log('PASS: RLS default deny without context, store-scoped isolation, composite FK and ledger protection');
  await scoped(async()=>{
   const {CajasService}=require('../src/modules/cajas/cajas.service');
   await new CajasService().abrir(me.id,0);
  });
  const sale=await scoped(async()=>{
   const {VentasService}=require('../src/modules/ventas/ventas.service');
   return new VentasService().crearVenta([{producto_id:p.id,cantidad:2}],[{metodo_pago:'EFECTIVO',monto:30}],me.id);
  });
  assert.ok(sale.id);
  await scoped(async(m:any)=>{
   const [recon]=await m.query('SELECT * FROM inventario_conciliacion WHERE id=$1',[p.id]);
   assert.equal(Number(recon.diferencia),0);assert.equal(Number(recon.stock_actual),8);
  });
  await assert.rejects(()=>scoped(async()=>{
   const {VentasService}=require('../src/modules/ventas/ventas.service');
   return new VentasService().crearVenta([{producto_id:p.id,cantidad:1}],[{metodo_pago:'EFECTIVO',monto:1}],me.id);
  }));
  await scoped(async()=>{
   const {VentasService}=require('../src/modules/ventas/ventas.service');
   await new VentasService().anular(sale.id,'Prueba de anulación',me.id);
  });
  await assert.rejects(()=>scoped(async()=>{
   const {VentasService}=require('../src/modules/ventas/ventas.service');
   await new VentasService().anular(sale.id,'Prueba repetida',me.id);
  }));
  console.log('PASS: stock, payment coverage, transactional rollback, one-time reversal');
  const express=require('express');
  const supertest=require('supertest');
  const {authenticate}=require('../src/shared/middleware/authenticate.middleware');
  const {businessContext}=require('../src/shared/middleware/business-context.middleware');
  const {errorHandler}=require('../src/shared/middleware/errorHandler.middleware');
  const app=express();app.use(express.json());
  app.use((_req:any,_res:any,next:any)=>requestContext.run({requestId:randomUUID()},next));
  app.use('/compras',authenticate,businessContext,require('../src/modules/compras/compras.routes').default);
  app.use('/usuarios',authenticate,businessContext,require('../src/modules/usuarios/usuarios.routes').default);
  app.use(errorHandler);
  const client=supertest(app),header='Bearer '+recovered.accessToken;
  const auditorId=randomUUID();
  await source.query("INSERT INTO usuarios(id,rol_id,nombre_completo,email,username,password_hash,empresa_id,sucursal_id) SELECT $1,id,'Auditor','auditor@test.invalid','auditor',$2,$3,$4 FROM roles WHERE nombre='AUDITOR_GENERAL'",[auditorId,await hashPassword(password),company,branch]);
  await assert.rejects(async()=>source.query("INSERT INTO usuarios(rol_id,nombre_completo,email,username,password_hash,empresa_id,sucursal_id) SELECT id,'Other auditor','second@test.invalid','second',$1,$2,$3 FROM roles WHERE nombre='AUDITOR_GENERAL'",[await hashPassword(password),company,branch]));
  await client.patch('/usuarios/'+auditorId+'/toggle-activo').set('Authorization',header).expect(403);
  await client.post('/usuarios/'+auditorId+'/reset-password').set('Authorization',header).send({newPassword:'New-password-123'}).expect(403);
  const draft=await client.post('/compras').set('Authorization',header).send({estado:'BORRADOR',items:[{producto_id:p.id,cantidad:4,precio_unitario:3}]}).expect(201);
  const purchaseId=draft.body.data.id;
  await client.post('/compras/'+purchaseId+'/recibir').set('Authorization',header).send({}).expect(409);
  await client.post('/compras/'+purchaseId+'/aprobar').set('Authorization',header).send({}).expect(200);
  await client.post('/compras/'+purchaseId+'/recibir').set('Authorization',header).send({}).expect(200);
  await client.post('/compras/'+purchaseId+'/recibir').set('Authorization',header).send({}).expect(409);
  const list=await client.get('/compras').set('Authorization',header).expect(200);
  assert.equal(JSON.stringify(list.body).includes('password_hash'),false);
  const lots=await client.get('/compras/lotes').set('Authorization',header).expect(200);
  assert.ok(lots.body.data.some((l:any)=>l.compra_id===purchaseId));
  assert.equal(Number((await source.query('SELECT stock_actual FROM productos WHERE id=$1',[p.id]))[0].stock_actual),14);
  console.log('PASS: HTTP purchase lifecycle, commit/rollback middleware, lots and sensitive-field filtering');
  const concurrent=await Promise.allSettled([1,2].map(()=>scoped(async()=>{
    const {VentasService}=require('../src/modules/ventas/ventas.service');
    return new VentasService().crearVenta([{producto_id:p.id,cantidad:10}],[{metodo_pago:'EFECTIVO',monto:200}],me.id);
  })));
  assert.equal(concurrent.filter(r=>r.status==='fulfilled').length,1);
  assert.equal(Number((await source.query('SELECT stock_actual FROM productos WHERE id=$1',[p.id]))[0].stock_actual),4);
  console.log('PASS: concurrent sales cannot oversell');
  await destination.destroy();
  await assert.rejects(()=>relayBatch(source,destination));
  assert.ok(Number((await source.query('SELECT count(*) AS total FROM audit_outbox WHERE entregado_en IS NULL'))[0].total)>0);
  await destination.initialize();
  const count=await relayBatch(source,destination);
  assert.ok(count>0);assert.equal(await relayBatch(source,destination),0);
  assert.equal((await verifyChain(reader)).valida,true);
  const {exportArchive,verifyArchive}=require('../src/modules/auditoria/archive');
  const {mkdtemp,appendFile,rm,rmdir}=require('node:fs/promises');
  const archiveDir=await mkdtemp(join(require('node:os').tmpdir(),'mm-audit-test-'));
  try{
   const archiveFile=join(archiveDir,'events.jsonl');
   const exported=await exportArchive(reader,'2000-01-01','2100-01-01',archiveFile);
   assert.equal(exported.eventos,count);assert.equal(await verifyArchive(archiveFile),true);
   await appendFile(archiveFile,'alterado');assert.equal(await verifyArchive(archiveFile),false);
   const anchorFile=join(archiveDir,'anchor.json');
   const {spawnSync}=require('node:child_process');
   const anchorCommand=(args:string[])=>spawnSync(process.execPath,['-r','ts-node/register','-r','tsconfig-paths/register','scripts/export-anchor.ts',...args],{
    env:{...process.env,AUDIT_READER_DATABASE_URL:urlFor(auditDb,roles[2])},encoding:'utf8',timeout:20000,
   });
   const anchorCreated=anchorCommand([anchorFile]);assert.equal(anchorCreated.status,0,anchorCreated.stderr);
   assert.equal(anchorCommand(['--verify',anchorFile]).status,0);
   const tailAdmin=new Client({connectionString:urlFor(auditDb)});await tailAdmin.connect();
   const [tail]=await reader.query('SELECT * FROM audit_events ORDER BY secuencia DESC LIMIT 1');
   let removed=false;
   try{
    // Simulate a privileged attacker only inside this disposable test database.
    await tailAdmin.query('ALTER TABLE audit_events DISABLE TRIGGER audit_no_changes');
    await tailAdmin.query('DELETE FROM audit_events WHERE secuencia=$1',[tail.secuencia]);removed=true;
    assert.equal((await verifyChain(reader)).valida,true);
    const truncated=anchorCommand(['--verify',anchorFile]);assert.equal(truncated.status,1,truncated.stderr);
    assert.match(truncated.stderr,/truncamiento/);
   }finally{
    if(removed)await tailAdmin.query('INSERT INTO audit_events(secuencia,event_id,event_text,hash_anterior,hash,firma,empresa_id,usuario_id,solicitud_id,ocurrido_en) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)',[tail.secuencia,tail.event_id,tail.event_text,tail.hash_anterior,tail.hash,tail.firma,tail.empresa_id,tail.usuario_id,tail.solicitud_id,tail.ocurrido_en]);
    await tailAdmin.query('ALTER TABLE audit_events ENABLE TRIGGER audit_no_changes');await tailAdmin.end();
   }
   console.log('PASS: signed archive tamper detection and external anchor detects a deleted tail');
  }finally{
   for(const name of ['events.jsonl','events.jsonl.manifest.json','anchor.json'])await rm(join(archiveDir,name),{force:true});
   await rmdir(archiveDir);
  }
  const [event]=await reader.query('SELECT event_id,event_text FROM audit_events ORDER BY secuencia LIMIT 1');
  await source.query('UPDATE audit_outbox SET entregado_en=NULL WHERE id=$1',[event.event_id]);
  await relayBatch(source,destination);
  assert.equal((await reader.query('SELECT count(*) AS count FROM audit_events'))[0].count,String(count));
  await assert.rejects(()=>reader.query('DELETE FROM audit_events'));
  const auditAdmin=new Client({connectionString:urlFor(auditDb)});await auditAdmin.connect();
  await assert.rejects(()=>auditAdmin.query('TRUNCATE audit_events'));
  await assert.rejects(()=>auditAdmin.query("UPDATE audit_events SET firma=repeat('0',64)"));
  await auditAdmin.end();
  console.log('PASS: outbox retry, idempotent transfer, HMAC chain, reader isolation, immutability');
  await auth.logout(recovered.accessToken,me.id);
  await assert.rejects(()=>sessionUser(recovered.accessToken));
  console.log('PASS: immediate session revocation without Redis');
  const sellerId=randomUUID();
  await source.query("INSERT INTO usuarios(id,rol_id,nombre_completo,email,username,password_hash,empresa_id,sucursal_id) SELECT $1,id,'Seller','seller@test.invalid','seller',$2,$3,$4 FROM roles WHERE nombre='VENDEDOR'",[sellerId,await hashPassword(password),company,branch]);
  for(let i=0;i<5;i++)await assert.rejects(()=>auth.login('seller','wrong'));
  await assert.rejects(()=>auth.login('seller',password));
  assert.ok((await source.query('SELECT bloqueado_hasta FROM usuarios WHERE id=$1',[sellerId]))[0].bloqueado_hasta);
  await source.query('UPDATE usuarios SET bloqueado_hasta=NULL,intentos_fallidos=0 WHERE id=$1',[sellerId]);
  // Todas las cuentas completan MFA: el vendedor se enrola con TOTP y luego usa códigos de recuperación.
  const sellerChallenge=await auth.login('seller',password);
  assert.equal(sellerChallenge.mfaRequired,true);assert.equal(sellerChallenge.accessToken,undefined);
  const sellerSecret=new URL(sellerChallenge.otpauthUri).searchParams.get('secret');
  const seller=await auth.verifyMfa(sellerChallenge.challengeToken,totp(sellerSecret,Math.floor(Date.now()/30000)));
  const sellerCodes:string[]=[...seller.recoveryCodes];
  const sellerLogin=async(secretPassword:string)=>auth.verifyMfa((await auth.login('seller',secretPassword)).challengeToken,sellerCodes.shift()!);
  const rotated=await auth.refresh(seller.refreshToken);
  await assert.rejects(()=>auth.refresh(seller.refreshToken));
  await auth.changePassword(sellerId,password,'New-private-password-123');
  await assert.rejects(()=>sessionUser(rotated.accessToken));
  const newSeller=await sellerLogin('New-private-password-123');
  // Recuperación por código de 6 dígitos: el correo se sustituye solo dentro de esta prueba.
  const mailer=require('../src/config/mailer');let resetCode='';
  const originalSend=mailer.sendPasswordResetCode,originalCheck=mailer.assertPasswordResetEmailAvailable;
  try{
   mailer.assertPasswordResetEmailAvailable=async()=>{};
   mailer.sendPasswordResetCode=async(_email:string,code:string)=>{resetCode=code;};
   await auth.forgotPassword('seller@test.invalid');
  }finally{mailer.sendPasswordResetCode=originalSend;mailer.assertPasswordResetEmailAvailable=originalCheck;}
  assert.match(resetCode,/^\d{6}$/);
  const storedReset=(await source.query('SELECT code_hash FROM password_reset_codes WHERE usuario_id=$1 ORDER BY creado_en DESC LIMIT 1',[sellerId]))[0].code_hash;
  assert.notEqual(storedReset,resetCode);assert.equal(String(storedReset).includes(resetCode),false);
  await auth.resetPassword('seller@test.invalid',resetCode,'Recovered-password-123');
  await assert.rejects(()=>auth.resetPassword('seller@test.invalid',resetCode,'Another-password-123'));
  await assert.rejects(()=>sessionUser(newSeller.accessToken));
  const afterReset=await sellerLogin('Recovered-password-123');
  await source.query('UPDATE usuarios SET activo=false WHERE id=$1',[sellerId]);
  await assert.rejects(()=>sessionUser(afterReset.accessToken));
  console.log('PASS: five-attempt lockout, seller MFA, refresh rotation, password change, reset code and deactivation revocation');
 }finally{
  for(const ds of [business,identity,source,destination,reader])if(ds?.isInitialized)await ds.destroy();
  for(const db of databases)await admin.query('DROP DATABASE '+db+' WITH (FORCE)');
  for(const role of roles)await admin.query('DROP ROLE '+role);
  await admin.end();
 }
}
main().catch(e=>{console.error(e.stack);process.exitCode=1;});


