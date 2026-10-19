import 'dotenv/config';
import {DataSource} from 'typeorm';
import {canonical,eventHash,signHash} from './chain';

export async function relayBatch(source:DataSource,destination:DataSource):Promise<number> {
 return source.transaction(async m=>{
  const events=await m.query('SELECT * FROM audit_outbox WHERE entregado_en IS NULL ORDER BY ocurrido_en,id LIMIT 100 FOR UPDATE SKIP LOCKED');
  for(const item of events){
   const {entregado_en,...event}=item;
   const content=canonical(event);
   await destination.transaction(async a=>{
    // Lock before reading the head so multiple workers cannot fork the chain.
    await a.query('SELECT pg_advisory_xact_lock(889171)');
    const [head]=await a.query('SELECT * FROM audit_head()');
    const sequence=(BigInt(head?.secuencia||0)+1n).toString();
    const previous=head?.hash||'0'.repeat(64);
    const hash=eventHash(sequence,previous,content);
    await a.query('SELECT audit_append($1,$2,$3,$4,$5,$6)',[item.id,content,sequence,previous,hash,signHash(hash)]);
   });
   await m.query('UPDATE audit_outbox SET entregado_en=now() WHERE id=$1',[item.id]);
  }
  return events.length;
 });
}
async function main(){
 if(!process.env.OUTBOX_DATABASE_URL || !process.env.AUDIT_WRITER_DATABASE_URL)throw new Error('Configure OUTBOX_DATABASE_URL y AUDIT_WRITER_DATABASE_URL');
 signHash('startup');
 const source=new DataSource({type:'postgres',url:process.env.OUTBOX_DATABASE_URL,logging:false});
 const destination=new DataSource({type:'postgres',url:process.env.AUDIT_WRITER_DATABASE_URL,logging:false});
 await source.initialize();await destination.initialize();
 let stop=false;process.on('SIGTERM',()=>{stop=true;});process.on('SIGINT',()=>{stop=true;});
 do{
  try {const count=await relayBatch(source,destination);if(process.argv.includes('--once')){console.log('Eventos entregados:',count);break;}}
  catch(e){console.error('Transferencia pendiente; se reintentará:',e instanceof Error?e.message:'error');if(process.argv.includes('--once'))throw e;}
  await new Promise(r=>setTimeout(r,5000));
 }while(!stop);
 await source.destroy();await destination.destroy();
}
if(require.main===module)main().catch(e=>{console.error(e.message);process.exitCode=1;});
