import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import request from 'supertest';
import nodemailer from 'nodemailer';
import {randomUUID} from 'crypto';
import {IdentityDataSource} from '../src/database/data-source';
import {AuthService} from '../src/modules/auth/auth.service';
import {AuthController} from '../src/modules/auth/auth.controller';
import {errorHandler} from '../src/shared/middleware/errorHandler.middleware';
import {generateResetCode,resetCodeHash,resetCodeMatches,RESET_REQUEST_MESSAGE} from '../src/modules/auth/password-reset';
import {verifyPassword} from '../src/shared/security/password';

const ENV={SMTP_HOST:'smtp.example.invalid',SMTP_PORT:'587',SMTP_USER:'sender@example.com',SMTP_PASS:'test-only',
  MFA_ENCRYPTION_KEY:'test-only-key-0123456789abcdef0123456789abcdef'};

// In-memory stand-in for the identity database. Only the statements used by
// the recovery flow are simulated; any other SQL fails the test.
function fakeIdentity(){
  const user:any={id:randomUUID(),email:'edited@example.com',nombre_completo:'David',activo:true,deleted_at:null,
    empresa_id:randomUUID(),sucursal_id:randomUUID(),password_hash:'old',sessionsRevoked:false};
  const codes:any[]=[];const audits:{action:string,payload:string}[]=[];let queries=0;
  const active=()=>codes.filter(c=>!c.usado_en&&!c.invalidado_en);
  async function query(sql:string,args:any[]=[]){
    queries++;
    if(/^SELECT id,email,nombre_completo,empresa_id,sucursal_id FROM usuarios/.test(sql))return args[0]===user.email&&user.activo?[{...user}]:[];
    if(/^SELECT \* FROM usuarios WHERE lower/.test(sql))return args[0]===user.email?[{...user}]:[];
    if(sql.includes('set_config'))return [];
    if(sql.includes('AS recent FROM password_reset_codes'))return [{recent:codes.filter(c=>c.creado_en>Date.now()-3600000).length}];
    if(/^UPDATE password_reset_codes SET invalidado_en=now\(\) WHERE usuario_id=\$1/.test(sql)){active().forEach(c=>c.invalidado_en=Date.now());return [];}
    if(/^UPDATE password_reset_codes SET invalidado_en=now\(\) WHERE id=\$1/.test(sql)){const c=codes.find(c=>c.id===args[0]);if(c&&!c.usado_en)c.invalidado_en=Date.now();return [];}
    if(sql.startsWith('INSERT INTO password_reset_codes')){const c={id:randomUUID(),usuario_id:args[0],code_hash:args[1],expira_en:new Date(Date.now()+args[2]*60000),intentos:0,creado_en:Date.now()};codes.push(c);return [{id:c.id}];}
    if(sql.startsWith('SELECT id,code_hash,intentos,expira_en FROM password_reset_codes')){const c=active().at(-1);return c?[{...c}]:[];}
    if(sql.startsWith('UPDATE password_reset_codes SET intentos=$2')){const c=codes.find(c=>c.id===args[0]);c.intentos=args[1];if(args[1]>=args[2])c.invalidado_en=Date.now();return [];}
    if(sql.startsWith('UPDATE password_reset_codes SET usado_en=now()')){codes.find(c=>c.id===args[0]).usado_en=Date.now();return [];}
    if(sql.includes('INSERT INTO audit_outbox')){audits.push({action:args[4],payload:args[7]});return [];}
    if(sql.includes('UPDATE usuarios SET password_hash')){user.password_hash=args[1];return [];}
    if(sql.includes('UPDATE auth_sessions SET revocada')){user.sessionsRevoked=true;return [];}
    if(sql.includes('UPDATE auth_challenges'))return [];
    throw new Error('SQL no simulado: '+sql.slice(0,80));
  }
  const snapshot=()=>JSON.stringify({user,codes});
  const restore=(s:string)=>{const v=JSON.parse(s);Object.assign(user,v.user);codes.splice(0,codes.length,...v.codes.map((c:any)=>({...c,expira_en:new Date(c.expira_en)})));};
  return {user,codes,audits,query,count:()=>queries,
    transaction:async(cb:any)=>{const before=snapshot();try{return await cb({query});}catch(e){restore(before);throw e;}}};
}

function setup(t:any){
  const previous=Object.fromEntries(Object.keys(ENV).map(k=>[k,process.env[k]]));
  t.after(()=>{for(const [k,v] of Object.entries(previous)){if(v===undefined)delete process.env[k];else process.env[k]=v;}});
  Object.assign(process.env,ENV);
  const db=fakeIdentity();
  const mail={verifyFails:false,sendFails:false,sent:[] as any[]};
  t.mock.method(nodemailer,'createTransport',()=>({
    verify:async()=>{if(mail.verifyFails)throw Object.assign(new Error('Rejected'),{code:'EAUTH'});return true;},
    sendMail:async(m:any)=>{if(mail.sendFails)throw Object.assign(new Error('Delivery failed'),{code:'ECONNECTION'});mail.sent.push(m);return {accepted:[m.to],rejected:[],messageId:'x'};},
    close:()=>{},
  }) as any);
  t.mock.method(IdentityDataSource,'query',db.query);
  t.mock.method(IdentityDataSource,'transaction',db.transaction);
  const lastCode=()=>/\b(\d{6})\b/.exec(mail.sent.at(-1).text)![1];
  return {db,mail,svc:new AuthService(),lastCode};
}

const invalidCode=(e:any)=>e.code==='CODIGO_INVALIDO'&&e.statusCode===400;

test('code is 6 random digits and only its account-bound HMAC is comparable',()=>{
  process.env.MFA_ENCRYPTION_KEY??=ENV.MFA_ENCRYPTION_KEY;
  const codes=new Set(Array.from({length:200},generateResetCode));
  for(const c of codes)assert.match(c,/^\d{6}$/);
  assert.ok(codes.size>190,'los códigos no se repiten de forma sistemática');
  const user=randomUUID(),hash=resetCodeHash(user,'123456');
  assert.match(hash,/^[0-9a-f]{64}$/);
  assert.ok(resetCodeMatches(hash+' ',user,'123456'),'char(64) con relleno');
  assert.equal(resetCodeMatches(hash,user,'123457'),false);
  assert.equal(resetCodeMatches(hash,randomUUID(),'123456'),false,'el código no sirve para otra cuenta');
});

test('SMTP outage is reported equally before any account lookup',async t=>{
  const {db,mail,svc}=setup(t);
  mail.verifyFails=true;
  await assert.rejects(()=>svc.forgotPassword(db.user.email),(e:any)=>e.statusCode===503&&e.code==='CORREO_NO_DISPONIBLE');
  await assert.rejects(()=>svc.forgotPassword('nadie@example.com'),(e:any)=>e.statusCode===503);
  assert.equal(db.count(),0);
  delete process.env.SMTP_PASS;
  await assert.rejects(()=>svc.forgotPassword(db.user.email),(e:any)=>e.statusCode===503);
  assert.equal(mail.sent.length,0,'sin credenciales no se simula ningún envío');
});

test('correct code changes the password once, revokes sessions and audits without secrets',async t=>{
  const {db,mail,svc,lastCode}=setup(t);
  await svc.forgotPassword(' EDITED@example.com ');
  assert.equal(mail.sent.length,1);
  assert.equal(mail.sent[0].to,db.user.email);
  const code=lastCode();
  assert.equal(db.codes.length,1);
  assert.notEqual(db.codes[0].code_hash,code,'nunca se guarda el código en texto plano');
  assert.equal(db.codes[0].code_hash,resetCodeHash(db.user.id,code));
  const minutes=(db.codes[0].expira_en.getTime()-Date.now())/60000;
  assert.ok(minutes>14&&minutes<=15,'vence en 15 minutos');
  await svc.resetPassword(db.user.email,code,'Nueva-Clave-2026');
  assert.ok(await verifyPassword(db.user.password_hash,'Nueva-Clave-2026'),'se guarda con hash');
  assert.equal(db.user.sessionsRevoked,true);
  assert.ok(db.codes[0].usado_en);
  await assert.rejects(()=>svc.resetPassword(db.user.email,code,'Otra-Clave-2026'),invalidCode,'código reutilizado');
  assert.deepEqual(db.audits.map(a=>a.action),['PASSWORD_RECUPERACION_SOLICITADA','PASSWORD_CAMBIADA']);
  for(const a of db.audits){assert.ok(!a.payload.includes(code));assert.ok(!a.payload.includes('Nueva-Clave'));}
});

test('wrong codes count attempts and the fifth failure burns the code',async t=>{
  const {db,svc,lastCode}=setup(t);
  await svc.forgotPassword(db.user.email);
  const code=lastCode(),wrong=code==='000000'?'111111':'000000';
  for(let i=1;i<=5;i++){
    await assert.rejects(()=>svc.resetPassword(db.user.email,wrong,'Nueva-Clave-2026'),invalidCode);
    assert.equal(db.codes[0].intentos,i,'el intento queda registrado aunque la respuesta sea error');
  }
  assert.ok(db.codes[0].invalidado_en);
  await assert.rejects(()=>svc.resetPassword(db.user.email,code,'Nueva-Clave-2026'),invalidCode,'exceso de intentos: ni el código correcto sirve');
  assert.equal(db.user.password_hash,'old');
  assert.equal(db.audits.filter(a=>a.action==='PASSWORD_RECUPERACION_FALLIDA').length,5);
});

test('expired, superseded and disabled-account codes are rejected',async t=>{
  const {db,svc,lastCode}=setup(t);
  await svc.forgotPassword(db.user.email);
  const first=lastCode();
  db.codes[0].expira_en=new Date(Date.now()-1000);
  await assert.rejects(()=>svc.resetPassword(db.user.email,first,'Nueva-Clave-2026'),invalidCode,'expirado');
  await svc.forgotPassword(db.user.email);
  const second=lastCode();
  await svc.forgotPassword(db.user.email);
  const third=lastCode();
  assert.ok(db.codes[1].invalidado_en,'pedir otro código invalida el anterior');
  if(second!==third)await assert.rejects(()=>svc.resetPassword(db.user.email,second,'Nueva-Clave-2026'),invalidCode);
  db.user.activo=false;
  await assert.rejects(()=>svc.resetPassword(db.user.email,third,'Nueva-Clave-2026'),invalidCode,'cuenta desactivada');
  await assert.rejects(()=>svc.resetPassword('nadie@example.com','123456','Nueva-Clave-2026'),invalidCode,'cuenta inexistente: mismo error');
  assert.equal(db.user.password_hash,'old');
});

test('three requests per hour per account; extra requests send nothing',async t=>{
  const {db,mail,svc}=setup(t);
  for(let i=0;i<3;i++)await svc.forgotPassword(db.user.email);
  await svc.forgotPassword(db.user.email);
  assert.equal(mail.sent.length,3);
  assert.equal(db.codes.length,3);
  assert.ok(db.audits.some(a=>a.action==='PASSWORD_RECUPERACION_LIMITADA'));
  for(const c of db.codes)c.creado_en-=3600001;
  await svc.forgotPassword(db.user.email);
  assert.equal(mail.sent.length,4,'pasada una hora se puede volver a pedir');
});

test('failed delivery invalidates the unsent code without revealing the account',async t=>{
  const {db,mail,svc}=setup(t);
  mail.sendFails=true;
  await svc.forgotPassword(db.user.email);
  assert.equal(db.codes.length,1);
  assert.ok(db.codes[0].invalidado_en);
});

test('API answers identically for registered and unknown emails and enforces the password policy',async t=>{
  const {db}=setup(t);
  const app=express();app.use(express.json());
  const ctrl=new AuthController();
  app.post('/forgot',ctrl.forgotPassword);app.post('/reset',ctrl.resetPassword);app.use(errorHandler);
  const known=await request(app).post('/forgot').send({email:db.user.email}).expect(200);
  const unknown=await request(app).post('/forgot').send({email:'nadie@example.com'}).expect(200);
  assert.equal(known.body.message,RESET_REQUEST_MESSAGE);
  assert.deepEqual({...known.body,timestamp:0},{...unknown.body,timestamp:0});
  const weak=await request(app).post('/reset').send({email:db.user.email,code:'123456',newPassword:'abc'}).expect(400);
  assert.equal(weak.body.error.code,'VALIDACION');
  const noUpper=await request(app).post('/reset').send({email:db.user.email,code:'123456',newPassword:'sinmayus123'}).expect(400);
  assert.match(noUpper.body.error.message,/mayúsculas/);
  await request(app).post('/reset').send({email:db.user.email,code:'12a456',newPassword:'Nueva-Clave-2026'}).expect(400);
  const wrong=await request(app).post('/reset').send({email:db.user.email,code:'999999',newPassword:'Nueva-Clave-2026'});
  const missing=await request(app).post('/reset').send({email:'nadie@example.com',code:'999999',newPassword:'Nueva-Clave-2026'});
  assert.equal(wrong.status,400);assert.equal(missing.status,400);
  assert.equal(wrong.body.error.message,missing.body.error.message);
});

test('per-IP limiter stops request floods',async()=>{
  const forgot=mock.method(AuthService.prototype,'forgotPassword',async()=>{});
  try{
    const {recoveryRequestLimiter}=require('../src/modules/auth/auth.routes');
    const app=express();app.use(express.json());
    app.post('/forgot',recoveryRequestLimiter,new AuthController().forgotPassword);
    for(let i=0;i<10;i++)await request(app).post('/forgot').send({email:`a${i}@example.com`}).expect(200);
    const blocked=await request(app).post('/forgot').send({email:'b@example.com'});
    assert.equal(blocked.status,429);
    assert.equal(blocked.body.error.code,'DEMASIADAS_PETICIONES');
  }finally{forgot.mock.restore();}
});
