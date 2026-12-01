import 'dotenv/config';
import 'reflect-metadata';
import assert from 'node:assert/strict';
import {readFileSync,mkdtempSync,rmSync} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {spawnSync} from 'node:child_process';
import {randomUUID} from 'node:crypto';
const {Client}=require('pg');
const {setup:setupDatabase}=require('../setup-database.js');
async function main(){
 const root=process.env.TEST_POSTGRES_URL||process.env.DATABASE_ADMIN_URL;
 if(!root)throw Error('Se requiere un servidor PostgreSQL local para bases de prueba desechables');
 const suffix=Date.now().toString(),name='ps_setup_test_'+suffix;
 const temporary=mkdtempSync(join(tmpdir(),'predictstock-setup-'));
 const admin=new Client({connectionString:root});await admin.connect();
 let owner:any,business:any,identity:any;const roles:string[]=[];let created=false;
 const urlFor=(role?:string)=>{const url=new URL(root);url.pathname='/'+name;if(role){url.username=role;url.password='Isolated-qa-password-123';}return url.toString();};
 try{
  await admin.query('CREATE DATABASE '+name);created=true;
  owner=new Client({connectionString:urlFor()});await owner.connect();
  process.env.DATABASE_ADMIN_URL=urlFor();
  const codeFile=join(temporary,'setup-code.txt');
  await setupDatabase({codeFile});
  const localCode=readFileSync(codeFile,'utf8');assert.equal(localCode.length,64);
  await setupDatabase({codeFile});
  assert.equal(readFileSync(codeFile,'utf8'),localCode);
  console.log('PASS: instalador real, migraciones idempotentes y código local estable');
  for(const table of ['empresas','sucursales','usuarios','productos','categorias','proveedores','configuracion_negocio'])assert.equal((await owner.query('SELECT count(*)::int AS n FROM '+table)).rows[0].n,0,table);
  console.log('PASS: instalación nueva sin negocios, sucursales, catálogo ni datos del piloto');
  for(const group of ['minimarket_runtime','minimarket_identity']){
   const role='ps_'+(roles.length?'auth_':'app_')+suffix;
   await admin.query("CREATE USER "+role+" PASSWORD 'Isolated-qa-password-123' NOSUPERUSER NOBYPASSRLS");
   await admin.query('GRANT '+group+' TO '+role);roles.push(role);
  }
  const url=new URL(urlFor(roles[0]));
  Object.assign(process.env,{DB_HOST:url.hostname,DB_PORT:url.port,DB_NAME:name,DB_USER:url.username,DB_PASSWORD:url.password,
   IDENTITY_DATABASE_URL:urlFor(roles[1]),JWT_SECRET:'isolated-qa-only-'.repeat(4),MFA_ENCRYPTION_KEY:'34'.repeat(32),INSTALLATION_SETUP_KEY:'56'.repeat(32)});
  const sources=require('../src/database/data-source');business=sources.DatabaseConnection;identity=sources.IdentityDataSource;
  await business.initialize();await identity.initialize();
  const express=require('express'),request=require('supertest');
  const {requestContext}=require('../src/modules/auditoria/audit');
  const {authenticate,sessionUser}=require('../src/shared/middleware/authenticate.middleware');
  const {businessContext}=require('../src/shared/middleware/business-context.middleware');
  const {errorHandler}=require('../src/shared/middleware/errorHandler.middleware');
  const app=express();app.use(express.json());app.use((_q:any,_s:any,next:any)=>requestContext.run({requestId:randomUUID()},next));
  app.use('/instalacion',require('../src/modules/negocio/installation.routes').default);
  app.use('/auth',require('../src/modules/auth/auth.routes').default);
  app.use(authenticate,businessContext);
  app.use('/negocio',require('../src/modules/negocio/negocio.routes').default);
  app.use('/usuarios',require('../src/modules/usuarios/usuarios.routes').default);
  app.use('/configuracion',require('../src/modules/configuracion/configuracion.routes').default);
  app.use(errorHandler);
  const setup={codigo:process.env.INSTALLATION_SETUP_KEY,negocio:{nombre:'Mercado Horizonte',direccion:'Calle Independencia 100',telefono:'70000000'},
   sucursal:{nombre:'Centro',direccion:'Calle Comercio 50',telefono:'70000001'},
   administrador:{nombre_completo:'Administrador QA',username:'adminqa',email:'admin@example.com',password:'Isolated-qa-password-123'}};
  assert.equal((await request(app).get('/instalacion')).body.data.pendiente,true);
  await request(app).get('/auth/sucursales').expect(401);
  await request(app).post('/instalacion').send({...setup,codigo:'invalid-'.repeat(8)}).expect(403);
  const attempts=await Promise.all([request(app).post('/instalacion').send(setup),request(app).post('/instalacion').send(setup)]);
  assert.deepEqual(attempts.map((r:any)=>r.status).sort(),[201,409]);
  const initialized=attempts.find((r:any)=>r.status===201).body.data;
  assert.equal((await request(app).get('/instalacion')).body.data.pendiente,false);
  await request(app).post('/instalacion').send(setup).expect(409);
  console.log('PASS: código de instalación, bloqueo posterior y concurrencia (solo un administrador creado)');
  const auditorEnv={...process.env,AUDITOR_EMPRESA_ID:'',AUDITOR_SUCURSAL_ID:'',AUDITOR_USERNAME:'auditorqa',AUDITOR_EMAIL:'audit@example.com',AUDITOR_PASSWORD:'Isolated-auditor-123'};
  for(let i=0;i<2;i++){
   const provision=spawnSync(process.execPath,['-r','ts-node/register','-r','tsconfig-paths/register','scripts/provision-auditor.ts'],{cwd:join(__dirname,'..'),env:auditorEnv,encoding:'utf8',windowsHide:true});
   assert.equal(provision.status,0,provision.stderr);
  }
  const auditors=(await owner.query("SELECT empresa_id,sucursal_id FROM usuarios WHERE username='auditorqa'")).rows;
  assert.equal(auditors.length,1);assert.equal(auditors[0].empresa_id,initialized.empresa_id);assert.equal(auditors[0].sucursal_id,initialized.sucursal_id);
  console.log('PASS: auditor del nuevo negocio sin identificadores fijos y sin duplicar la cuenta');
  const {AuthService}=require('../src/modules/auth/auth.service');
  const {totp}=require('../src/shared/security/totp');
  const auth=new AuthService();
  async function enroll(username:string){const c=await auth.login(username,setup.administrador.password);const secret=new URL(c.otpauthUri).searchParams.get('secret');return auth.verifyMfa(c.challengeToken,totp(secret,Math.floor(Date.now()/30000)));}
  const primary=await enroll('adminqa');
  const bearer=(token:string)=>'Bearer '+token;
  // This disposable-database test prepares a proof locally; no real emails are sent.
  // SMTP delivery and code validation are covered by email-verification.test.ts.
  async function verifiedUserBody(body:any) {
    const {emailCodeHash}=require('../src/modules/usuarios/email-verification');
    const code='123456';
    await owner.query(`INSERT INTO email_verification_codes(solicitado_por,email,code_hash,expira_en)
      VALUES($1,$2,$3,now()+interval '15 minutes')`,[primary.usuario.id,body.email,emailCodeHash(primary.usuario.id,body.email,code)]);
    return {...body,password_confirmation:body.password,email_verification_code:code};
  }
  const company=initialized.empresa_id,first=initialized.sucursal_id;
  assert.equal(primary.sucursales.length,1);assert.equal(primary.usuario.sucursal_id,first);
  const check=await request(app).get('/negocio').set('Authorization',bearer(primary.accessToken)).expect(200);
  assert.equal(check.body.data.negocio.nombre,'Mercado Horizonte');
  assert.equal(check.body.data.sucursales[0].direccion,'Calle Comercio 50');
  await request(app).put('/negocio').set('Authorization',bearer(primary.accessToken)).send({nombre:'Horizonte renovado',direccion:'Av. Nueva 10',telefono:'71111111'}).expect(200);
  const branches=[first];
  for(const nombre of ['Norte','Sur']){
   const r=await request(app).post('/negocio/sucursales').set('Authorization',bearer(primary.accessToken)).send({nombre,direccion:'Dirección de '+nombre,telefono:'72222222'}).expect(201);
   branches.push(r.body.data.id);
  }
  await request(app).post('/negocio/sucursales').set('Authorization',bearer(primary.accessToken)).send({nombre:' norte '}).expect(409);
  assert.equal((await request(app).get('/auth/sucursales').set('Authorization',bearer(primary.accessToken))).body.data.length,3);
  for(const id of branches){
   assert.equal((await owner.query('SELECT count(*)::int AS n FROM productos WHERE sucursal_id=$1',[id])).rows[0].n,0);
   assert.equal((await owner.query('SELECT count(*)::int AS n FROM unidades_medida WHERE sucursal_id=$1',[id])).rows[0].n,7);
  }
  console.log('PASS: negocio editable, tres sucursales genéricas, nombres únicos y catálogo vacío por sucursal');
  const seller=await request(app).post('/usuarios').set('Authorization',bearer(primary.accessToken)).send(await verifiedUserBody({nombre_completo:'Vendedor QA',email:'seller@example.com',username:'sellerqa',password:setup.administrador.password,rol:'VENDEDOR'})).expect(201);
  const sellerSession=await enroll('sellerqa');
  assert.equal(sellerSession.sucursales.length,1);
  assert.equal((await request(app).get('/auth/sucursales').set('Authorization',bearer(sellerSession.accessToken))).body.data[0].id,first);
  await request(app).post('/auth/sucursal').set('Authorization',bearer(sellerSession.accessToken)).send({sucursalId:branches[1]}).expect(403);
  await request(app).post('/negocio/sucursales').set('Authorization',bearer(sellerSession.accessToken)).send({nombre:'Prohibida'}).expect(403);
  await assert.rejects(()=>auth.login('sellerqa',setup.administrador.password,branches[1]));
  console.log('PASS: vendedor asignado a su sucursal; no enumera ni administra las demás');
  const c=await auth.login('adminqa',setup.administrador.password);
  const another=await auth.verifyMfa(c.challengeToken,primary.recoveryCodes[0]);
  assert.equal(another.sucursales.length,3);
  const switched=await request(app).post('/auth/sucursal').set('Authorization',bearer(another.accessToken)).send({sucursalId:branches[1]}).expect(200);
  const secondary=switched.body.data;
  assert.equal((await sessionUser(secondary.accessToken)).sucursalId,branches[1]);
  await assert.rejects(()=>sessionUser(another.accessToken));
  const config=(await request(app).get('/configuracion').set('Authorization',bearer(secondary.accessToken))).body.data;
  assert.equal(config.nombre_negocio,'Norte');assert.equal(config.direccion,'Dirección de Norte');
  await request(app).get('/configuracion').set('Authorization',bearer(secondary.accessToken)).set('X-Sucursal-Id',first).expect(409);
  await request(app).put('/negocio/sucursales/'+branches[1]).set('Authorization',bearer(primary.accessToken)).send({nombre:'Norte renovada',direccion:'Calle Otra 35',telefono:'73333333',activa:true}).expect(200);
  assert.equal((await request(app).get('/configuracion').set('Authorization',bearer(secondary.accessToken))).body.data.direccion,'Calle Otra 35');
  const pdf=await request(app).get('/configuracion/recibo-prueba?format=pdf&paper=58mm').set('Authorization',bearer(secondary.accessToken)).expect(200);
  assert.equal(pdf.headers['content-type'],'application/pdf');
  console.log('PASS: elección tras MFA, cambio seguro de sesión y recibo según sucursal');
  // A second organization is a security fixture, not public multi-company onboarding.
  const otherCompany=randomUUID(),otherBranch=randomUUID();
  await owner.query('INSERT INTO empresas(id,nombre) VALUES($1,$2)',[otherCompany,'Organización ajena QA']);
  await owner.query('INSERT INTO sucursales(id,empresa_id,nombre) VALUES($1,$2,$3)',[otherBranch,otherCompany,'Sucursal ajena']);
  assert.equal((await auth.branches(primary.usuario.id)).length,3);
  await request(app).put('/negocio/sucursales/'+otherBranch).set('Authorization',bearer(primary.accessToken)).send({nombre:'Intento ajeno'}).expect(404);
  await request(app).post('/auth/sucursal').set('Authorization',bearer(primary.accessToken)).send({sucursalId:otherBranch}).expect(403);
  assert.equal((await request(app).get('/negocio').set('Authorization',bearer(primary.accessToken))).body.data.sucursales.length,3);
  console.log('PASS: aislamiento de otra organización también en listado, edición y acceso');
  // Deactivation cannot remove the current branch or leave an open cashbox unattended.
  await request(app).put('/negocio/sucursales/'+first).set('Authorization',bearer(primary.accessToken)).send({nombre:'Centro',activa:false}).expect(409);
  await owner.query("INSERT INTO cajas(usuario_id,monto_apertura,empresa_id,sucursal_id) VALUES($1,0,$2,$3)",[primary.usuario.id,company,branches[1]]);
  await request(app).put('/negocio/sucursales/'+branches[1]).set('Authorization',bearer(primary.accessToken)).send({nombre:'Norte renovada',activa:false}).expect(409);
  await owner.query("UPDATE cajas SET estado='CERRADA' WHERE sucursal_id=$1",[branches[1]]);
  await request(app).put('/negocio/sucursales/'+branches[1]).set('Authorization',bearer(primary.accessToken)).send({nombre:'Norte renovada',direccion:'Calle Otra 35',activa:false}).expect(200);
  await assert.rejects(()=>sessionUser(secondary.accessToken));await assert.rejects(()=>auth.refresh(secondary.refreshToken));
  assert.equal((await auth.branches(primary.usuario.id)).length,2);
  assert.equal((await owner.query('SELECT count(*)::int AS n FROM cajas WHERE sucursal_id=$1',[branches[1]])).rows[0].n,1);
  await request(app).put('/negocio/sucursales/'+branches[1]).set('Authorization',bearer(primary.accessToken)).send({nombre:'Norte renovada',direccion:'Calle Otra 35',activa:true}).expect(200);
  assert.equal((await auth.branches(primary.usuario.id)).length,3);
  console.log('PASS: desactivación controlada, revocación, historial conservado y reactivación');
  for(const id of branches.slice(1)) await request(app).put('/negocio/sucursales/'+id).set('Authorization',bearer(primary.accessToken)).send({nombre:'Archivada '+id,activa:false}).expect(200);
  process.env.SINGLE_STORE='true';
  const single=(await request(app).get('/negocio').set('Authorization',bearer(primary.accessToken)).expect(200)).body.data;
  assert.equal(single.single_store,true);assert.equal(single.sucursales.length,1);assert.equal(single.sucursales[0].id,first);
  await request(app).post('/negocio/sucursales').set('Authorization',bearer(primary.accessToken)).send({nombre:'No crear'}).expect(409);
  await request(app).put('/negocio/sucursales/'+branches[1]).set('Authorization',bearer(primary.accessToken)).send({nombre:'No reactivar',activa:true}).expect(409);
  assert.equal((await owner.query('SELECT count(*)::int AS n FROM sucursales WHERE empresa_id=$1',[company])).rows[0].n,3);
  process.env.SINGLE_STORE='false';
  assert.equal((await request(app).get('/negocio').set('Authorization',bearer(primary.accessToken))).body.data.sucursales.length,3);
  console.log('PASS: tienda única oculta archivadas, bloquea creación/reactivación y conserva datos para revertir');
  const deactivate=()=>request(app).patch('/usuarios/'+primary.usuario.id+'/toggle-activo').set('Authorization',bearer(primary.accessToken));
  await deactivate().expect(409);
  const newAdmin={nombre_completo:'Propietario QA',email:'owner@example.com',username:'ownerqa',password:setup.administrador.password,rol:'ADMINISTRADOR'};
  await request(app).post('/usuarios').set('Authorization',bearer(primary.accessToken)).send(await verifiedUserBody(newAdmin)).expect(201);
  await deactivate().expect(409);
  await request(app).put('/usuarios/'+primary.usuario.id).set('Authorization',bearer(primary.accessToken)).send({...setup.administrador,password_confirmation:setup.administrador.password,rol:'VENDEDOR'}).expect(409);
  const replacement=await enroll('ownerqa');
  await request(app).patch('/usuarios/'+primary.usuario.id+'/toggle-activo').set('Authorization',bearer(replacement.accessToken)).expect(200);
  await request(app).get('/usuarios').set('Authorization',bearer(primary.accessToken)).expect(401);
  await request(app).patch('/usuarios/'+replacement.usuario.id+'/toggle-activo').set('Authorization',bearer(replacement.accessToken)).expect(409);
  console.log('PASS: entrega al propietario solo tras MFA; último administrador protegido y cuenta inicial deshabilitada sin acceso');
  const payloads=(await owner.query('SELECT payload::text AS p FROM audit_outbox')).rows.map((r:any)=>r.p).join('');
  assert.ok(!payloads.includes(setup.administrador.password));assert.ok(!payloads.includes(process.env.INSTALLATION_SETUP_KEY!));
  console.log('PASS: auditoría sin contraseñas ni código de instalación');
 }finally{
  for(const source of [business,identity])if(source?.isInitialized)await source.destroy();
  if(owner)await owner.end();
  if(created)await admin.query('DROP DATABASE '+name+' WITH (FORCE)');
  for(const role of roles)await admin.query('DROP ROLE '+role);
  await admin.end();
  rmSync(join(temporary,'setup-code.txt'),{force:true});
  require('node:fs').rmdirSync(temporary);
 }
}
main().catch(e=>{console.error(e.code||e.message);process.exitCode=1;});

