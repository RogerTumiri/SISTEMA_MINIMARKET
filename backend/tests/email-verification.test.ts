import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'crypto';
import nodemailer from 'nodemailer';
import {IdentityDataSource} from '../src/database/data-source';
import {EmailVerificationService, emailCodeHash} from '../src/modules/usuarios/email-verification';
import {userSchema} from '../src/modules/usuarios/usuarios.routes';
import {resetCodeHash} from '../src/modules/auth/password-reset';

function setup(t:any) {
  const env={SMTP_HOST:'smtp.example.invalid',SMTP_USER:'sender@example.com',SMTP_PASS:'test-only',
    MFA_ENCRYPTION_KEY:'test-only-key-0123456789abcdef0123456789abcdef'};
  const previous={...process.env}; Object.assign(process.env,env);
  t.after(()=>{for(const k of Object.keys(env)) {if(previous[k]===undefined)delete process.env[k];else process.env[k]=previous[k];}});
  const actor=randomUUID(), email='recipient@example.com', codes:any[]=[], events:any[]=[], sent:any[]=[];
  const smtp={verifyFails:false,sendFails:false};
  t.mock.method(nodemailer,'createTransport',()=>({verify:async()=>{if(smtp.verifyFails)throw {code:'EAUTH'};},
    close:()=>{},sendMail:async(m:any)=>{if(smtp.sendFails)throw {code:'EENVELOPE'};sent.push(m);return {accepted:[m.to],rejected:[]};}}) as any);
  async function query(sql:string,args:any[]=[]) {
    if(sql.includes('set_config')||sql.includes('pg_advisory_xact_lock'))return [];
    if(sql.includes('count(*) FILTER'))return [{destination:codes.filter(c=>c.email===args[0]&&c.creado_en>Date.now()-3600000).length,
      actor:codes.filter(c=>c.solicitado_por===args[1]&&c.creado_en>Date.now()-3600000).length}];
    if(sql.startsWith('INSERT INTO email_verification_codes')) {
      const c={id:randomUUID(),solicitado_por:args[0],email:args[1],code_hash:args[2],expira_en:new Date(Date.now()+args[3]*60000),intentos:0,creado_en:Date.now()};
      codes.push(c);return [{id:c.id}];
    }
    if(sql.startsWith('SELECT id,code_hash'))return codes.filter(c=>c.solicitado_por===args[0]&&c.email===args[1]&&!c.usado_en&&!c.invalidado_en).slice(-1);
    if(sql.startsWith('UPDATE email_verification_codes SET invalidado_en')) {
      for(const c of codes)if(sql.includes('WHERE id=$1')?c.id===args[0]:c.solicitado_por===args[0]&&c.email===args[1]&&!c.usado_en&&!c.invalidado_en)c.invalidado_en=Date.now();
      return [];
    }
    if(sql.startsWith('UPDATE email_verification_codes SET intentos')){const c=codes.find(c=>c.id===args[0]);c.intentos++;if(c.intentos>=5)c.invalidado_en=Date.now();return [];}
    if(sql.startsWith('UPDATE email_verification_codes SET usado_en')){codes.find(c=>c.id===args[0]).usado_en=Date.now();return [];}
    if(sql.includes('INSERT INTO audit_outbox')){events.push({action:args[4],payload:args[7]});return [];}
    throw new Error('Unhandled SQL: '+sql.slice(0,90));
  }
  t.mock.method(IdentityDataSource,'query',query);
  t.mock.method(IdentityDataSource,'transaction',async(cb:any)=>{
    const before=structuredClone(codes);
    try{return await cb({query});}catch(e){codes.splice(0,codes.length,...before);throw e;}
  });
  return {svc:new EmailVerificationService(),actor,email,codes,events,sent,smtp,code:()=>/\b\d{6}\b/.exec(sent.at(-1).text)![0]};
}
const invalid=(e:any)=>e.code==='CODIGO_CORREO_INVALIDO'&&e.statusCode===400;

test('new accounts require matching passwords, a valid email and a six-digit confirmation code',()=>{
  const body={nombre_completo:'David',email:' david@example.com ',username:'david',password:'ClaveSegura2026',
    password_confirmation:'ClaveSegura2026',rol:'VENDEDOR',email_verification_code:'123456'};
  assert.equal(userSchema.validate(body).error,undefined);
  assert.equal(userSchema.validate(body).value.email,'david@example.com');
  for(const change of [{email:'wrong'},{password_confirmation:'different'}, {password_confirmation:undefined},
    {email_verification_code:undefined},{email_verification_code:'12345'},{password:'weak',password_confirmation:'weak'}])
    assert.ok(userSchema.validate({...body,...change}).error);
  const edit=userSchema.fork(['password','email_verification_code'],s=>s.optional());
  assert.equal(edit.validate({...body,password:undefined,password_confirmation:undefined,email_verification_code:undefined}).error,undefined);
});

test('verification sends to normalized email and stores only a purpose-bound HMAC; valid code works once',async t=>{
  const s=setup(t);await s.svc.request(s.actor,' RECIPIENT@example.com ');
  const code=s.code(),entry=s.codes[0];
  assert.equal(s.sent[0].to,s.email);
  assert.equal(entry.code_hash,emailCodeHash(s.actor,s.email,code));
  assert.notEqual(entry.code_hash,resetCodeHash(s.actor,code));
  assert.notEqual(entry.code_hash,emailCodeHash(randomUUID(),s.email,code));
  assert.notEqual(entry.code_hash,emailCodeHash(s.actor,'other@example.com',code));
  assert.ok(await s.svc.consume(s.actor,s.email,code) instanceof Date);
  await assert.rejects(()=>s.svc.consume(s.actor,s.email,code),invalid);
  assert.ok(s.events.some(e=>e.action==='CORREO_VERIFICADO'));
  assert.ok(s.events.every(e=>!e.payload.includes(code)));
});

test('five wrong attempts remain committed and invalidate the correct code',async t=>{
  const s=setup(t);await s.svc.request(s.actor,s.email);const code=s.code(),wrong=code==='000000'?'111111':'000000';
  for(let i=1;i<=5;i++) {await assert.rejects(()=>s.svc.consume(s.actor,s.email,wrong),invalid);assert.equal(s.codes[0].intentos,i);}
  await assert.rejects(()=>s.svc.consume(s.actor,s.email,code),invalid);
});

test('expired codes, another administrator and another email cannot confirm ownership',async t=>{
  const s=setup(t);await s.svc.request(s.actor,s.email);const code=s.code();
  await assert.rejects(()=>s.svc.consume(randomUUID(),s.email,code),invalid);
  await assert.rejects(()=>s.svc.consume(s.actor,'other@example.com',code),invalid);
  s.codes[0].expira_en=new Date(Date.now()-1000);
  await assert.rejects(()=>s.svc.consume(s.actor,s.email,code),invalid);
});

test('resends invalidate previous codes and stop after three per destination in one hour',async t=>{
  const s=setup(t);await s.svc.request(s.actor,s.email);
  await s.svc.request(s.actor,s.email);assert.ok(s.codes[0].invalidado_en);
  await s.svc.request(s.actor,s.email);
  await assert.rejects(()=>s.svc.request(s.actor,s.email),(e:any)=>e.statusCode===429);
  assert.equal(s.sent.length,3);
  await assert.rejects(()=>s.svc.request(randomUUID(),s.email),(e:any)=>e.statusCode===429);
});

test('SMTP authentication failure does not claim delivery; rejected delivery invalidates its code',async t=>{
  const s=setup(t);s.smtp.verifyFails=true;
  await assert.rejects(()=>s.svc.request(s.actor,s.email),(e:any)=>e.code==='CORREO_NO_DISPONIBLE');
  assert.equal(s.codes.length,0);assert.equal(s.sent.length,0);
  s.smtp.verifyFails=false;s.smtp.sendFails=true;
  await assert.rejects(()=>s.svc.request(s.actor,s.email),(e:any)=>e.code==='CORREO_NO_DISPONIBLE');
  assert.ok(s.codes[0].invalidado_en);assert.equal(s.sent.length,0);
});

test('the sample sender is reported as unconfigured without attempting SMTP or issuing a code',async t=>{
  const s=setup(t);process.env.SMTP_USER='tu_email@gmail.com';
  let connected=false;
  t.mock.method(nodemailer,'createTransport',()=>{connected=true;throw new Error('Must not connect');});
  await assert.rejects(()=>s.svc.request(s.actor,s.email),(e:any)=>e.code==='CORREO_NO_DISPONIBLE'&&e.message.includes('Falta configurar'));
  assert.equal(connected,false);assert.equal(s.codes.length,0);assert.equal(s.sent.length,0);
});

test('email status reports only whether a real sender is configured', t=>{
  const {emailDeliveryConfigured}=require('../src/config/mailer');
  const keys=['SMTP_HOST','SMTP_USER','SMTP_PASS','SMTP_PORT'], previous:any={};
  for(const k of keys)previous[k]=process.env[k];
  t.after(()=>{for(const k of keys){if(previous[k]===undefined)delete process.env[k];else process.env[k]=previous[k];}});
  Object.assign(process.env,{SMTP_HOST:'smtp.gmail.com',SMTP_PORT:'587',SMTP_USER:'tu_email@gmail.com',SMTP_PASS:'x'});
  assert.equal(emailDeliveryConfigured(),false);
  process.env.SMTP_USER='tienda@example.com'; process.env.SMTP_PASS='';
  assert.equal(emailDeliveryConfigured(),false);
  process.env.SMTP_PASS='app-password';
  assert.equal(emailDeliveryConfigured(),true);
});
