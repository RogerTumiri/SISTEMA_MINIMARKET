require('dotenv').config();
require('ts-node/register');
const {hashPassword}=require('./src/shared/security/password');
const {Client}=require('pg');
const fs=require('fs');
const path=require('path');
const {spawnSync}=require('child_process');
async function setup(){
 const url=process.env.DATABASE_ADMIN_URL;
 if(!url)throw new Error('Configure DATABASE_ADMIN_URL con la conexión de migración. No use la cuenta de ejecución.');
 const c=new Client({connectionString:url});await c.connect();
 try{
  const {rows}=await c.query("SELECT to_regclass('public.roles') AS table_name");
  if(!rows[0].table_name){
   await c.query('BEGIN');
   try{await c.query(fs.readFileSync(path.join(__dirname,'src/database/migrations/001_initial_schema.sql'),'utf8'));await c.query('COMMIT');}
   catch(e){await c.query('ROLLBACK');throw e;}
  }
  const result=spawnSync(process.execPath,[path.join(__dirname,'scripts/migrate.js')],{stdio:'inherit',env:process.env});
  if(result.status!==0)throw new Error('No se pudieron aplicar las migraciones');
  const existing=await c.query("SELECT u.id FROM usuarios u JOIN roles r ON r.id=u.rol_id WHERE r.nombre='ADMINISTRADOR' LIMIT 1");
  if(existing.rowCount){console.log('Administrador existente conservado; no se cambia su contraseña ni bloqueo.');return;}
  const password=process.env.ADMIN_INITIAL_PASSWORD,email=process.env.ADMIN_INITIAL_EMAIL;
  if(!password||password.length<12||!email)throw new Error('Configure ADMIN_INITIAL_PASSWORD (12+ caracteres) y ADMIN_INITIAL_EMAIL para el primer administrador.');
  await c.query("INSERT INTO usuarios(rol_id,nombre_completo,email,username,password_hash,empresa_id,sucursal_id) SELECT id,'Administrador del Sistema',$1,$2,$3,'00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002' FROM roles WHERE nombre='ADMINISTRADOR'",
   [email,process.env.ADMIN_INITIAL_USERNAME||'admin',await hashPassword(password)]);
  console.log('Administrador creado. Vincule su autenticador al ingresar.');
 }finally{await c.end();}
}
setup().catch(e=>{console.error(e.code||e.message);process.exitCode=1;});
