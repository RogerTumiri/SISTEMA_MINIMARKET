import {DataSource} from 'typeorm';
import {eventHash,validSignature} from './chain';
let reader:DataSource|undefined;
let initializing:Promise<DataSource>|undefined;
export async function auditReader(){
 if(!process.env.AUDIT_READER_DATABASE_URL)throw new Error('AUDIT_READER_DATABASE_URL no configurada');
 if(!reader)reader=new DataSource({type:'postgres',url:process.env.AUDIT_READER_DATABASE_URL,logging:false});
 if(!reader.isInitialized){
  initializing ??= reader.initialize().finally(()=>{initializing=undefined;});
  await initializing;
 }
 return reader;
}
export async function verifyChain(db:DataSource){
 return db.transaction('REPEATABLE READ',async m=>{
  let last='0',previous='0'.repeat(64),count=0;
  while(true){
   const rows=await m.query('SELECT * FROM audit_events WHERE secuencia>$1 ORDER BY secuencia LIMIT 500',[last]);
   if(!rows.length)break;
   for(const row of rows){
    if(BigInt(row.secuencia)!==BigInt(last)+1n || row.hash_anterior!==previous ||
      eventHash(row.secuencia,previous,row.event_text)!==row.hash || !validSignature(row.hash,row.firma)){
      return {valida:false,primera_secuencia_invalida:row.secuencia,consultados:count};
    }
    last=row.secuencia;previous=row.hash;count++;
   }
  }
  return {valida:true,secuencia:last,hash:previous,consultados:count};
 });
}
