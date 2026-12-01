// Read-only diagnostic: database URLs, local files, and HTTP image delivery.
const path = require('node:path');
const fs = require('node:fs');
require('dotenv').config({path:path.join(__dirname,'../.env'),quiet:true});
const {Client}=require('pg');
async function main(){
  const db=new Client({connectionString:process.env.DATABASE_ADMIN_URL});
  try {
    await db.connect();
    await db.query('BEGIN READ ONLY');
    const {rows}=await db.query('SELECT id,nombre,imagen_url FROM productos WHERE deleted_at IS NULL ORDER BY nombre');
    for(const row of rows){
      const files=[];
      if(row.imagen_url?.startsWith('/uploads/')){
        for(const url of [row.imagen_url,row.imagen_url.replace(/\.webp$/,'-300.webp'),row.imagen_url.replace(/\.webp$/,'-catalog-v2.webp')]){
          const file=path.resolve(__dirname,'..',url.slice(1));
          const item={url,exists:fs.existsSync(file)};
          try {
            const response=await fetch('http://127.0.0.1:8080'+url,{signal:AbortSignal.timeout(5000)});
            item.status=response.status;item.type=response.headers.get('content-type');
            item.bytes=(await response.arrayBuffer()).byteLength;
          }catch{item.http='unavailable';}
          files.push(item);
        }
      }
      console.log(JSON.stringify({...row,files}));
    }
    await db.query('ROLLBACK');
    require('ts-node/register');require('tsconfig-paths/register');
    const {DatabaseConnection}=require('../src/database/data-source');
    const {databaseScope}=require('../src/database/request-scope');
    try{
      await DatabaseConnection.initialize();
      const companies=await db.query('SELECT DISTINCT empresa_id,sucursal_id FROM productos WHERE deleted_at IS NULL');
      for(const scope of companies.rows){
        await DatabaseConnection.transaction(async manager=>{
          await manager.query('SET TRANSACTION READ ONLY');
          await manager.query("SELECT set_config('app.empresa_id',$1,true),set_config('app.sucursal_id',$2,true)",[scope.empresa_id,scope.sucursal_id]);
          const listing=await databaseScope.run(manager,()=>new (require('../src/modules/productos/productos.service').ProductosService)().listar({limit:100}));
          console.log('API_DTO',JSON.stringify(listing.data.map(p=>({nombre:p.nombre,imagen_url:p.imagen_url}))));
        });
      }
    }finally{if(DatabaseConnection.isInitialized)await DatabaseConnection.destroy();}
  }finally{await db.end();}
}
main().catch(()=>{console.error('No se pudo completar el diagnóstico de imágenes. Revisa el servidor y la configuración local.');process.exitCode=1;});
