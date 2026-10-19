import 'dotenv/config';
import {resolve} from 'path';
import {auditReader} from '../src/modules/auditoria/audit-reader';
import {exportArchive,verifyArchive} from '../src/modules/auditoria/archive';
async function main(){
 const [from,to,file]=process.argv.slice(2);
 if(from==='--verify'&&to){if(!await verifyArchive(resolve(to)))throw new Error('Archivo o firma alterados');console.log('Archivo y firma verificados');return;}
 if(!from||!to||!file)throw new Error('Uso: npm run audit:archive -- DESDE_ISO HASTA_ISO ARCHIVO.jsonl | --verify ARCHIVO.jsonl');
 const db=await auditReader();
 try{const result=await exportArchive(db,from,to,resolve(file));console.log('Archivo firmado creado: '+result.eventos+' eventos. No se eliminaron registros.');}
 finally{await db.destroy();}
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
