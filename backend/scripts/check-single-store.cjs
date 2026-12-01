require('dotenv').config({quiet:true});
const {Client}=require('pg');const fs=require('fs');const path=require('path');const assert=require('node:assert/strict');
async function main(){
 const c=new Client({connectionString:process.env.DATABASE_ADMIN_URL});await c.connect();
 try{
  await c.query('BEGIN');
  const file='018_single_store.sql';
  const applied=(await c.query('SELECT 1 FROM schema_migrations WHERE nombre=$1',[file])).rowCount;
  if(!applied)await c.query(fs.readFileSync(path.join(__dirname,'../src/database/migrations',file),'utf8'));
  const active=(await c.query('SELECT id,empresa_id FROM sucursales WHERE activa')).rows;
  assert.equal(active.length,1);
  async function rejects(sql,args){await c.query('SAVEPOINT attempt');let rejected=false;try{await c.query(sql,args);}catch(e){rejected=true;assert.ok(['P0001','23505'].includes(e.code),e.message);}await c.query('ROLLBACK TO SAVEPOINT attempt');assert.ok(rejected);}
  await rejects('INSERT INTO sucursales(empresa_id,nombre) VALUES($1,$2)',[active[0].empresa_id,'QA segunda tienda']);
  await rejects('INSERT INTO sucursales(empresa_id,nombre,activa) VALUES($1,$2,false)',[active[0].empresa_id,'QA inactiva']);
  await rejects('UPDATE sucursales SET activa=false WHERE id=$1',[active[0].id]);
  const inactive=(await c.query('SELECT id FROM sucursales WHERE NOT activa LIMIT 1')).rows[0];
  if(inactive)await rejects('UPDATE sucursales SET activa=true WHERE id=$1',[inactive.id]);
  await c.query('UPDATE sucursales SET nombre=nombre WHERE id=$1',[active[0].id]);
  console.log('PASS: segunda tienda e inactiva rechazadas; desactivación y reactivación rechazadas; edición de identidad permitida. Todo revertido.');
 }finally{await c.query('ROLLBACK');await c.end();}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});
