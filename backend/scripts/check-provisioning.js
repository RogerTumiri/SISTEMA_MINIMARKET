// Destructive only to randomly named test databases; use a disposable PostgreSQL server.
const {Client}=require('pg');
const {randomBytes}=require('crypto');
const {spawn,spawnSync}=require('child_process');
const {createServer}=require('net');
const assert=require('assert/strict');
async function main(){
 const root=process.env.TEST_POSTGRES_URL;
 if(!root)throw new Error('TEST_POSTGRES_URL debe apuntar a un PostgreSQL de pruebas desechable');
 const owner=new Client({connectionString:root});await owner.connect();
 const suffix=Date.now(),core='mm_setup_core_'+suffix,audit='mm_setup_audit_'+suffix;
 const databases=[],newRoles=[];let api;
 const names=['minimarket_app','minimarket_auth','minimarket_outbox','minimarket_audit_append','minimarket_audit_read'];
 const url=(database,username,password)=>{const v=new URL(root);v.pathname='/'+database;if(username){v.username=username;v.password=password;}return v.toString();};
 const env={...process.env,DATABASE_ADMIN_URL:url(core),AUDIT_ADMIN_DATABASE_URL:url(audit),ADMIN_INITIAL_EMAIL:'setup@test.invalid',ADMIN_INITIAL_USERNAME:'setup-admin',ADMIN_INITIAL_PASSWORD:randomBytes(20).toString('hex')};
 for(const name of ['DB_RUNTIME_PASSWORD','DB_IDENTITY_PASSWORD','OUTBOX_PASSWORD','AUDIT_WRITER_PASSWORD','AUDIT_READER_PASSWORD','JWT_SECRET','MFA_ENCRYPTION_KEY','AUDIT_HMAC_KEY','IA_SERVICE_KEY'])env[name]=randomBytes(32).toString('hex');
 try{
  for(const name of names){if(!(await owner.query('SELECT 1 FROM pg_roles WHERE rolname=$1',[name])).rowCount)newRoles.push(name);else throw new Error('Use un servidor desechable sin los roles de instalación');}
  for(const name of [core,audit]){await owner.query('CREATE DATABASE '+name);databases.push(name);}
  const setup=()=>{const r=spawnSync(process.execPath,['scripts/setup-all.js'],{env,encoding:'utf8'});assert.equal(r.status,0,r.stderr+r.stdout);};
  setup();
  const c=new Client({connectionString:url(core)});await c.connect();
  let original;
  try{original=(await c.query('SELECT password_hash FROM usuarios WHERE username=$1',['setup-admin'])).rows[0].password_hash;}finally{await c.end();}
  env.ADMIN_INITIAL_PASSWORD=randomBytes(20).toString('hex');setup();
  const check=new Client({connectionString:url(core)});await check.connect();
  try{assert.equal((await check.query('SELECT password_hash FROM usuarios WHERE username=$1',['setup-admin'])).rows[0].password_hash,original);}finally{await check.end();}
  console.log('PASS: setup completo e idempotente; contraseña existente conservada');
  const listener=createServer();await new Promise(r=>listener.listen(0,'127.0.0.1',r));
  const port=listener.address().port;await new Promise(r=>listener.close(r));
  const connection=new URL(root);
  Object.assign(env,{NODE_ENV:'production',PORT:String(port),DB_HOST:connection.hostname,DB_PORT:connection.port,DB_NAME:core,DB_USER:'minimarket_app',DB_PASSWORD:env.DB_RUNTIME_PASSWORD,
   IDENTITY_DATABASE_URL:url(core,'minimarket_auth',env.DB_IDENTITY_PASSWORD),AUDIT_READER_DATABASE_URL:url(audit,'minimarket_audit_read',env.AUDIT_READER_PASSWORD),REDIS_URL:'redis://127.0.0.1:1'});
  let output='';api=spawn(process.execPath,['scripts/start.js'],{env,stdio:['ignore','pipe','pipe']});
  api.stdout.on('data',d=>{output=(output+d).slice(-10000);});api.stderr.on('data',d=>{output=(output+d).slice(-10000);});
  let ready=false;
  for(let i=0;i<60;i++){
   if(api.exitCode!==null)throw new Error('API terminó al iniciar: '+output);
   try{ready=(await fetch('http://127.0.0.1:'+port+'/health')).ok;if(ready)break;}catch{}
   await new Promise(r=>setTimeout(r,250));
  }
  assert.ok(ready,output);
  const denied=await fetch('http://127.0.0.1:'+port+'/api/v1/productos');assert.equal(denied.status,401);
  console.log('PASS: API compilada arranca con cuentas limitadas, sin Redis, y protege rutas');
 }finally{
  if(api&&api.exitCode===null){api.kill();await new Promise(r=>api.once('exit',r));}
  for(const name of databases.reverse())await owner.query('DROP DATABASE '+name+' WITH (FORCE)');
  for(const name of newRoles)await owner.query('DROP ROLE IF EXISTS '+name);
  await owner.end();
 }
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
