import 'dotenv/config';
import {writeFile,readFile} from 'fs/promises';
import {resolve} from 'path';
import {auditReader,verifyChain} from '../src/modules/auditoria/audit-reader';
import {canonical,signHash,eventHash,validSignature} from '../src/modules/auditoria/chain';
async function main(){
 const db=await auditReader();
 try{
  const result=await verifyChain(db);
  if(!result.valida)throw new Error('No se puede anclar una cadena alterada');
  if(process.argv[2]==='--verify'){
   if(!process.argv[3])throw new Error('Indique el archivo de ancla externa');
   const {firma,...saved}=JSON.parse(await readFile(resolve(process.argv[3]),'utf8'));
   if(!validSignature(eventHash(0,'0'.repeat(64),canonical(saved)),String(firma)))throw new Error('Firma del ancla inválida');
   if(!/^\d+$/.test(String(saved.secuencia)))throw new Error('Secuencia de ancla inválida');
   const [row]=await db.query('SELECT hash FROM audit_events WHERE secuencia=$1',[saved.secuencia]);
   const expected=String(saved.secuencia)==='0'?'0'.repeat(64):row?.hash;
   if(BigInt(result.secuencia!)<BigInt(saved.secuencia)||expected!==saved.hash)throw new Error('La cadena no coincide con el ancla: posible truncamiento o sustitución');
   console.log('Cadena íntegra y coincidente con el ancla externa');return;
  }
  const anchor={fecha:new Date().toISOString(),secuencia:result.secuencia,hash:result.hash};
  const body=canonical(anchor);
  const file=resolve(process.argv[2]||('audit-anchor-'+new Date().toISOString().replace(/[:.]/g,'-')+'.json'));
  await writeFile(file,JSON.stringify({...anchor,firma:signHash(eventHash(0,'0'.repeat(64),body))},null,2),{flag:'wx'});
  console.log('Ancla guardada: '+file+'. Publíquela en su almacenamiento externo confiable.');
 }finally{await db.destroy();}
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
