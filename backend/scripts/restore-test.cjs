// Prueba de restauración real: restaura el último respaldo de cada base en una
// base temporal, compara el número de filas de cada tabla con la base original
// y borra la base temporal (salvo --keep). No toca las bases en uso.
// Uso: node scripts/restore-test.cjs [--keep]
require('dotenv').config();
const {spawnSync}=require('node:child_process');
const fs=require('node:fs');const path=require('node:path');
const {Client}=require('pg');
const dir=path.resolve(__dirname,'../../backups');
const bin=process.env.PG_BIN||'C:/Program Files/PostgreSQL/18/bin';
const keep=process.argv.includes('--keep');

function latest(kind){
 const files=fs.existsSync(dir)?fs.readdirSync(dir).filter(f=>f.startsWith(kind+'-')&&f.endsWith('.dump')).sort():[];
 if(!files.length)throw new Error('No hay respaldo de '+kind+' en '+dir+'. Ejecuta scripts/backup-before-changes.cjs');
 return path.join(dir,files[files.length-1]);
}
async function counts(url){
 const c=new Client({connectionString:url});await c.connect();
 try{
  const tables=(await c.query("SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY 1")).rows.map(r=>r.tablename);
  const out={};for(const t of tables)out[t]=Number((await c.query(`SELECT count(*) FROM "${t}"`)).rows[0].count);
  return out;
 }finally{await c.end();}
}
async function admin(url,sql){const u=new URL(url);u.pathname='/postgres';const c=new Client({connectionString:u.toString()});await c.connect();try{await c.query(sql);}finally{await c.end();}}

(async()=>{
 let failed=false;
 for(const [kind,value] of [['comercial',process.env.DATABASE_ADMIN_URL],['auditoria',process.env.AUDIT_ADMIN_DATABASE_URL]]){
  if(!value)throw new Error('Falta conexión administrativa para '+kind);
  const file=latest(kind);const source=new URL(value);
  const temp=decodeURIComponent(source.pathname.slice(1))+'_restore_test_'+Date.now();
  const target=new URL(value);target.pathname='/'+temp;
  await admin(value,`CREATE DATABASE "${temp}"`);
  try{
   const env={...process.env,PGHOST:source.hostname,PGPORT:source.port||'5432',PGUSER:decodeURIComponent(source.username),PGPASSWORD:decodeURIComponent(source.password),PGDATABASE:temp};
   // pg_dump 17+ escribe "SET transaction_timeout", que un servidor 16 no reconoce:
   // se genera el SQL, se omite solo esa línea y se aplica con psql en una transacción.
   const sql=spawnSync(path.join(bin,'pg_restore.exe'),['--file','-',file],{encoding:'utf8',windowsHide:true,maxBuffer:1<<30});
   if(sql.status!==0)throw new Error('Respaldo no legible: '+kind);
   const script=sql.stdout.replace(/^SET transaction_timeout = 0;\r?$/m,'');
   const r=spawnSync(path.join(bin,'psql.exe'),['--quiet','--no-psqlrc','--single-transaction','--set','ON_ERROR_STOP=1'],{env,input:script,encoding:'utf8',windowsHide:true,maxBuffer:1<<30});
   if(r.status!==0)throw new Error('Restauración falló para '+kind+': '+(r.stderr||'').split('\n').filter(Boolean).slice(-3).join(' | '));
   const [orig,copy]=await Promise.all([counts(value),counts(target.toString())]);
   // La base original puede haber recibido filas después del respaldo (p. ej. audit_outbox).
   const diff=Object.keys(orig).filter(t=>copy[t]===undefined||copy[t]>orig[t]);
   const changed=Object.keys(orig).filter(t=>copy[t]!==undefined&&copy[t]<orig[t]).map(t=>t+'('+copy[t]+'/'+orig[t]+')');
   console.log(JSON.stringify({base:kind,respaldo:path.basename(file),base_temporal:temp,tablas:Object.keys(copy).length,
     filas:Object.values(copy).reduce((a,b)=>a+b,0),faltan_tablas_o_sobran_filas:diff,filas_nuevas_desde_respaldo:changed,
     restaurado:diff.length===0}));
   if(diff.length)failed=true;
  }finally{
   if(!keep)await admin(value,`DROP DATABASE IF EXISTS "${temp}" WITH (FORCE)`);
   else console.log('Base temporal conservada: '+temp);
  }
 }
 if(failed)process.exitCode=1;
})().catch(e=>{console.error('Restauración NO VERIFICADA: '+e.message);process.exitCode=1;});
