// Completa identidades inequívocas cuya única incidencia está en el costo.
const fs=require('fs'),path=require('path'),{spawnSync}=require('child_process'),{randomUUID}=require('crypto');
const {Client}=require('pg');require('dotenv').config({quiet:true});
const apply=process.argv.includes('--apply');
if(apply===process.argv.includes('--dry-run'))throw new Error('Usa --dry-run o --apply');
const dir=path.resolve(__dirname,'../../tmp/jumbo');
(async()=>{const db=new Client({connectionString:process.env.DATABASE_ADMIN_URL});await db.connect();
 try{
 const batch=(await db.query("SELECT * FROM importaciones_historicas WHERE sha256=$1",['f86bd17fc0a37e6c14a5f3acf80bbacc74fc7ec1039937300e8a877a5c86c9a9'])).rows;
 if(batch.length!==1)throw new Error('Lote JUMBO no unívoco');const b=batch[0];
 const candidates=(await db.query(`SELECT DISTINCT ON(h.codigo) h.codigo,h.descripcion,h.precio_unitario,h.fecha FROM ventas_historicas h
 WHERE h.lote_id=$1 AND h.codigo IN (SELECT codigo FROM ventas_historicas WHERE lote_id=$1 GROUP BY codigo
 HAVING bool_and(estado='PENDIENTE' AND validacion <@ '["COSTO_NO_CONCILIA","COSTO_INVALIDO"]'::jsonb)
 AND count(DISTINCT normalize_product_name(descripcion))=1)
 AND NOT EXISTS(SELECT 1 FROM productos p WHERE p.empresa_id=h.empresa_id AND (p.codigo_barras=h.codigo OR normalize_product_name(p.nombre)=normalize_product_name(h.descripcion)))
 ORDER BY h.codigo,h.fecha DESC,h.fila DESC`,[b.id])).rows;
 const demoCounts=(await db.query(`SELECT (SELECT count(*)::int FROM venta_items i JOIN datos_demo_retirados d ON d.venta_id=i.venta_id) items,
 (SELECT count(*)::int FROM pagos p JOIN datos_demo_retirados d ON d.venta_id=p.venta_id) pagos,
 (SELECT count(*)::int FROM movimientos_inventario WHERE referencia_tipo='DEMO_IA') movimientos,
 (SELECT count(DISTINCT v.caja_id)::int FROM ventas v JOIN datos_demo_retirados d ON d.venta_id=v.id) cajas`)).rows[0];
 const report={modo:apply?'apply':'dry-run',lote:b.id,productos:candidates,relaciones_demo_conservadas_y_excluidas:demoCounts,
 decision:'Identidad unívoca y venta comprobada; costo pendiente se conserva NULL. No se habilitan sus líneas pendientes en reportes ni pronósticos.'};
 if(!apply){fs.writeFileSync(path.join(dir,'catalogo-dry-run.json'),JSON.stringify(report,null,2));console.log(JSON.stringify(report,null,2));return;}
 const results=[];for(const script of ['backup-before-changes.cjs','restore-test.cjs']){const r=spawnSync(process.execPath,[path.join(__dirname,script)],{cwd:path.resolve(__dirname,'..'),encoding:'utf8',windowsHide:true});if(r.status!==0)throw new Error('Respaldo no verificado');results.push(r.stdout);}
 report.respaldos=results;await db.query('BEGIN ISOLATION LEVEL SERIALIZABLE');
 try{await db.query('SELECT pg_advisory_xact_lock(20261116)');for(const [k,v] of Object.entries({empresa_id:b.empresa_id,sucursal_id:b.sucursal_id,usuario_id:b.usuario_id,solicitud_id:randomUUID()}))await db.query('SELECT set_config($1,$2,true)',['app.'+k,v]);
 for(const p of candidates){p.id=(await db.query(`INSERT INTO productos(empresa_id,sucursal_id,nombre,codigo_barras,unidad_medida_id,precio_compra,precio_venta,stock_minimo,stock_requiere_conteo,precio_requiere_confirmacion,precio_referencia_fecha,descripcion)
 VALUES($1,$2,$3,$4,NULL,NULL,$5,NULL,true,true,$6,'JUMBO: costo histórico en revisión; unidad, stock físico y precio vigente pendientes de confirmar.') RETURNING id`,[b.empresa_id,b.sucursal_id,p.descripcion,p.codigo,p.precio_unitario,p.fecha])).rows[0].id;
 await db.query("UPDATE ventas_historicas SET producto_id=$1 WHERE lote_id=$2 AND codigo=$3 AND estado='PENDIENTE'",[p.id,b.id,p.codigo]);}
 const [company]=(await db.query('SELECT direccion,telefono FROM empresas WHERE id=$1',[b.empresa_id])).rows;
 await db.query('SELECT save_business($1,$2,$3)',['Minimarket JUMBO',company.direccion,company.telefono]);
 await db.query("UPDATE configuracion_negocio SET valor='Minimarket JUMBO' WHERE empresa_id=$1 AND sucursal_id=$2 AND clave='nombre_negocio'",[b.empresa_id,b.sucursal_id]);
 await db.query(`INSERT INTO audit_outbox(usuario_id,empresa_id,sucursal_id,solicitud_id,accion,recurso,recurso_id,payload) VALUES($1,$2,$3,current_setting('app.solicitud_id')::uuid,'CATALOGO_JUMBO_COMPLETADO','importaciones_historicas',$4,$5)`,[b.usuario_id,b.empresa_id,b.sucursal_id,b.id,{resultado:'ACEPTADO',cantidad:candidates.length}]);
 await db.query('COMMIT');fs.writeFileSync(path.join(dir,'catalogo-apply.json'),JSON.stringify(report,null,2));console.log(JSON.stringify({productos_agregados:candidates.length,relaciones_demo:demoCounts,nombre:'Minimarket JUMBO'}));
 }catch(e){await db.query('ROLLBACK');throw e;}
 }finally{await db.end();}
})().catch(e=>{console.error(e.code||e.message);process.exitCode=1});
