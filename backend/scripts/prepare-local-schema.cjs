// Local launcher only. Back up before applying pending migrations, never in requests.
require('dotenv').config({quiet:true});
const fs=require('node:fs');
const path=require('node:path');
const {spawnSync}=require('node:child_process');
const {Client}=require('pg');
async function main(){
 let pending=false;
 for(const [url,folder] of [[process.env.DATABASE_ADMIN_URL,'migrations'],[process.env.AUDIT_ADMIN_DATABASE_URL,'audit-migrations']]){
  if(!url)throw new Error('Falta la conexión administrativa local para verificar migraciones.');
  const db=new Client({connectionString:url});await db.connect();
  try{
   const present=(await db.query("SELECT to_regclass('public.schema_migrations') AS name")).rows[0].name;
   if(!present)throw new Error('Complete db:setup antes de iniciar el sistema.');
   const applied=new Set((await db.query('SELECT nombre FROM schema_migrations')).rows.map(r=>r.nombre));
   const files=fs.readdirSync(path.join(__dirname,'../src/database',folder)).filter(f=>f.endsWith('.sql')&&(folder!=='migrations'||!f.startsWith('001_')));
   const missing=files.filter(f=>!applied.has(f));
   if(missing.length){pending=true;console.log('Actualizaciones pendientes: '+missing.join(', '));}
  }finally{await db.end();}
 }
 if(!pending){console.log('Base de datos actualizada.');return;}
 if(process.argv.includes('--check-only'))throw new Error('Hay migraciones pendientes. Actualice con respaldo.');
 for(const args of [['scripts/backup-before-changes.cjs'],['scripts/migrate.js'],['scripts/migrate.js','--audit']]){
  const result=spawnSync(process.execPath,args,{cwd:path.resolve(__dirname,'..'),stdio:'inherit',windowsHide:true});
  if(result.status!==0)throw new Error('No se completó la actualización local. Revise el mensaje anterior.');
 }
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
