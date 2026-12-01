import {test} from 'node:test';
import assert from 'node:assert/strict';
import {IdentityDataSource} from '../src/database/data-source';
import {encryptSecret,totp} from '../src/shared/security/totp';
import {unlockAuditSession} from '../src/modules/auditoria/audit-access';

test('audit reauthentication distinguishes reused codes and never unlocks a revoked session',async t=>{
  const previous=process.env.MFA_ENCRYPTION_KEY;
  process.env.MFA_ENCRYPTION_KEY='12'.repeat(32);
  t.after(()=>{if(previous===undefined)delete process.env.MFA_ENCRYPTION_KEY;else process.env.MFA_ENCRYPTION_KEY=previous;});
  const secret='JBSWY3DPEHPK3PXP',step=Math.floor(Date.now()/30000);
  const user:any={id:'auditor',activo:true,mfa_enabled:true,mfa_secret:encryptSecret(secret),mfa_last_step:step};
  let failures=0,unlocks=0,revoked=false;
  const manager={query:async(sql:string,args:any[]=[])=>{
    if(sql.startsWith('SELECT * FROM usuarios'))return [user];
    if(sql.includes('intentos_fallidos=LEAST'))failures++;
    if(sql.startsWith('UPDATE auth_sessions')){if(revoked)return [];unlocks++;return [{id:'session'}];}
    if(sql.startsWith('UPDATE usuarios SET mfa_last_step'))user.mfa_last_step=args[1];
    return [];
  }};
  t.mock.method(IdentityDataSource,'transaction',async(callback:any)=>callback(manager));
  await assert.rejects(()=>unlockAuditSession(user.id,'session',totp(secret,step)),(e:any)=>e.code==='MFA_CODIGO_REUTILIZADO');
  assert.equal(failures,0);
  assert.equal(unlocks,0);
  await assert.rejects(()=>unlockAuditSession(user.id,'session','bad-code'),(e:any)=>e.code==='MFA_INVALIDO');
  assert.equal(failures,1);
  user.mfa_last_step=step-1;
  revoked=true;
  await assert.rejects(()=>unlockAuditSession(user.id,'session',totp(secret,step)),(e:any)=>e.code==='TOKEN_REVOCADO');
  assert.equal(user.mfa_last_step,step-1);
  revoked=false;
  await unlockAuditSession(user.id,'session',totp(secret,step));
  assert.equal(unlocks,1);
});
