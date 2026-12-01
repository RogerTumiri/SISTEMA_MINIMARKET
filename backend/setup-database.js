// New deployments start empty; existing organizations and credentials are preserved.
require('dotenv').config({quiet:true});
const {Client}=require('pg');
const fs=require('fs'),path=require('path');
const {randomBytes}=require('crypto');
const {spawnSync}=require('child_process');
const {EMPTY_MARKER,installationSql}=require('./scripts/installation-schema.cjs');
async function setup({codeFile=path.join(__dirname,'../.runtime/setup-code.txt')}={}){
 const url=process.env.DATABASE_ADMIN_URL;
 if(!url)throw Error('Configure DATABASE_ADMIN_URL con la conexión de migración.');
 const db=new Client({connectionString:url});await db.connect();
 try{
  if(!(await db.query("SELECT to_regclass('public.roles') AS name")).rows[0].name){
   await db.query('BEGIN');
   try{
    await db.query(installationSql('001_initial_schema.sql',fs.readFileSync(path.join(__dirname,'src/database/migrations/001_initial_schema.sql'),'utf8'),true));
    await db.query('CREATE TABLE schema_migrations(nombre text PRIMARY KEY,aplicada_en timestamptz NOT NULL DEFAULT now())');
    await db.query('INSERT INTO schema_migrations(nombre) VALUES($1)',[EMPTY_MARKER]);
    await db.query('COMMIT');
   }catch(e){await db.query('ROLLBACK');throw e;}
  }
  const result=spawnSync(process.execPath,[path.join(__dirname,'scripts/migrate.js')],{stdio:'inherit',env:process.env,windowsHide:true});
  if(result.status!==0)throw Error('No se completaron las migraciones');
  const pending=(await db.query('SELECT installation_is_pending() AS pendiente')).rows[0].pendiente;
  if(!pending){console.log('Negocio existente conservado. Administra sus datos desde Configuración.');return;}
  const file=codeFile;fs.mkdirSync(path.dirname(file),{recursive:true});
  if(!fs.existsSync(file))fs.writeFileSync(file,randomBytes(32).toString('hex'),{flag:'wx',mode:0o600});
  console.log('Instalación vacía preparada. Abre PredictStock para registrar tu negocio.');
  console.log('El código de instalación está en: '+file);
 }finally{await db.end();}
}
module.exports={setup};
if(require.main===module)setup().catch(e=>{console.error(e.code||e.message);process.exitCode=1;});
