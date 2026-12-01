import 'reflect-metadata';
import 'dotenv/config';
import {DataSource} from 'typeorm';
import {hashPassword} from '../src/shared/security/password';
async function main(){
 const {AUDITOR_USERNAME:username,AUDITOR_EMAIL:email,AUDITOR_PASSWORD:password}=process.env;
 let company=process.env.AUDITOR_EMPRESA_ID,branch=process.env.AUDITOR_SUCURSAL_ID;
 if(!username||!email||!password||password.length<12)throw new Error('Configure AUDITOR_USERNAME, AUDITOR_EMAIL y AUDITOR_PASSWORD (12+ caracteres). No pase contraseñas en argumentos.');
 if(!process.env.DATABASE_ADMIN_URL)throw new Error('Use DATABASE_ADMIN_URL para el aprovisionamiento controlado');
 const DatabaseConnection=new DataSource({type:'postgres',url:process.env.DATABASE_ADMIN_URL,logging:false});
 await DatabaseConnection.initialize();
 try{
  await DatabaseConnection.transaction(async m=>{
   await m.query('SELECT pg_advisory_xact_lock(781330)');
   if(!company){
    const companies=await m.query('SELECT id FROM empresas');
    if(companies.length!==1)throw new Error('Complete el asistente web primero. Si existe más de un negocio, indique AUDITOR_EMPRESA_ID explícitamente.');
    company=companies[0].id;
   }
   if(!branch){
    const rows=await m.query('SELECT id FROM sucursales WHERE empresa_id=$1 AND activa ORDER BY created_at,id LIMIT 1',[company]);
    if(!rows.length)throw new Error('El negocio necesita una sucursal activa antes de crear el auditor.');
    branch=rows[0].id;
   }
   const target=await m.query('SELECT id FROM sucursales WHERE empresa_id=$1 AND id=$2 AND activa',[company,branch]);
   if(!target.length)throw new Error('La sucursal del auditor no pertenece al negocio o está desactivada.');
   const existing=await m.query('SELECT u.empresa_id,r.nombre AS rol FROM usuarios u JOIN roles r ON r.id=u.rol_id WHERE username=$1',[username]);
   if(existing.length){
    if(existing[0].empresa_id!==company||existing[0].rol!=='AUDITOR_GENERAL')throw new Error('El usuario ya existe con otro negocio o rol. No se modificó.');
    console.log('Auditor existente conservado, incluida su contraseña y MFA.');return;
   }
   await m.query("SELECT set_config('app.empresa_id',$1,true),set_config('app.sucursal_id',$2,true)",[company,branch]);
   await m.query("INSERT INTO usuarios(rol_id,nombre_completo,email,username,password_hash) SELECT id,'Auditor general',$1,$2,$3 FROM roles WHERE nombre='AUDITOR_GENERAL'",[email,username,await hashPassword(password)]);
   console.log('Auditor provisionado. Debe vincular TOTP en su primer acceso.');
  });
 }finally{await DatabaseConnection.destroy();}
}
main().catch(e=>{console.error(e.code||e.message);process.exitCode=1;});
