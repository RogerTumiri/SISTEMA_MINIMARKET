const path=require('path'),fs=require('fs');
const root=path.resolve(__dirname,'..'),backend=path.join(root,'minimarket-system/backend');
require(path.join(backend,'node_modules/dotenv')).config({path:path.join(backend,'.env')});
const {Client}=require(path.join(backend,'node_modules/pg'));
(async()=>{
 const schema={};let physical=0;
 for(const [key,db] of [['DATABASE_ADMIN_URL','core'],['AUDIT_ADMIN_DATABASE_URL','audit']]){
  const c=new Client({connectionString:process.env[key]});await c.connect();
  try{
   const tables=(await c.query("SELECT c.oid,c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relkind='r' ORDER BY c.relname")).rows;
   physical+=tables.length;
   for(const table of tables){
    if(schema[table.relname]){schema[table.relname].db+=' / '+db;continue;}
    const columns=(await c.query('SELECT attnum,attname,format_type(atttypid,atttypmod) AS type,attnotnull FROM pg_attribute WHERE attrelid=$1 AND attnum>0 AND NOT attisdropped ORDER BY attnum',[table.oid])).rows;
    const constraints=(await c.query("SELECT contype,conkey,confkey,confrelid,confrelid::regclass::text AS target FROM pg_constraint WHERE conrelid=$1 AND contype IN ('p','f')",[table.oid])).rows;
    const bynum=Object.fromEntries(columns.map(x=>[x.attnum,x]));
    const item={cols:Object.fromEntries(columns.map(x=>[x.attname,x.type.replace('character varying','varchar').replace('timestamp with time zone','timestamptz')])),pk:[],fk:[],db};
    for(const constraint of constraints){
     if(constraint.contype==='p')item.pk=constraint.conkey.map(n=>bynum[n].attname);
     else{
      const target=(await c.query('SELECT attnum,attname FROM pg_attribute WHERE attrelid=$1 AND attnum=ANY($2)',[constraint.confrelid,constraint.confkey])).rows;
      const names=Object.fromEntries(target.map(x=>[x.attnum,x.attname]));
      item.fk.push([constraint.conkey.map(n=>bynum[n].attname),constraint.target,constraint.confkey.map(n=>names[n]),constraint.conkey.some(n=>!bynum[n].attnotnull)]);
     }
    }
    schema[table.relname]=item;
   }
  }finally{await c.end();}
 }
 fs.writeFileSync(path.join(root,'tmp_guia_imagenes/schema_live.json'),JSON.stringify(schema,null,2));
 console.log(`${physical} tablas físicas; ${Object.keys(schema).length} definiciones; schema_migrations existe en ambas bases`);
})().catch(e=>{console.error('No se pudo leer el catálogo:',e.code||e.name);process.exit(1)});
