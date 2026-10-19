import * as crypto from 'crypto';
import bcrypt from 'bcrypt';

// Node >=24.7 exposes native Argon2. Store interoperable PHC strings.
function derive(password:string,salt:Buffer,memory:number,passes:number,parallelism:number,length:number):Promise<Buffer> {
  const argon2=(crypto as any).argon2;
  if(typeof argon2!=='function')throw new Error('Se requiere Node.js >=24.7 con Argon2 nativo');
  return new Promise((resolve,reject)=>argon2('argon2id',{
    message:password,nonce:salt,memory,passes,parallelism,tagLength:length
  },(error:Error|null,key:Buffer)=>error?reject(error):resolve(key)));
}
export async function hashPassword(password:string):Promise<string> {
  const salt=crypto.randomBytes(16);
  const key=await derive(password,salt,19456,2,1,32);
  return '$argon2id$v=19$m=19456,t=2,p=1$'+salt.toString('base64').replace(/=+$/,'')+'$'+key.toString('base64').replace(/=+$/,'');
}
export async function verifyPassword(hash:string,password:string):Promise<boolean> {
  if(hash.startsWith('$2'))return bcrypt.compare(password,hash);
  const match=/^\$argon2id\$v=19\$m=(\d+),t=(\d+),p=(\d+)\$([A-Za-z0-9+/]+)\$([A-Za-z0-9+/]+)$/.exec(hash);
  if(!match)return false;
  const [,m,t,p,s,k]=match;
  const memory=Number(m),passes=Number(t),parallelism=Number(p),expected=Buffer.from(k,'base64');
  if(memory<8 || memory>262144 || passes<1 || passes>10 || parallelism<1 || parallelism>16 || expected.length<16 || expected.length>64)return false;
  const key=await derive(password,Buffer.from(s,'base64'),memory,passes,parallelism,expected.length);
  return crypto.timingSafeEqual(key,expected);
}

