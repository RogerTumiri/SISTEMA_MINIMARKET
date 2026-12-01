import {test, mock} from 'node:test';
import assert from 'node:assert/strict';
import {IdentityDataSource} from '../src/database/data-source';
import {AuthService} from '../src/modules/auth/auth.service';
import {hashPassword} from '../src/shared/security/password';

test('locked account explains the wait only after password validation and keeps MFA mandatory', async () => {
  const password = 'Local-test-only-123';
  const user = {
    id:'00000000-0000-4000-8000-000000000001', username:'test-admin',
    activo:true, deleted_at:null, intentos_fallidos:5,
    bloqueado_hasta:new Date(Date.now()+10*60000),
    password_hash:await hashPassword(password), rol:'ADMINISTRADOR',
    mfa_enabled:true, session_version:1,
  };
  const queries:string[] = [];
  const manager = {query:async (sql:string,args:any[]=[]) => {
    queries.push(sql);
    if(sql.includes('FROM sucursales'))return [{id:args[0],nombre:'Jumbo'}];
    if (sql.startsWith('SELECT u.*')) return [{...user}];
    return [];
  }};
  const transaction = mock.method(IdentityDataSource,'transaction',async (callback:any) => callback(manager));
  try {
    const service = new AuthService();
    await assert.rejects(()=>service.login(user.username,password), (error:any)=>{
      assert.equal(error.code,'ACCESO_BLOQUEADO');
      assert.equal(error.statusCode,429);
      assert.ok(error.details.retryAfterSeconds>0 && error.details.retryAfterSeconds<=600);
      return true;
    });
    assert.ok(queries.some(sql=>sql.startsWith('INSERT INTO audit_outbox')));
    assert.equal(queries.some(sql=>sql.startsWith('UPDATE usuarios')),false);
    assert.equal(queries.some(sql=>sql.includes('INSERT INTO auth_sessions')),false);

    await assert.rejects(()=>service.login(user.username,'incorrect'), (error:any)=>error.code==='CREDENCIALES_INVALIDAS');
    user.activo=false;
    await assert.rejects(()=>service.login(user.username,password), (error:any)=>error.code==='CREDENCIALES_INVALIDAS');

    user.activo=true;
    user.bloqueado_hasta=new Date(Date.now()-1000);
    const result:any=await service.login(user.username,password);
    assert.equal(result.mfaRequired,true);
    assert.equal(result.accessToken,undefined);
    assert.equal(result.enrollmentRequired,false);
    assert.equal(queries.some(sql=>sql.includes('INSERT INTO auth_sessions')),false);
  } finally {transaction.mock.restore();}
});
