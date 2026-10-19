import {test} from 'node:test';
import assert from 'node:assert/strict';
import {base32,totp,verifyTotp,encryptSecret,decryptSecret,tokenHash,recoveryHash} from '../src/shared/security/totp';
import {hashPassword,verifyPassword} from '../src/shared/security/password';
import {canonical,eventHash,signHash,validSignature} from '../src/modules/auditoria/chain';
import {auditPayload} from '../src/modules/auditoria/audit';
import bcrypt from 'bcrypt';
process.env.MFA_ENCRYPTION_KEY='01'.repeat(32);
process.env.AUDIT_HMAC_KEY='02'.repeat(32);
test('RFC 6238 official SHA1 vectors',()=>{
 const secret=base32(Buffer.from('12345678901234567890'));
 for(const [seconds,expected] of [[59,'94287082'],[1111111109,'07081804'],[1111111111,'14050471'],[1234567890,'89005924'],[2000000000,'69279037'],[20000000000,'65353130']] as const){
  assert.equal(totp(secret,Math.floor(seconds/30),8),expected);
 }
});
test('TOTP rejects reuse, old steps and malformed codes',()=>{
 const secret=base32(Buffer.alloc(20,7)),now=1700000000000,step=Math.floor(now/30000),code=totp(secret,step);
 assert.equal(verifyTotp(secret,code,null,now),step);
 assert.equal(verifyTotp(secret,code,step,now),null);
 assert.equal(verifyTotp(secret,'12abcd',null,now),null);
 assert.equal(verifyTotp(secret,totp(secret,step-3),null,now),null);
});
test('AES-GCM rejects tampering and uses fresh IVs',()=>{
 const first=encryptSecret('secret'),second=encryptSecret('secret');
 assert.notEqual(first,second);assert.equal(decryptSecret(first),'secret');
 const parts=first.split('.');parts[3]=Buffer.from('modified').toString('base64');
 assert.throws(()=>decryptSecret(parts.join('.')));
});
test('Argon2id PHC storage and bcrypt migration compatibility',async()=>{
 const hash=await hashPassword('Prueba privada 123');
 assert.ok(hash.startsWith('$argon2id$v=19$m=19456,t=2,p=1$'));
 assert.ok(await verifyPassword(hash,'Prueba privada 123'));
 assert.equal(await verifyPassword(hash,'wrong'),false);
 assert.ok(await verifyPassword(await bcrypt.hash('legacy',4),'legacy'));
 assert.notEqual(hash,await hashPassword('Prueba privada 123'));
});
test('Recovery hashes normalize display separators',()=>{
 assert.equal(recoveryHash('aaaa-bbbb-cccc-dddd-eeee-ffff'),recoveryHash('AAAABBBBCCCCDDDDEEEEFFFF'));
 assert.notEqual(tokenHash('token'),tokenHash('other'));
});
test('Audit signing covers payload, sequence and previous hash',()=>{
 const content=canonical({z:1,payload:{resultado:'ACEPTADO'},a:'x'});
 assert.equal(content,canonical({a:'x',payload:{resultado:'ACEPTADO'},z:1}));
 const hash=eventHash(1,'0'.repeat(64),content),signature=signHash(hash);
 assert.ok(validSignature(hash,signature));
 assert.equal(validSignature(eventHash(2,'0'.repeat(64),content),signature),false);
 assert.equal(validSignature(eventHash(1,'1'.repeat(64),content),signature),false);
 assert.equal(validSignature(eventHash(1,'0'.repeat(64),content+' '),signature),false);
});
test('Audit allowlist excludes credentials and enforces size',()=>{
 assert.throws(()=>auditPayload({password:'secret'}));
 assert.throws(()=>auditPayload({resultado:'x'.repeat(65536)}));
 assert.throws(()=>auditPayload({resultado:{nested:true}}));
 assert.deepEqual(auditPayload({importe:120,moneda:'BOB'}),{importe:120,moneda:'BOB'});
});
