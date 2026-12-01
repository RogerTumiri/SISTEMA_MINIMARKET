import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import {IdentityDataSource} from '../src/database/data-source';
import {AuthService} from '../src/modules/auth/auth.service';
import {hashPassword} from '../src/shared/security/password';
import {totp,tokenHash} from '../src/shared/security/totp';

for(const role of ['VENDEDOR','ADMINISTRADOR','AUDITOR_GENERAL']) {
  test(`${role} must enroll and verify MFA before receiving a session`,async()=>{
    process.env.MFA_ENCRYPTION_KEY='34'.repeat(32);
    process.env.JWT_SECRET='isolated-enrollment-test-'.repeat(3);
    const password='Isolated-test-123';
    const user:any={id:'00000000-0000-4000-8000-000000000001',username:'isolated',
      rol:role,activo:true,deleted_at:null,bloqueado_hasta:null,mfa_enabled:false,
      password_hash:await hashPassword(password),mfa_last_step:null,session_version:1};
    const challenges=new Map<string,any>();
    let sessions=0, revoked=false, recoveryCount=0;
    const manager={query:async(sql:string,args:any[]=[])=>{
      if(sql.startsWith('SELECT u.*'))return [{...user}];
      if(sql.startsWith('SELECT usuario_id'))return challenges.has(args[0])?[{usuario_id:user.id}]:[];
      if(sql.startsWith('SELECT * FROM auth_challenges'))return [challenges.get(args[0])];
      if(sql.includes('INSERT INTO auth_challenges')) challenges.set(args[1],{
        id:args[1],secret_encrypted:args[2],consumido:false,intentos:0,
        session_version:1,expira_en:new Date(Date.now()+300000)});
      if(sql.startsWith('UPDATE usuarios SET mfa_enabled')) {
        user.mfa_enabled=true;user.mfa_secret=args[1];
      }
      if(sql.startsWith('UPDATE usuarios SET mfa_last_step'))user.mfa_last_step=args[1];
      if(sql.startsWith('UPDATE auth_challenges SET consumido')) for(const c of challenges.values())c.consumido=true;
      if(sql.startsWith('UPDATE auth_sessions SET revocada'))revoked=true;
      if(sql.includes('INSERT INTO mfa_recovery_codes'))recoveryCount++;
      if(sql.includes('FROM sucursales'))return [{id:args[0],nombre:'Jumbo'}];
      if(sql.includes('INSERT INTO auth_sessions')) {sessions++;return [{id:'00000000-0000-4000-8000-000000000002'}];}
      return [];
    }};
    const transaction=mock.method(IdentityDataSource,'transaction',async(callback:any)=>callback(manager));
    try {
      const service=new AuthService();
      const challenge:any=await service.login(user.username,password);
      assert.equal(challenge.mfaRequired,true);
      assert.equal(challenge.enrollmentRequired,true);
      assert.equal(challenge.accessToken,undefined);
      assert.equal(sessions,0);
      await assert.rejects(()=>service.verifyMfa(challenge.challengeToken,'invalid'));
      assert.equal(sessions,0);
      const secret=new URL(challenge.otpauthUri).searchParams.get('secret')!;
      const session:any=await service.verifyMfa(challenge.challengeToken,totp(secret,Math.floor(Date.now()/30000)));
      assert.ok(session.accessToken);
      assert.equal(sessions,1);
      assert.equal(revoked,true);
      assert.equal(user.mfa_enabled,true);
      assert.equal(recoveryCount,10);
      assert.equal(session.recoveryCodes.length,10);
      assert.equal(challenges.get(tokenHash(challenge.challengeToken)).consumido,true);
      const next:any=await service.login(user.username,password);
      assert.equal(next.mfaRequired,true);
      assert.equal(next.enrollmentRequired,false);
      assert.equal(next.otpauthUri,undefined);
      assert.equal(next.accessToken,undefined);
    } finally {transaction.mock.restore();}
  });
}

test('a legacy session without MFA cannot be refreshed',async()=>{
  const transaction=mock.method(IdentityDataSource,'transaction',async(callback:any)=>callback({query:async()=>[{
    id:'legacy',activo:true,mfa_enabled:false,revocada:false,current_version:1,session_version:1,
    expira_en:new Date(Date.now()+600000),
  }]}));
  try {await assert.rejects(()=>new AuthService().refresh('legacy-token'),(e:any)=>e.code==='TOKEN_INVALIDO');}
  finally {transaction.mock.restore();}
});
