import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import {AuthService} from '../src/modules/auth/auth.service';
import {IdentityDataSource} from '../src/database/data-source';
import {verifyAccessToken} from '../src/config/jwt';

test('session can renew after the first access token expires',async()=>{
 process.env.JWT_SECRET='test-session-renewal-'.repeat(3);
 const start=Date.now();let session:any;
 const user={id:'test-user',username:'seller',rol:'VENDEDOR',session_version:1};
 const manager={query:async(sql:string,args:any[]=[])=>{
   if(sql.includes('FROM sucursales'))return [{id:args[0],nombre:'Jumbo'}];
      if(sql.includes('INSERT INTO auth_sessions')){
     const lifetime=sql.includes("interval '15 minutes'")?900:Number(args[3]);
     session={id:'session',usuario_id:user.id,username:user.username,rol:user.rol,activo:true,mfa_enabled:true,current_version:1,session_version:1,expira_en:new Date(start+lifetime*1000)};
     return [session];
   }
   if(sql.includes('FROM auth_sessions s'))return [session];
   return [];
 }};
 const svc=new AuthService(); const transaction=mock.method(IdentityDataSource,'transaction',async(fn:any)=>fn(manager));
 try {
   const initial=await (svc as any).session(manager,user);
   assert.equal(verifyAccessToken(initial.accessToken).exp!-verifyAccessToken(initial.accessToken).iat!,900);
   mock.timers.enable({apis:['Date'],now:start+16*60000});
   const renewed=await svc.refresh(initial.refreshToken);
   assert.ok(renewed.accessToken);assert.notEqual(renewed.refreshToken,initial.refreshToken);
   assert.equal(renewed.expiresIn,900);
 }finally{mock.timers.reset();transaction.mock.restore();}
});
