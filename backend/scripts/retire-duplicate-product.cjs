require('dotenv').config();
const{Client}=require('pg');const{randomUUID}=require('crypto');
(async()=>{
 const [keep,remove,confirmation]=process.argv.slice(2);
 if(!keep||!remove||confirmation!=='--execute')throw new Error('Uso: node scripts/retire-duplicate-product.cjs ID_ANTERIOR ID_RECIENTE --execute. Requiere respaldo previo.');
 const c=new Client({connectionString:process.env.DATABASE_ADMIN_URL});await c.connect();
 try{await c.query('BEGIN');
  const {rows}=await c.query('SELECT *,normalize_product_name(nombre) AS normalized FROM productos WHERE id=ANY($1::uuid[]) ORDER BY id FOR UPDATE',[[keep,remove]]);
  const older=rows.find(r=>r.id===keep),newer=rows.find(r=>r.id===remove);
  if(!older||!newer||older.deleted_at||newer.deleted_at||older.empresa_id!==newer.empresa_id||older.normalized!==newer.normalized||new Date(older.created_at)>=new Date(newer.created_at))throw new Error('Los registros no corresponden a un duplicado más reciente activo; no se cambió nada.');
  await c.query("SELECT set_config('app.empresa_id',$1,true),set_config('app.sucursal_id',$2,true),set_config('app.solicitud_id',$3,true)",[newer.empresa_id,newer.sucursal_id,randomUUID()]);
  await c.query('UPDATE productos SET activo=false,deleted_at=clock_timestamp(),updated_at=clock_timestamp() WHERE id=$1',[remove]);
  await c.query('COMMIT');
  console.log(JSON.stringify({conservado:{id:older.id,nombre:older.nombre,codigo:older.codigo_barras,stock:older.stock_actual},retirado:{id:newer.id,codigo:newer.codigo_barras},historialConservado:true,fusion:false}));
 }catch(e){await c.query('ROLLBACK');throw e;}finally{await c.end();}
})().catch(e=>{console.error(e.code||e.message);process.exitCode=1;});
