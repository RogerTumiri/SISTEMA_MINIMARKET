import {createHash,createHmac,timingSafeEqual} from 'crypto';
export function canonical(value:any):string {
  if(value===null || typeof value!=='object')return JSON.stringify(value);
  if(value instanceof Date)return JSON.stringify(value.toISOString());
  if(Array.isArray(value))return '['+value.map(canonical).join(',')+']';
  return '{'+Object.keys(value).sort().map(k=>JSON.stringify(k)+':'+canonical(value[k])).join(',')+'}';
}
function key():Buffer {
 const value=process.env.AUDIT_HMAC_KEY||'';
 if(!/^[a-fA-F0-9]{64,}$/.test(value) || value.length%2)throw new Error('AUDIT_HMAC_KEY debe tener al menos 32 bytes hexadecimales');
 return Buffer.from(value,'hex');
}
export const eventHash=(sequence:string|number,previous:string,event:string)=>createHash('sha256').update(sequence+'\n'+previous+'\n'+event).digest('hex');
export const signHash=(hash:string)=>createHmac('sha256',key()).update(hash).digest('hex');
export function validSignature(hash:string,signature:string):boolean {
 return /^[a-f0-9]{64}$/.test(signature)&&timingSafeEqual(Buffer.from(signHash(hash)),Buffer.from(signature));
}
