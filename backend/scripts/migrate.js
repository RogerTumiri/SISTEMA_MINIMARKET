require('dotenv').config();
const { Client } = require('pg');
const fs = require('fs');
const path = require('path');
const {EMPTY_MARKER,installationSql}=require('./installation-schema.cjs');
async function main() {
  const audit = process.argv.includes('--audit');
  const url = audit ? process.env.AUDIT_ADMIN_DATABASE_URL : process.env.DATABASE_ADMIN_URL;
  const c = new Client(url ? {connectionString:url} : {
    host:process.env.DB_HOST||'localhost', port:Number(process.env.DB_PORT||5432),
    user:process.env.DB_USER, password:process.env.DB_PASSWORD, database:process.env.DB_NAME||'minimarket_db'
  });
  if (audit && !url) throw new Error('Se requiere AUDIT_ADMIN_DATABASE_URL');
  await c.connect();
  try {
    await c.query('BEGIN');
    await c.query('SELECT pg_advisory_xact_lock(781311)');
    await c.query('CREATE TABLE IF NOT EXISTS schema_migrations(nombre text PRIMARY KEY, aplicada_en timestamptz NOT NULL DEFAULT now())');
    const empty=!audit&&(await c.query('SELECT 1 FROM schema_migrations WHERE nombre=$1',[EMPTY_MARKER])).rowCount>0;
    const dir = path.join(__dirname,'../src/database',audit?'audit-migrations':'migrations');
    const files = fs.readdirSync(dir).filter(f=>f.endsWith('.sql') && (audit || !f.startsWith('001_'))).sort();
    for (const file of files) {
      const exists = await c.query('SELECT 1 FROM schema_migrations WHERE nombre=$1',[file]);
      if (exists.rowCount) continue;
      await c.query(installationSql(file,fs.readFileSync(path.join(dir,file),'utf8'),empty));
      await c.query('INSERT INTO schema_migrations(nombre) VALUES($1)',[file]);
      console.log('Aplicada: '+file);
    }
    await c.query('COMMIT');
  } catch(e) { await c.query('ROLLBACK'); throw e; }
  finally { await c.end(); }
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
