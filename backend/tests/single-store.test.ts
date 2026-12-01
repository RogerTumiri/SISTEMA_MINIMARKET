import {test} from 'node:test';
import assert from 'node:assert/strict';
import {AuthService} from '../src/modules/auth/auth.service';
test('independent installation refuses switching before any database access',async()=>{
 await assert.rejects(new AuthService().switchBranch('user','session','another-store'),(e:any)=>e.code==='TIENDA_UNICA' && e.statusCode===409);
});
