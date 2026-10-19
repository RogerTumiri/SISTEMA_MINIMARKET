require('dotenv').config();
const {Client}=require('pg');
const fs=require('fs');const path=require('path');
const normalize=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').trim().replace(/\s+/g,' ').toLowerCase();
(async()=>{
 const db=new Client(process.env.DATABASE_ADMIN_URL?{connectionString:process.env.DATABASE_ADMIN_URL}:{host:process.env.DB_HOST,port:Number(process.env.DB_PORT||5432),user:process.env.DB_USER,password:process.env.DB_PASSWORD,database:process.env.DB_NAME});
 await db.connect();try{
  const {rows}=await db.query(`SELECT p.id,p.nombre,p.empresa_id,p.sucursal_id,p.codigo_barras,p.stock_actual,p.activo,p.deleted_at,count(DISTINCT i.venta_id)::int AS ventas_asociadas FROM productos p LEFT JOIN venta_items i ON i.producto_id=p.id GROUP BY p.id`);
  const grouped=new Map();for(const p of rows){const k=p.empresa_id+'|'+normalize(p.nombre);grouped.set(k,[...(grouped.get(k)||[]),p]);}
  const barcodes=new Map();for(const p of rows){if(!p.codigo_barras)continue;const k=p.empresa_id+'|'+p.codigo_barras;barcodes.set(k,[...(barcodes.get(k)||[]),p]);}
  const report={fecha:new Date().toISOString(),productos:rows.length,nombresDuplicados:[...grouped.values()].filter(g=>g.length>1),codigosDuplicados:[...barcodes.values()].filter(g=>g.length>1),reloj:(await db.query('SELECT now() AS ahora,current_setting(\'TimeZone\') AS zona')).rows[0]};
  const target=path.resolve('../tmp/product-preflight.json');fs.mkdirSync(path.dirname(target),{recursive:true});fs.writeFileSync(target,JSON.stringify(report,null,2));
  console.log(JSON.stringify({productos:rows.length,gruposNombre:report.nombresDuplicados.length,gruposCodigo:report.codigosDuplicados.length,reloj:report.reloj,reporte:target}));
 }finally{await db.end();}
})().catch(e=>{console.error(e.code||e.message);process.exitCode=1;});
