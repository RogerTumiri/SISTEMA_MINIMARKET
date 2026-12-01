// Evidencia de solo lectura; no incluye conexiones, credenciales ni usuarios.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {Client}=require('pg');require('dotenv').config({quiet:true});
const root=path.resolve(__dirname,'../..'),dir=path.join(root,'docs/evidencias');
async function main(){
 const db=new Client({connectionString:process.env.DATABASE_ADMIN_URL});await db.connect();
 try{
  const b=(await db.query("SELECT id,sha256,importado_en,reporte FROM importaciones_historicas WHERE origen='JUMBO' ORDER BY importado_en LIMIT 1")).rows[0];
  assert.ok(b,'Falta importación');
  const q=async(sql,args=[]) => (await db.query(sql,args)).rows;
  const estados=await q('SELECT estado,count(*)::int filas,sum(cantidad) unidades,sum(importe) importe,count(*) FILTER(WHERE costo_total IS NULL)::int sin_costo FROM ventas_historicas WHERE lote_id=$1 GROUP BY estado ORDER BY estado',[b.id]);
  assert.equal(estados.reduce((s,r)=>s+r.filas,0),24857);
  const cobertura=(await q('SELECT min(fecha)::text desde,max(fecha)::text hasta,count(DISTINCT fecha)::int dias_observados,max(fecha)-min(fecha)+1-count(DISTINCT fecha)::int dias_sin_registros FROM ventas_historicas WHERE lote_id=$1',[b.id]))[0];
  const razones=await q('SELECT motivo,count(*)::int filas FROM ventas_historicas h CROSS JOIN LATERAL jsonb_array_elements_text(h.validacion) motivo WHERE lote_id=$1 GROUP BY motivo ORDER BY count(*) DESC',[b.id]);
  const catalogo=(await q(`SELECT count(DISTINCT h.codigo)::int codigos_fuente,
    count(DISTINCT p.id)::int productos_asociados,
    count(DISTINCT h.codigo) FILTER(WHERE p.id IS NULL)::int codigos_sin_producto
    FROM ventas_historicas h LEFT JOIN productos p ON p.codigo_barras=h.codigo AND p.empresa_id=h.empresa_id AND p.sucursal_id=h.sucursal_id WHERE h.lote_id=$1`,[b.id]))[0];
  assert.equal(catalogo.productos_asociados,812);assert.equal(catalogo.codigos_sin_producto,165);
  const sourceCodes=await q('SELECT DISTINCT codigo FROM ventas_historicas WHERE lote_id=$1',[b.id]);
  const products=await q('SELECT id,codigo_barras,nombre,stock_actual,stock_requiere_conteo,precio_compra,precio_venta,precio_referencia_fecha::text,unidad_medida_id,stock_minimo FROM productos WHERE codigo_barras=ANY($1::text[]) ORDER BY codigo_barras',[sourceCodes.map(r=>r.codigo)]);
  assert.ok(products.every(p=>p.stock_requiere_conteo&&Number(p.stock_actual)===0&&p.stock_minimo===null&&p.unidad_medida_id===null));
  const unchanged=await q('SELECT id,stock_actual FROM productos WHERE NOT stock_requiere_conteo ORDER BY id');
  const baseline=path.join(dir,'stock-antes-jumbo.json');
  const original=JSON.parse(fs.readFileSync(baseline,'utf8'));
  for(const p of original)assert.equal(unchanged.find(x=>x.id===p.id)?.stock_actual,p.stock_actual);
  const demo=await q('SELECT venta_id::text FROM datos_demo_retirados ORDER BY venta_id');
  assert.equal(demo.length,454);
  const forecast=(await q("SELECT count(*)::int total FROM predicciones_ia WHERE valido_hasta>(now() AT TIME ZONE 'America/La_Paz')::date AND coalesce((evaluacion->'origen'->>'ventas_simuladas')::int,0)>0"))[0];
  assert.equal(forecast.total,0);
  const pending=await q("SELECT fila,codigo,descripcion,fecha::text,cantidad,precio_unitario,importe,costo_unitario,costo_total,estado,validacion FROM ventas_historicas WHERE lote_id=$1 AND estado<>'VALIDA' ORDER BY codigo,fila",[b.id]);
  const evidence={fecha_verificacion:new Date().toISOString(),lote:b.id,sha256:b.sha256,importado_en:b.importado_en,
    estados,cobertura,catalogo,razones,verificaciones:{...b.reporte.verificaciones,stock_original_comparado:original.length,productos_nuevos_sin_stock_inventado:products.length,predicciones_simuladas_vigentes:forecast.total},
    respaldo:b.reporte.respaldos,top_productos:b.reporte.por_producto.slice(0,10)};
  fs.mkdirSync(dir,{recursive:true});
  for(const [name,value] of Object.entries({'conciliacion-jumbo':evidence,'productos-jumbo':products,'revision-filas-jumbo':pending,'revision-identidades-jumbo':b.reporte.conflictos,'demo-retirado':{ventas:demo,relaciones:JSON.parse(fs.readFileSync(path.join(root,'tmp/jumbo/catalogo-apply.json'))).relaciones_demo_conservadas_y_excluidas}}))
   fs.writeFileSync(path.join(dir,name+'.json'),JSON.stringify(value,null,2));
  for(const name of ['pronosticos.json','verificacion.json','idempotencia.json','pruebas-backend.txt','pruebas-ia.txt'])fs.copyFileSync(path.join(root,'tmp/jumbo',name),path.join(dir,name));
  console.log(JSON.stringify(evidence,null,2));
 }finally{await db.end();}
}
main().catch(e=>{console.error(e.code||e.message);process.exitCode=1});
