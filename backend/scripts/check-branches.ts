import 'dotenv/config';
import 'reflect-metadata';
import assert from 'node:assert/strict';
import {readFileSync,readdirSync} from 'node:fs';
import {join} from 'node:path';
import {randomUUID} from 'node:crypto';
const {Client}=require('pg');
async function main(){
 const root=process.env.TEST_POSTGRES_URL || process.env.DATABASE_ADMIN_URL;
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
  const {sessionUser,authenticate}=require('../src/shared/middleware/authenticate.middleware');
  const {requestContext}=require('../src/modules/auditoria/audit');
  const {databaseScope}=require('../src/database/request-scope');
  const {relayBatch}=require('../src/modules/auditoria/worker');
  const {verifyChain}=require('../src/modules/auditoria/audit-reader');

  const company='00000000-0000-4000-8000-000000000001';
  const jumbo='00000000-0000-4000-8000-000000000002',lider='00000000-0000-4000-8000-000000000003';
  const password='Isolated-test-123';
  for(const [username,role,branch] of [['admin','ADMINISTRADOR',jumbo],['david','VENDEDOR',jumbo],['seller-lider','VENDEDOR',lider]]) {
   await source.query("INSERT INTO usuarios(rol_id,nombre_completo,email,username,password_hash,empresa_id,sucursal_id) SELECT id,$1,$2,$1,$3,$4,$5 FROM roles WHERE nombre=$6",[username,username+'@test.invalid',await hashPassword(password),company,branch,role]);
  }
  const auth=new AuthService();
  async function enroll(username:string,branch:string){
   const challenge=await auth.login(username,password,branch);
   const secret=new URL(challenge.otpauthUri).searchParams.get('secret');
   return auth.verifyMfa(challenge.challengeToken,totp(secret,Math.floor(Date.now()/30000)));
  }
  const adminJumbo=await enroll('admin',jumbo);
  const challenge=await auth.login('admin',password,lider);
  const adminLider=await auth.verifyMfa(challenge.challengeToken,adminJumbo.recoveryCodes[0]);
  assert.equal((await sessionUser(adminJumbo.accessToken)).sucursalId,jumbo);
  assert.equal((await sessionUser(adminLider.accessToken)).sucursalId,lider);
  assert.equal(adminLider.usuario.id,adminJumbo.usuario.id);
  assert.equal((await auth.me(adminLider.usuario.id,lider)).sucursal_nombre,'Líder');
  const rotated=await auth.refresh(adminLider.refreshToken);
  assert.equal((await sessionUser(rotated.accessToken)).sucursalId,lider);
  for(const branch of [jumbo,lider]){
   let failure:any;
   await authenticate({headers:{authorization:'Bearer '+rotated.accessToken,'x-sucursal-id':branch}}, {}, (error:any)=>{failure=error;});
   if(branch===jumbo)assert.equal(failure?.code,'SUCURSAL_SESION_CAMBIADA');
   else assert.equal(failure,undefined);
  }
  console.log('PASS: stale browser tab cannot operate in a different branch');
  const david=await enroll('david',jumbo),sellerLider=await enroll('seller-lider',lider);
  assert.equal((await sessionUser(david.accessToken)).sucursalId,jumbo);
  assert.equal((await sessionUser(sellerLider.accessToken)).sucursalId,lider);
  await assert.rejects(()=>auth.login('david',password,lider),(e:any)=>e.code==='SUCURSAL_NO_AUTORIZADA');
  await assert.rejects(()=>auth.login('seller-lider',password,jumbo),(e:any)=>e.code==='SUCURSAL_NO_AUTORIZADA');
  console.log('PASS: admin both branches, mandatory MFA, seller restrictions, refresh retains branch');
  async function scoped(branch:string,fn:any){
   return requestContext.run({requestId:randomUUID(),userId:adminJumbo.usuario.id,companyId:company,branchId:branch},()=>business.transaction(async(m:any)=>{
    await m.query("SELECT set_config('app.empresa_id',$1,true),set_config('app.sucursal_id',$2,true),set_config('app.usuario_id',$3,true)",[company,branch,adminJumbo.usuario.id]);
    return databaseScope.run(m,()=>fn(m));
   }));
  }
  const products:any[]=[];
  for(const branch of [jumbo,lider])await scoped(branch,async(m:any)=>{
   const [unit]=await m.query('SELECT id FROM unidades_medida LIMIT 1');
   const svc=new (require('../src/modules/productos/productos.service').ProductosService)();
   products.push(await svc.crear({nombre:'Producto compartido en nombre',codigo_barras:'QA123',unidad_medida_id:unit.id,precio_compra:5,precio_venta:10,stock_actual:10}));
   assert.ok((await new (require('../src/modules/cajas/cajas.service').CajasService)().abrir(adminJumbo.usuario.id,10)).id);
  });
  await scoped(lider,async(m:any)=>{
   assert.equal((await m.query('SELECT id FROM productos WHERE id=$1',[products[0].id])).length,0);
   assert.equal((await m.query("SELECT username FROM usuarios WHERE username='david'")).length,0);
   assert.equal((await m.query('SELECT id FROM cajas')).length,1);
  });
  await assert.rejects(()=>scoped(lider,async(m:any)=>{
   const [unit]=await m.query('SELECT id FROM unidades_medida LIMIT 1');
   return new (require('../src/modules/productos/productos.service').ProductosService)().crear({nombre:'PRODUCTO COMPARTIDO EN NOMBRE',unidad_medida_id:unit.id,precio_compra:1,precio_venta:2});
  }));
  console.log('PASS: isolated stock/catalog/cashboxes, same barcode/name across branches, duplicate forbidden within branch');
  // Barcode registration, reread, equivalent UPC/EAN scans and branch profiles.
  const {ProductosService}=require('../src/modules/productos/productos.service');
  const {ConfiguracionNegocio}=require('../src/database/entities/configuracion-negocio.entity');
  const {AppDataSource}=require('../src/database/data-source');
  const {receiptProfile}=require('../src/modules/ventas/receipt-profile');
  const barcodeProducts:any[]=[];
  for(const branch of [jumbo,lider]) await scoped(branch,async(m:any)=>{
    const [unit]=await m.query('SELECT id FROM unidades_medida LIMIT 1');
    const svc=new ProductosService();
    const product=await svc.crear({nombre:'QA GTIN',codigo_barras:'0012345678905',unidad_medida_id:unit.id,precio_compra:5,precio_venta:10});
    barcodeProducts.push(product);
    assert.equal((await svc.obtener(product.id)).codigo_barras,'0012345678905');
    for(const code of ['0012345678905','012345678905',']E00012345678905\r\n']) assert.equal((await svc.buscarPorBarcode(code)).id, product.id);
    await m.query("INSERT INTO configuracion_negocio(clave,valor) VALUES('recibo_papel',$1) ON CONFLICT(empresa_id,sucursal_id,clave) DO UPDATE SET valor=EXCLUDED.valor",[branch===jumbo?'58mm':'80mm']);
  });
  await assert.rejects(()=>scoped(jumbo,async(m:any)=>{
    const [unit]=await m.query('SELECT id FROM unidades_medida LIMIT 1');
    return new ProductosService().crear({nombre:'QA duplicate UPC',codigo_barras:'012345678905',unidad_medida_id:unit.id,precio_compra:5,precio_venta:10});
  }),(e:any)=>e.code==='CODIGO_DUPLICADO');
  await assert.rejects(()=>scoped(jumbo,()=>new ProductosService().actualizar(products[0].id,{codigo_barras:'00012345678905'},adminJumbo.usuario.id)),(e:any)=>e.code==='CODIGO_DUPLICADO');
  for(const branch of [jumbo,lider]) await scoped(branch,async()=>{
    const config=Object.fromEntries((await AppDataSource.getRepository(ConfiguracionNegocio).find()).map((i:any)=>[i.clave,i.valor]));
    assert.equal(receiptProfile(config).paper,branch===jumbo?'58mm':'80mm');
  });
  console.log('PASS: persisted barcode with leading zeros, UPC/EAN lookup, duplicate create/edit blocked and independent branch print profiles');
  const sale=await scoped(lider,()=>new (require('../src/modules/ventas/ventas.service').VentasService)().crearVenta(
   [{producto_id:products[1].id,cantidad:2}],[{metodo_pago:'EFECTIVO',monto:20}],adminJumbo.usuario.id));
  assert.equal(Number(sale.total),20);
  await scoped(jumbo,async(m:any)=>{
   assert.equal((await m.query('SELECT id FROM ventas WHERE id=$1',[sale.id])).length,0);
   assert.equal(Number((await m.query('SELECT stock_actual FROM productos WHERE id=$1',[products[0].id]))[0].stock_actual),10);
  });
  const [saleDetail]=await identity.query("SELECT audit_resource_detail($1,$2,'ventas',$3) AS detail",[company,lider,sale.id]);
  assert.equal(saleDetail.detail.usuario,'admin');
  assert.equal(saleDetail.detail.productos.length,1);
  assert.equal(saleDetail.detail.pagos.length,1);
  console.log('PASS: admin sale in Líder, stock and sales isolated from Jumbo, detailed audit items/payments');
  // Exercise the real Python API and new validation column in disposable databases.
  if (process.env.CHECK_PREDICTIONS === '1') {
    await source.query("UPDATE productos SET created_at=NOW()-INTERVAL '60 days'");
    await source.query("UPDATE ventas SET created_at=NOW()-INTERVAL '1 day' WHERE id=$1",[sale.id]);
    const {spawn}=require('node:child_process');
    await new Promise<void>((resolve,reject)=>{
      const child=spawn(join(__dirname,'../../ia_service/.venv/Scripts/python.exe'),['scripts/check_prediction_storage.py'],{
        cwd:join(__dirname,'../../ia_service'),windowsHide:true,
        env:{...process.env,DATABASE_URL:urlFor(core,roles[0]),IA_SERVICE_KEY:'isolated-forecast-test-key-'.repeat(3),
          QA_COMPANY:company,QA_JUMBO:jumbo,QA_LIDER:lider,QA_ACTOR:adminJumbo.usuario.id},
        stdio:'inherit'});
      child.on('error',reject);
      child.on('close',(code:number)=>code===0?resolve():reject(new Error('Falló integración IA aislada')));
    });
  }
  // Login without HTTP requestContext is explicitly supplied by this harness below.
  const {audit}=require('../src/modules/auditoria/audit');
  await scoped(lider,(m:any)=>audit('QA_ACTOR','productos',products[1].id,{resultado:'ACEPTADO'},m));
  while(await relayBatch(source,destination)){}
  const auditContext=require('../src/modules/auditoria/audit-context');
  const enriched=await auditContext.enrichAuditRows(await reader.query('SELECT secuencia,event_text FROM audit_events ORDER BY secuencia DESC LIMIT 100'));
  assert.ok(enriched.some((r:any)=>r.actor?.username==='admin'&&r.sucursal==='Líder'));
  const [detail]=await identity.query("SELECT audit_resource_detail($1,$2,'productos',$3) AS detail",[company,lider,products[1].id]);
  assert.equal(detail.detail.producto,'Producto compartido en nombre');
  assert.equal((await identity.query("SELECT audit_resource_detail($1,$2,'productos',$3) AS detail",[company,jumbo,products[1].id]))[0].detail,null);
  assert.equal((await identity.query("SELECT audit_resource_detail($1,$2,'usuarios',$3) AS detail",[company,jumbo,adminJumbo.usuario.id]))[0].detail.password_hash,undefined);
  await auth.logout(rotated.accessToken,adminJumbo.usuario.id,(await sessionUser(rotated.accessToken)).sessionId);
  await assert.rejects(()=>sessionUser(rotated.accessToken));
  assert.equal((await sessionUser(adminJumbo.accessToken)).sucursalId,jumbo);
  console.log('PASS: named audit context, scoped details, no credentials exposed, independent admin logout');
 }finally{
  for(const ds of [business,identity,source,destination,reader])if(ds?.isInitialized)await ds.destroy();
  for(const db of databases)await admin.query('DROP DATABASE '+db+' WITH (FORCE)');
  for(const role of roles)await admin.query('DROP ROLE '+role);
  await admin.end();
 }
}
main().catch(e=>{console.error(e.stack);process.exitCode=1;});


