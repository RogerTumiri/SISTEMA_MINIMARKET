import 'reflect-metadata';
import 'dotenv/config';
import {DataSource} from 'typeorm';
import {hashPassword} from '../src/shared/security/password';
async function main(){
 const {AUDITOR_USERNAME:username,AUDITOR_EMAIL:email,AUDITOR_PASSWORD:password,AUDITOR_EMPRESA_ID:company,AUDITOR_SUCURSAL_ID:branch}=process.env;
 if(!username||!email||!password||password.length<12||!company||!branch)throw new Error('Configure AUDITOR_USERNAME, AUDITOR_EMAIL, AUDITOR_PASSWORD (12+ caracteres), AUDITOR_EMPRESA_ID y AUDITOR_SUCURSAL_ID. No pase contraseñas en argumentos.');
 if(!process.env.DATABASE_ADMIN_URL)throw new Error('Use DATABASE_ADMIN_URL para el aprovisionamiento controlado');
 const DatabaseConnection=new DataSource({type:'postgres',url:process.env.DATABASE_ADMIN_URL,logging:false});
 await DatabaseConnection.initialize();
 try{
  await DatabaseConnection.transaction(async m=>{
   await m.query("SELECT set_config('app.empresa_id',$1,true),set_config('app.sucursal_id',$2,true)",[company,branch]);
   await m.query("INSERT INTO usuarios(rol_id,nombre_completo,email,username,password_hash) SELECT id,'Auditor general',$1,$2,$3 FROM roles WHERE nombre='AUDITOR_GENERAL'",[email,username,await hashPassword(password)]);
  });
  console.log('Auditor provisionado. Debe vincular TOTP en su primer acceso.');
 }finally{await DatabaseConnection.destroy();}
}
main().catch(e=>{console.error(e.code||e.message);process.exitCode=1;});
