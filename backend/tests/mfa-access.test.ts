import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import {IdentityDataSource} from '../src/database/data-source';
import {AuthService} from '../src/modules/auth/auth.service';
import {hashPassword} from '../src/shared/security/password';
import {encryptSecret,totp,tokenHash} from '../src/shared/security/totp';

test('MFA preserves concurrent challenges, explains reused/expired codes and still rejects invalid codes',async()=>{
  process.env.MFA_ENCRYPTION_KEY='12'.repeat(32);
  process.env.JWT_SECRET='isolated-test-key-'.repeat(4);
  const password='Isolated-test-123';
  const secret='JBSWY3DPEHPK3PXP';
  const step=Math.floor(Date.now()/30000);
  const user:any={id:'00000000-0000-4000-8000-000000000001',username:'test-admin',
    activo:true,deleted_at:null,bloqueado_hasta:null,intentos_fallidos:0,
    password_hash:await hashPassword(password),rol:'ADMINISTRADOR',mfa_enabled:true,
    mfa_secret:encryptSecret(secret),mfa_last_step:step,session_version:1};
  const challenges=new Map<string,any>();
  const queries:string[]=[];
  const manager={query:async(sql:string,args:any[]=[])=>{
    queries.push(sql);
    if(sql.startsWith('SELECT u.*'))return [{...user}];
    if(sql.startsWith('SELECT usuario_id'))return challenges.has(args[0])?[{usuario_id:user.id}]:[];
    if(sql.startsWith('SELECT * FROM auth_challenges'))return [challenges.get(args[0])];
    if(sql.includes('INSERT INTO auth_challenges')){
      challenges.set(args[1],{id:args[1],usuario_id:user.id,consumido:false,intentos:0,
        session_version:1,expira_en:new Date(Date.now()+300000)});
    }
    if(sql.startsWith('UPDATE auth_challenges SET consumido')){
      for(const challenge of challenges.values())challenge.consumido=true;
    }
    if(sql.startsWith('UPDATE auth_challenges SET intentos'))challenges.get(args[0]).intentos++;
    if(sql.includes('intentos_fallidos=LEAST'))user.intentos_fallidos++;
    if(sql.startsWith('UPDATE usuarios SET mfa_last_step'))user.mfa_last_step=args[1];
    if(sql.includes('FROM sucursales'))return [{id:args[0],nombre:'Jumbo'}];
      if(sql.includes('INSERT INTO auth_sessions'))return [{id:'00000000-0000-4000-8000-000000000002'}];
    return [];
  }};
  const transaction=mock.method(IdentityDataSource,'transaction',async(callback:any)=>callback(manager));
  try{
    const service=new AuthService();
    const first:any=await service.login(user.username,password);
    const second:any=await service.login(user.username,password);
    assert.equal(challenges.get(tokenHash(first.challengeToken)).consumido,false);
    assert.equal(challenges.get(tokenHash(second.challengeToken)).consumido,false);
    assert.equal(queries.some(sql=>sql.includes('INSERT INTO auth_sessions')),false);

    await assert.rejects(()=>service.verifyMfa(first.challengeToken,totp(secret,step)),
      (error:any)=>error.code==='MFA_CODIGO_REUTILIZADO');
    assert.equal(user.intentos_fallidos,0);
    // A truly wrong code remains a failed attempt and cannot create a session.
    await assert.rejects(()=>service.verifyMfa(first.challengeToken,'abcdef'),
      (error:any)=>error.code==='CREDENCIALES_INVALIDAS');
    assert.equal(user.intentos_fallidos,1);
    assert.equal(queries.some(sql=>sql.includes('INSERT INTO auth_sessions')),false);

    user.mfa_last_step=step-1;
    const session:any=await service.verifyMfa(first.challengeToken,totp(secret,step));
    assert.ok(session.accessToken);
    assert.equal(challenges.get(tokenHash(second.challengeToken)).consumido,true);
    await assert.rejects(()=>service.verifyMfa(second.challengeToken,totp(secret,step)),
      (error:any)=>error.code==='MFA_DESAFIO_VENCIDO');

    const third:any=await service.login(user.username,password);
    challenges.get(tokenHash(third.challengeToken)).expira_en=new Date(Date.now()-1000);
    await assert.rejects(()=>service.verifyMfa(third.challengeToken,totp(secret,step)),
      (error:any)=>error.code==='MFA_DESAFIO_VENCIDO');
    const fourth:any=await service.login(user.username,password);
    user.bloqueado_hasta=new Date(Date.now()+600000);
    await assert.rejects(()=>service.verifyMfa(fourth.challengeToken,totp(secret,step)),
      (error:any)=>error.code==='ACCESO_BLOQUEADO');
  }finally{transaction.mock.restore();}
});
