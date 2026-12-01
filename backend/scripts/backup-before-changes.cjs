require('dotenv').config();
const {spawnSync}=require('node:child_process');
const fs=require('node:fs');const path=require('node:path');
const dir=path.resolve(__dirname,'../../backups');fs.mkdirSync(dir,{recursive:true});
const bin=process.env.PG_BIN||'C:/Program Files/PostgreSQL/18/bin';
for(const [kind,value] of [['comercial',process.env.DATABASE_ADMIN_URL],['auditoria',process.env.AUDIT_ADMIN_DATABASE_URL]]){
 if(!value)throw new Error('Falta conexión administrativa para respaldo '+kind);
 const url=new URL(value);const file=path.join(dir,kind+'-'+Date.now()+'.dump');
 const env={...process.env,PGHOST:url.hostname,PGPORT:url.port||'5432',PGUSER:decodeURIComponent(url.username),PGPASSWORD:decodeURIComponent(url.password),PGDATABASE:decodeURIComponent(url.pathname.slice(1))};
 const r=spawnSync(path.join(bin,'pg_dump.exe'),['--format=custom','--compress=3','--file',file],{env,encoding:'utf8',windowsHide:true});
 if(r.status!==0)throw new Error('No se pudo respaldar '+kind+': '+r.status);
 const verify=spawnSync(path.join(bin,'pg_restore.exe'),['--list',file],{encoding:'utf8',windowsHide:true});
 if(verify.status!==0)throw new Error('Respaldo no legible: '+kind);
 console.log(JSON.stringify({base:kind,archivo:file,bytes:fs.statSync(file).size,verificado:true}));
}
