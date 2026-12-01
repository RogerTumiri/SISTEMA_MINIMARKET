import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcrypt';
import express from 'express';
import request from 'supertest';
process.env.MFA_ENCRYPTION_KEY='34'.repeat(32);
process.env.JWT_SECRET='flujo-completo-solo-pruebas-'.repeat(3);
import {IdentityDataSource} from '../src/database/data-source';
import {AuthService} from '../src/modules/auth/auth.service';
import {sessionUser} from '../src/shared/middleware/authenticate.middleware';
import {encryptSecret,totp,tokenHash} from '../src/shared/security/totp';
import * as identity from '../src/shared/middleware/authenticate.middleware';
import {VentasService} from '../src/modules/ventas/ventas.service';

// Base en memoria que reproduce las tablas de identidad que toca AuthService.
function identityStore(user:any) {
  const challenges=new Map<string,any>(), sessions=new Map<string,any>();
  const queries:{sql:string,args:any[]}[]=[];
  const manager={query:async(sql:string,args:any[]=[])=>{
    queries.push({sql,args});
    if(sql.startsWith('SELECT u.*,r.nombre AS rol FROM usuarios u JOIN roles r ON r.id=u.rol_id\n        WHERE (u.username=$1 OR u.email=$1)'))
      return args[0]===user.username||args[0]===user.email?[{...user}]:[];
    if(sql.startsWith('SELECT u.*'))return [{...user}];
    if(sql.startsWith('SELECT * FROM usuarios WHERE id=$1'))return [{...user}];
    if(sql.startsWith('SELECT usuario_id'))return challenges.has(args[0])?[{usuario_id:user.id}]:[];
    if(sql.startsWith('SELECT * FROM auth_challenges'))return [challenges.get(args[0])];
    if(sql.includes('INSERT INTO auth_challenges'))challenges.set(args[1],{id:args[1],usuario_id:user.id,consumido:false,intentos:0,session_version:args[3],expira_en:new Date(Date.now()+300000),sucursal_id:args[4]});
    if(sql.startsWith('UPDATE auth_challenges SET consumido'))for(const c of challenges.values())c.consumido=true;
    if(sql.startsWith('UPDATE auth_challenges SET intentos'))for(const c of challenges.values())if(c.id===args[0])c.intentos++;
    if(sql.includes('intentos_fallidos=LEAST'))user.intentos_fallidos++;
    if(sql.startsWith('UPDATE usuarios SET password_hash=$2 WHERE id=$1'))user.password_hash=args[1];
    if(sql.startsWith('UPDATE usuarios SET password_hash=$2,reset_token'))Object.assign(user,{password_hash:args[1],session_version:user.session_version+1});
    if(sql.startsWith('UPDATE usuarios SET mfa_last_step'))user.mfa_last_step=args[1];
    if(sql.startsWith('UPDATE auth_sessions SET revocada=true'))for(const s of sessions.values())s.revocada=true;
    if(sql.includes('FROM sucursales'))return [{id:args[0],nombre:'Tienda'}];
    if(sql.includes('INSERT INTO auth_sessions')){const id='00000000-0000-4000-8000-0000000000'+String(10+sessions.size);sessions.set(id,{id,revocada:false,session_version:args[2]});return [{id}];}
    return [];
  }};
  // Consulta de authenticate/sessionUser: sesión activa, no revocada, misma versión y MFA completo.
  const sessionQuery=async(_sql:string,args:any[])=>{
    const s=sessions.get(args[1]);
    return s&&!s.revocada&&user.mfa_enabled&&s.session_version===user.session_version&&user.session_version===args[2]&&args[0]===user.id
      ?[{id:user.id,username:user.username,rol:user.rol,empresa_id:'e',sucursal_id:'s'}]:[];
  };
  return {manager,queries,sessions,sessionQuery};
}

test('flujo completo: hash antiguo migra a Argon2id, 2FA obligatorio, SQLi inerte y la contraseña vieja deja de servir',async()=>{
  const secret='JBSWY3DPEHPK3PXP';
  const user:any={id:'00000000-0000-4000-8000-000000000001',username:'cajera',email:'cajera@example.com',empresa_id:'e',sucursal_id:'s',
    activo:true,deleted_at:null,bloqueado_hasta:null,intentos_fallidos:0,rol:'VENDEDOR',
    password_hash:await bcrypt.hash('Clave-Antigua-1',4),mfa_enabled:true,mfa_secret:encryptSecret(secret),mfa_last_step:null,session_version:1};
  const db=identityStore(user);
  const transaction=mock.method(IdentityDataSource,'transaction',async(cb:any)=>cb(db.manager));
  const query=mock.method(IdentityDataSource,'query',db.sessionQuery);
  const svc=new AuthService();
  try{
    // Negativos: contraseña incorrecta e intento de inyección SQL en el usuario.
    await assert.rejects(()=>svc.login('cajera','Clave-incorrecta-1'),(e:any)=>e.code==='CREDENCIALES_INVALIDAS');
    assert.equal(user.intentos_fallidos,1);
    const payload="' OR '1'='1' --";
    await assert.rejects(()=>svc.login(payload,'x'),(e:any)=>e.code==='CREDENCIALES_INVALIDAS');
    const lookup=db.queries.filter(q=>q.sql.includes('(u.username=$1 OR u.email=$1)')).pop()!;
    assert.equal(lookup.args[0],payload,'el valor viaja como parámetro');
    assert.ok(!lookup.sql.includes(payload),'nunca dentro del texto SQL');

    // Positivo: login correcto con hash bcrypt heredado → se rehashea con Argon2id.
    assert.ok(user.password_hash.startsWith('$2'));
    const challenge:any=await svc.login('cajera','Clave-Antigua-1');
    assert.equal(challenge.mfaRequired,true);
    assert.equal(challenge.accessToken,undefined,'sin token antes del segundo factor');
    assert.ok(user.password_hash.startsWith('$argon2id$v=19$m=19456,t=2,p=1$'));

    // El desafío de 2FA no sirve como token de acceso.
    await assert.rejects(()=>sessionUser(challenge.challengeToken),(e:any)=>e.name==='JsonWebTokenError');
    // Código TOTP incorrecto: rechazado.
    await assert.rejects(()=>svc.verifyMfa(challenge.challengeToken,'000000'),(e:any)=>e.code==='CREDENCIALES_INVALIDAS');
    // Código correcto: recién aquí hay sesión.
    const session:any=await svc.verifyMfa(challenge.challengeToken,totp(secret,Math.floor(Date.now()/30000)));
    assert.ok(session.accessToken&&session.refreshToken);
    assert.equal((await sessionUser(session.accessToken)).rol,'VENDEDOR');
    // Token manipulado (rol cambiado sin firma válida): rechazado.
    const [h,b,s]=session.accessToken.split('.');
    const forged=[h,Buffer.from(JSON.stringify({...JSON.parse(Buffer.from(b,'base64url').toString()),rol:'ADMINISTRADOR'})).toString('base64url'),s].join('.');
    await assert.rejects(()=>sessionUser(forged),(e:any)=>e.name==='JsonWebTokenError');

    // Cambio de contraseña: el token anterior y la contraseña vieja dejan de servir.
    await svc.changePassword(user.id,'Clave-Antigua-1','Clave-Nueva-2026');
    await assert.rejects(()=>sessionUser(session.accessToken),(e:any)=>e.code==='TOKEN_REVOCADO');
    await assert.rejects(()=>svc.login('cajera','Clave-Antigua-1'),(e:any)=>e.code==='CREDENCIALES_INVALIDAS');
    assert.equal((await svc.login('cajera','Clave-Nueva-2026') as any).mfaRequired,true);
    // Cerrar sesión revoca la sesión en la base.
    const second:any=await svc.verifyMfa((await svc.login('cajera','Clave-Nueva-2026') as any).challengeToken,totp(secret,Math.floor(Date.now()/30000)+1));
    await sessionUser(second.accessToken);
    await svc.logout('',user.id);
    await assert.rejects(()=>sessionUser(second.accessToken),(e:any)=>e.code==='TOKEN_REVOCADO');
    assert.ok(db.queries.every(q=>!JSON.stringify(q.args).includes('Clave-Nueva-2026')),'la contraseña nunca llega en claro a la base');
    assert.ok(tokenHash(challenge.challengeToken)!==challenge.challengeToken);
  }finally{transaction.mock.restore();query.mock.restore();}
});

test('ventas: precio desde la base, descuentos solo del administrador y cantidades inválidas rechazadas',async()=>{
  let rol='VENDEDOR';
  const auth=mock.method(identity,'authenticate',(req:any,_res:any,next:any)=>{req.user={id:'u1',rol,empresaId:'e',sucursalId:'s'};next();});
  const crear=mock.method(VentasService.prototype,'crearVenta',async()=>({id:'v1',total:10,created_at:new Date()} as any));
  try{
    const app=express();app.use(express.json());
    app.use('/ventas',require('../src/modules/ventas/ventas.routes').default);
    app.use((e:any,_req:any,res:any,_next:any)=>res.status(e.statusCode||500).json({code:e.code}));
    const item={producto_id:'00000000-0000-4000-8000-000000000009',cantidad:1};
    const pagos=[{metodo_pago:'EFECTIVO',monto:10}];
    await request(app).post('/ventas').send({items:[item],pagos}).expect(201);
    for(const body of [
      {items:[{...item,precio_unitario:0.01}],pagos},           // precio enviado por el cliente
      {items:[{...item,cantidad:-3}],pagos},                     // cantidad negativa
      {items:[{...item,cantidad:0}],pagos},
      {items:[{...item,producto_id:"1' OR '1'='1"}],pagos},      // inyección en el ID
      {items:[item],pagos:[{metodo_pago:'BITCOIN',monto:10}]},
      {items:[item],pagos:[{metodo_pago:'EFECTIVO',monto:-10}]},
      {items:[item],pagos,total:0.01},
    ])assert.equal((await request(app).post('/ventas').send(body)).status,400,JSON.stringify(body));
    assert.equal((await request(app).post('/ventas').send({items:[{...item,descuento_item:9.99}],pagos})).body.code,'SIN_PERMISOS');
    assert.equal((await request(app).post('/ventas').send({items:[item],pagos,descuento_global:100})).status,403);
    rol='ADMINISTRADOR';
    await request(app).post('/ventas').send({items:[{...item,descuento_item:1}],pagos}).expect(201);
    assert.equal(crear.mock.callCount(),2,'solo las ventas válidas llegan al servicio');
  }finally{auth.mock.restore();crear.mock.restore();}
});
