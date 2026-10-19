import {createHash} from 'crypto';
import {open,readFile,writeFile} from 'fs/promises';
import {createReadStream} from 'fs';
import {DataSource} from 'typeorm';
import {canonical,eventHash,signHash,validSignature} from './chain';
import {verifyChain} from './audit-reader';

// Export without deleting live evidence. A manifest is written only after success.
export async function exportArchive(db:DataSource,from:string,to:string,file:string){
 const start=new Date(from),end=new Date(to);
 if(!Number.isFinite(start.getTime())||!Number.isFinite(end.getTime())||start>=end)throw new Error('Período inválido: inicio inclusivo y fin exclusivo');
 const head=await verifyChain(db);
 if(!head.valida)throw new Error('Cadena alterada; no se puede archivar');
 const handle=await open(file,'wx');
 const digest=createHash('sha256');let count=0,cursor='0';
 try{
  await db.transaction('REPEATABLE READ',async m=>{
   while(true){
    const rows=await m.query('SELECT secuencia,event_id,event_text,hash_anterior,hash,firma FROM audit_events WHERE secuencia>$1 AND secuencia<=$2 AND ocurrido_en>=$3 AND ocurrido_en<$4 ORDER BY secuencia LIMIT 500',[cursor,head.secuencia,start,end]);
    if(!rows.length)break;
    for(const row of rows){
     if(eventHash(row.secuencia,row.hash_anterior,row.event_text)!==row.hash||!validSignature(row.hash,row.firma))throw new Error('Evento alterado durante la exportación');
     const line=canonical(row)+'\n';await handle.writeFile(line);digest.update(line);count++;
    }
    cursor=rows[rows.length-1].secuencia;
   }
  });
 }finally{await handle.close();}
 const manifest={version:1,desde:start.toISOString(),hasta_exclusivo:end.toISOString(),eventos:count,sha256:digest.digest('hex'),ancla:{secuencia:head.secuencia,hash:head.hash},creado_en:new Date().toISOString()};
 const signature=signHash(eventHash(0,'0'.repeat(64),canonical(manifest)));
 await writeFile(file+'.manifest.json',JSON.stringify({...manifest,firma:signature},null,2),{flag:'wx'});
 return manifest;
}

export async function verifyArchive(file:string){
 const {firma,...manifest}=JSON.parse(await readFile(file+'.manifest.json','utf8'));
 if(!validSignature(eventHash(0,'0'.repeat(64),canonical(manifest)),String(firma)))return false;
 const hash=createHash('sha256');for await(const chunk of createReadStream(file))hash.update(chunk);
 return hash.digest('hex')===manifest.sha256;
}
