require('dotenv').config();
const {Client}=require('pg');
const literal=value=>"'"+value.replace(/'/g,"''")+"'";
async function provision(url,entries){
 if(!url)throw new Error('Configure las conexiones administrativas de ambas bases');
 const c=new Client({connectionString:url});await c.connect();
 try{
  for(const [name,group,variable] of entries){
   const password=process.env[variable];
   if(!password||password.length<20)throw new Error(variable+' requiere al menos 20 caracteres aleatorios');
   const found=await c.query('SELECT 1 FROM pg_roles WHERE rolname=$1',[name]);
   if(!found.rowCount)await c.query('CREATE USER '+name+' PASSWORD '+literal(password)+' NOSUPERUSER NOBYPASSRLS');
   else if(process.argv.includes('--rotate'))await c.query('ALTER USER '+name+' PASSWORD '+literal(password));
   await c.query('ALTER ROLE '+name+' NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOREPLICATION');
   await c.query('GRANT '+group+' TO '+name);
   console.log('Rol disponible: '+name);
  }
 }finally{await c.end();}
}
async function main(){
 await provision(process.env.DATABASE_ADMIN_URL,[
  ['minimarket_app','minimarket_runtime','DB_RUNTIME_PASSWORD'],
  ['minimarket_auth','minimarket_identity','DB_IDENTITY_PASSWORD'],
  ['minimarket_outbox','minimarket_relay','OUTBOX_PASSWORD'],
 ]);
 await provision(process.env.AUDIT_ADMIN_DATABASE_URL,[
  ['minimarket_audit_append','minimarket_audit_writer','AUDIT_WRITER_PASSWORD'],
  ['minimarket_audit_read','minimarket_audit_reader','AUDIT_READER_PASSWORD'],
 ]);
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
