import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import request from 'supertest';
import fs from 'fs';
import os from 'os';
import path from 'path';
import jwt from 'jsonwebtoken';
import sharp from 'sharp';
process.env.JWT_SECRET='s'.repeat(48);
import {applyHttpSecurity,isAllowedOrigin} from '../src/config/http-security';
import {errorHandler} from '../src/shared/middleware/errorHandler.middleware';
import * as identity from '../src/shared/middleware/authenticate.middleware';
import {authenticate} from '../src/shared/middleware/authenticate.middleware';
import {businessContext} from '../src/shared/middleware/business-context.middleware';
import {IdentityDataSource} from '../src/database/data-source';
import {databaseScope} from '../src/database/request-scope';
import {requestContext} from '../src/modules/auditoria/audit';
import {signAccessToken} from '../src/config/jwt';
import {setupWebSocket} from '../src/shared/websocket/socket.server';
import {AuthService} from '../src/modules/auth/auth.service';

function securedApp(env='development') {
  const previous=process.env.NODE_ENV;process.env.NODE_ENV=env;
  const uploads=fs.mkdtempSync(path.join(os.tmpdir(),'uploads-'));
  for(const dir of ['img','qr'])fs.mkdirSync(path.join(uploads,dir));
  fs.writeFileSync(path.join(uploads,'img','foto.webp'),'imagen');
  fs.writeFileSync(path.join(uploads,'img','.oculto'),'secreto');
  fs.writeFileSync(path.join(uploads,'interno.txt'),'no publico');
  fs.writeFileSync(path.join(uploads,'..','.env-'+path.basename(uploads)),'JWT_SECRET=x');
  const app=express();
  applyHttpSecurity(app,uploads);
  app.get('/eco',(_req,res)=>{res.json({ok:true});});
  app.post('/eco',(req,res)=>{res.json({recibido:Object.keys(req.body).length});});
  app.get('/uuid',()=>{throw Object.assign(new Error('invalid input syntax for type uuid'),{code:'22P02'});});
  app.use(errorHandler);
  process.env.NODE_ENV=previous;
  return {app,uploads};
}

test('helmet: sin HSTS ni upgrade-insecure-requests, con nosniff y CSP',async()=>{
  const {app}=securedApp();
  const r=await request(app).get('/eco').expect(200);
  assert.equal(r.headers['strict-transport-security'],undefined);
  assert.equal(r.headers['x-content-type-options'],'nosniff');
  assert.match(r.headers['content-security-policy'],/default-src 'self'/);
  assert.doesNotMatch(r.headers['content-security-policy'],/upgrade-insecure-requests/);
  assert.equal(r.headers['x-powered-by'],undefined);
});

test('CORS: permite FRONTEND_URL y rechaza otros orígenes con 403, nunca "*" con credenciales',async()=>{
  process.env.FRONTEND_URL='http://localhost:8080,http://192.168.1.50:8080';
  const {app}=securedApp('production');
  const ok=await request(app).get('/eco').set('Origin','http://192.168.1.50:8080').expect(200);
  assert.equal(ok.headers['access-control-allow-origin'],'http://192.168.1.50:8080');
  assert.equal(ok.headers['access-control-allow-credentials'],'true');
  const bad=await request(app).get('/eco').set('Origin','http://evil.example').expect(403);
  assert.equal(bad.body.error.code,'ORIGEN_NO_PERMITIDO');
  assert.equal(bad.headers['access-control-allow-origin'],undefined);
  await request(app).options('/eco').set('Origin','http://evil.example').set('Access-Control-Request-Method','POST').expect(403);
  await request(app).get('/eco').expect(200); // app móvil / proxy local sin Origin
  process.env.NODE_ENV='production';
  assert.equal(isAllowedOrigin('http://localhost:5555'),false,'en producción no se abre cualquier puerto local');
  process.env.NODE_ENV='development';
  assert.equal(isAllowedOrigin('http://localhost:5555'),true);
  process.env.NODE_ENV='test';
});

test('body: JSON mal formado da 400 y uno mayor a 1 MB da 413, sin error interno',async()=>{
  const {app}=securedApp();
  const malformed=await request(app).post('/eco').set('Content-Type','application/json').send('{"a":').expect(400);
  assert.equal(malformed.body.error.code,'JSON_INVALIDO');
  const big=await request(app).post('/eco').send({texto:'x'.repeat(1_100_000)}).expect(413);
  assert.equal(big.body.error.code,'CUERPO_DEMASIADO_GRANDE');
  await request(app).post('/eco').send({texto:'x'.repeat(10_000)}).expect(200);
});

test('uploads: solo img y qr, sin listado, ocultos, traversal ni archivos internos',async()=>{
  const {app,uploads}=securedApp();
  const img=await request(app).get('/uploads/img/foto.webp').expect(200);
  assert.match(img.headers['content-security-policy'],/sandbox/);
  assert.equal(img.headers['x-content-type-options'],'nosniff');
  for(const p of ['/uploads/','/uploads/img/','/uploads/interno.txt','/uploads/img/.oculto',
    '/uploads/img/..%2finterno.txt','/uploads/img/%2e%2e/%2e%2e/.env-'+path.basename(uploads),'/uploads/../package.json']){
    const r=await request(app).get(p);
    assert.ok([403,404].includes(r.status),p+' → '+r.status);
    assert.doesNotMatch(r.text,/no publico|secreto|JWT_SECRET/,p);
  }
});

test('errores: un UUID manipulado responde 400 y el error interno no expone detalles',async()=>{
  const {app}=securedApp();
  const r=await request(app).get('/uuid').expect(400);
  assert.equal(r.body.error.code,'VALIDACION');
  assert.doesNotMatch(JSON.stringify(r.body),/syntax|uuid|stack/i);
});

test('tokens: sin token, firmado con otra clave, vencido, otra audiencia o sesión sin 2FA → 401',async()=>{
  const app=express();
  app.get('/privada',(req,res,next)=>requestContext.run({requestId:'r1'},()=>authenticate(req as any,res,next)),(_req,res)=>{res.json({ok:true});});
  app.use(errorHandler);
  const payload={sub:'u1',username:'ana',rol:'ADMINISTRADOR',sid:'s1',version:1};
  assert.equal((await request(app).get('/privada').expect(401)).body.error.code,'TOKEN_REQUERIDO');
  for(const token of [
    'no-es-un-jwt',
    jwt.sign(payload,'otra-clave-de-32-caracteres-minimo!!',{expiresIn:'15m',issuer:'minimarket',audience:'minimarket-app'}),
    jwt.sign({...payload,iat:Math.floor(Date.now()/1000)-3600,exp:Math.floor(Date.now()/1000)-60},process.env.JWT_SECRET!,{issuer:'minimarket',audience:'minimarket-app'}),
    jwt.sign(payload,process.env.JWT_SECRET!,{expiresIn:'15m',issuer:'minimarket',audience:'otra-app'}),
    jwt.sign(payload,process.env.JWT_SECRET!,{expiresIn:'15m',algorithm:'HS512',issuer:'minimarket',audience:'minimarket-app'}),
    jwt.sign({sub:'u1'},process.env.JWT_SECRET!,{expiresIn:'15m',issuer:'minimarket',audience:'minimarket-app'}),
  ]){
    const r=await request(app).get('/privada').set('Authorization','Bearer '+token).expect(401);
    assert.equal(r.body.error.code,'TOKEN_INVALIDO');
  }
  // Token bien firmado pero sin sesión activa con MFA completado (o revocada al
  // cerrar sesión / cambiar contraseña): la consulta de sesión no devuelve filas.
  const query=mock.method(IdentityDataSource,'query',async(sql:string)=>{
    assert.match(sql,/u\.mfa_enabled/);assert.match(sql,/NOT s\.revocada/);assert.match(sql,/s\.session_version=u\.session_version/);
    return [];
  });
  try{
    const r=await request(app).get('/privada').set('Authorization','Bearer '+signAccessToken(payload)).expect(401);
    assert.equal(r.body.error.code,'TOKEN_REVOCADO');
  }finally{query.mock.restore();}
});

test('roles: el vendedor no accede a rutas de administrador y el auditor no entra a datos comerciales',async()=>{
  let rol='VENDEDOR';
  const auth=mock.method(identity,'authenticate',(req:any,_res:any,next:any)=>{req.user={id:'seller-one',rol,empresaId:'e',sucursalId:'s'};next();});
  try{
    const app=express();app.use(express.json());
    app.use('/productos',require('../src/modules/productos/productos.routes').default);
    app.use('/configuracion',require('../src/modules/configuracion/configuracion.routes').default);
    app.use('/ventas',require('../src/modules/ventas/ventas.routes').default);
    app.use('/cajas',require('../src/modules/cajas/cajas.routes').default);
    app.use('/proveedores',require('../src/modules/proveedores/proveedores.routes').default);
    app.use('/categorias',require('../src/modules/categorias/categorias.routes').default);
    app.use((e:any,_req:any,res:any,_next:any)=>res.status(e.statusCode||500).json({code:e.code}));
    for(const [method,p] of [['post','/productos'],['put','/productos/x'],['delete','/productos/x'],['post','/productos/x/imagen'],
      ['put','/configuracion'],['post','/configuracion/qr-upload'],['post','/ventas/x/anular'],['get','/cajas'],
      ['post','/proveedores'],['delete','/categorias/1'],['get','/productos/x/kardex']] as const){
      const r=await (request(app) as any)[method](p).send({});
      assert.equal(r.status,403,method+' '+p);assert.equal(r.body.code,'SIN_PERMISOS');
    }
  }finally{auth.mock.restore();}
  const app=express();
  app.use((req:any,_res,next)=>{req.user={id:'aud',rol:'AUDITOR_GENERAL',empresaId:'e',sucursalId:'s'};next();},businessContext as any,(_req,res)=>{res.json({ok:true});});
  app.use((e:any,_req:any,res:any,_next:any)=>res.status(e.statusCode||500).json({code:e.code}));
  assert.equal((await request(app).get('/productos')).status,403);
});

test('IDOR: un vendedor no puede ver ni imprimir la venta de otro cambiando el ID',async()=>{
  const sales:Record<string,any>={'venta-propia':{id:'venta-propia',usuario_id:'seller-one',items:[],pagos:[],usuario:{username:'uno'}},
    'venta-ajena':{id:'venta-ajena',usuario_id:'seller-two',items:[],pagos:[],usuario:{username:'dos'}}};
  const manager:any={
    getRepository:()=>({findOne:async({where}:any)=>sales[where.id]||null,find:async()=>[]}),
    query:async(sql:string)=>/roles/.test(sql)?[{nombre:'VENDEDOR'}]:[],
  };
  const auth=mock.method(identity,'authenticate',(req:any,_res:any,next:any)=>{req.user={id:'seller-one',rol:'VENDEDOR'};next();});
  try{
    const app=express();
    app.use((_req,_res,next)=>requestContext.run({requestId:'r',userId:'seller-one'} as any,()=>databaseScope.run(manager,next)));
    app.use('/ventas',require('../src/modules/ventas/ventas.routes').default);
    app.use((e:any,_req:any,res:any,_next:any)=>res.status(e.statusCode||500).json({code:e.code}));
    await request(app).get('/ventas/venta-propia').expect(200);
    assert.equal((await request(app).get('/ventas/venta-ajena').expect(403)).body.code,'SIN_PERMISOS');
    assert.equal((await request(app).get('/ventas/venta-ajena/recibo').expect(403)).body.code,'SIN_PERMISOS');
  }finally{auth.mock.restore();}
});

test('Socket.IO: rechaza conexión sin token, con token inválido y al auditor; acepta sesión válida',async()=>{
  let middleware:any;
  setupWebSocket({use:(fn:any)=>{middleware=fn;},on:()=>{}} as any);
  const connect=(auth:any)=>new Promise<any>(resolve=>{const socket:any={handshake:{auth},data:{}};middleware(socket,(err?:Error)=>resolve({err,socket}));});
  assert.ok((await connect({})).err);
  assert.ok((await connect({token:'basura'})).err);
  const token=signAccessToken({sub:'u1',username:'ana',rol:'VENDEDOR',sid:'s1',version:1});
  let row:any={id:'u1',username:'ana',rol:'AUDITOR_GENERAL',empresa_id:'e',sucursal_id:'s'};
  const query=mock.method(IdentityDataSource,'query',async()=>row?[row]:[]);
  try{
    assert.ok((await connect({token})).err,'auditor');
    row=null;assert.ok((await connect({token})).err,'sesión revocada');
    row={id:'u1',username:'ana',rol:'VENDEDOR',empresa_id:'e',sucursal_id:'s'};
    const ok=await connect({token});assert.equal(ok.err,undefined);assert.equal(ok.socket.data.user.rol,'VENDEDOR');
  }finally{query.mock.restore();}
});

test('login y 2FA: límite de 10 intentos por minuto por IP (además del bloqueo por cuenta)',async()=>{
  const login=mock.method(AuthService.prototype,'login',async()=>{throw Object.assign(new Error('x'),{statusCode:401,code:'CREDENCIALES_INVALIDAS'});});
  try{
    const app=express();app.use(express.json());
    app.use('/auth',require('../src/modules/auth/auth.routes').default);
    app.use((e:any,_req:any,res:any,_next:any)=>res.status(e.statusCode||500).json({code:e.code}));
    for(let i=0;i<10;i++)await request(app).post('/auth/login').send({username:'ana',password:'Clave-incorrecta1'}).expect(401);
    await request(app).post('/auth/login').send({username:'ana',password:'Clave-incorrecta1'}).expect(429);
    await request(app).post('/auth/mfa/verify').send({challengeToken:'t',code:'123456'}).expect(429);
  }finally{login.mock.restore();}
});

test('subida de QR: valida el contenido, no la extensión, y guarda PNG con nombre aleatorio',async()=>{
  const {saveQrImage}=require('../src/modules/configuracion/configuracion.routes');
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'qr-'));
  for(const fake of [Buffer.from('<html><script>alert(1)</script></html>'),Buffer.from('MZ\x90\x00 ejecutable'),Buffer.from('%PDF-1.7')]){
    await assert.rejects(()=>saveQrImage(fake,dir),(e:any)=>e.code==='TIPO_INVALIDO');
  }
  const png=await sharp({create:{width:40,height:40,channels:3,background:'#000'}}).jpeg().toBuffer();
  const name=await saveQrImage(png,dir);
  assert.match(name,/^qr-negocio-[0-9a-f-]{36}\.png$/);
  assert.equal((await sharp(path.join(dir,name)).metadata()).format,'png');
  assert.deepEqual(fs.readdirSync(dir),[name]);
});

test('SQL: ninguna consulta manual concatena valores en el texto SQL',()=>{
  // Fragmentos SQL constantes definidos en el código (nunca datos de la petición).
  // Cualquier otra interpolación o concatenación dentro de una consulta falla.
  const constantFragments=new Set(['byName','SEARCH_TEXT','scope','stateFilter','filter','from','range','completed','LINE_COST','ESTADO','CAUSA']);
  const offenders:string[]=[];
  const walk=(dir:string)=>{for(const f of fs.readdirSync(dir,{withFileTypes:true})){
    const p=path.join(dir,f.name);
    if(f.isDirectory())walk(p);
    else if(p.endsWith('.ts')){
      const src=fs.readFileSync(p,'utf8');
      for(const m of src.matchAll(/\.(query|where|andWhere|orWhere|having)\(\s*`([^`]*)`/g))
        for(const hole of m[2].matchAll(/\$\{([^}]*)\}/g))
          if(!constantFragments.has(hole[1].trim()))offenders.push(path.relative(process.cwd(),p)+': ${'+hole[1]+'}');
      for(const m of src.matchAll(/\.(query|where|andWhere|orWhere)\(\s*(['"])[^'"\n]*\2\s*\+\s*([A-Za-z_$][\w$]*)/g))
        if(!constantFragments.has(m[3]))offenders.push(path.relative(process.cwd(),p)+': + '+m[3]);
    }
  }};
  walk(path.join(__dirname,'../src'));
  assert.deepEqual(offenders,[]);
});
