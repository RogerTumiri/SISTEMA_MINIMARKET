// Importación explícita: nunca fabrica recibos, pagos, compras ni movimientos.
const fs=require('node:fs'),path=require('node:path'),{createHash,randomUUID}=require('node:crypto'),{spawnSync}=require('node:child_process');
const Excel=require('exceljs'),{Client}=require('pg');
const {parseRows}=require('./jumbo-parser.cjs');
require('dotenv').config({path:path.resolve(__dirname,'../.env'),quiet:true});
const args=process.argv.slice(2),get=k=>args[args.indexOf(k)+1];
const apply=args.includes('--apply'),file=args.includes('--file')?path.resolve(get('--file')):null;
const out=path.resolve(__dirname,'../../tmp/jumbo');fs.mkdirSync(out,{recursive:true});
function save(name,value){fs.writeFileSync(path.join(out,name+'.json'),JSON.stringify(value,null,2));}
function summarize(plan){
 const groups={};for(const state of ['VALIDA','PENDIENTE','RECHAZADA']){const r=plan.rows.filter(x=>x.estado===state);groups[state]={filas:r.length,unidades:r.reduce((s,x)=>s+(x.cantidad||0),0),importe_centavos:r.reduce((s,x)=>s+Math.round((x.importe||0)*100),0),sin_costo:r.filter(x=>x.costo_total===null).length};}
 const dates=plan.rows.map(r=>r.fecha).filter(Boolean).sort();
 return {filas:plan.rows.length,codigos:new Set(plan.rows.map(r=>r.codigo)).size,desde:dates[0],hasta:dates.at(-1),estados:groups,
 productos_crear:plan.catalog.filter(p=>!p.existente).length,productos_asociar:plan.catalog.filter(p=>p.existente).length,codigos_pendientes:plan.conflicts.length,
 descripciones_recuperadas:plan.rows.filter(r=>r.descripcion_recuperada).length,conflictos:plan.conflicts,
 incidencias:plan.rows.filter(r=>r.validacion.length).map(r=>({fila:r.fila,codigo:r.codigo,estado:r.estado,motivos:r.validacion})),
 politica:'Fechas locales America/La_Paz. Días sin observación desconocidos. Costos ausentes NULL. Stock físico y precios vigentes pendientes de confirmar.'};
}
async function main(){
 if(!file||apply===args.includes('--dry-run'))throw new Error('Uso: --file ruta.xlsx y exactamente uno de --dry-run / --apply');
 const bytes=fs.readFileSync(file),sha=createHash('sha256').update(bytes).digest('hex');
 const book=new Excel.Workbook();await book.xlsx.load(bytes);const sheet=book.getWorksheet('UTILIDAD');
 const headers=['CODIGO','DESCRIPCION','CANTIDAD','PRECIO_UNITARIO','TOTAL','PRECIO_COMPRA','TOTAL_COMPRA','FECHA','USUARIO'];
 if(!sheet||headers.some((h,i)=>sheet.getRow(1).getCell(i+1).text.trim()!==h))throw new Error('Estructura UTILIDAD no reconocida');
 const input=[];for(let n=2;n<=sheet.rowCount;n++){const row=sheet.getRow(n);input.push({fila:n,values:headers.map((_,i)=>{const c=row.getCell(i+1);if(c.type===Excel.ValueType.Formula)throw new Error('Fórmula sin validar en fila '+n);return i===0?(c.value==null?null:c.text):c.value;})});}
 const db=new Client({connectionString:process.env.DATABASE_ADMIN_URL});await db.connect();
 try{
 const scopes=(await db.query(`SELECT s.id sucursal_id,s.empresa_id,u.id usuario_id FROM sucursales s JOIN usuarios u ON u.sucursal_id=s.id JOIN roles r ON r.id=u.rol_id WHERE s.activa AND u.activo AND u.deleted_at IS NULL AND r.nombre='ADMINISTRADOR' ORDER BY u.created_at`)).rows;
 if(new Set(scopes.map(s=>s.sucursal_id)).size!==1)throw new Error('No existe una única sucursal activa con administrador');const scope=scopes[0];
 const installed=(await db.query("SELECT to_regclass('public.importaciones_historicas') t")).rows[0].t;
 if(installed){const prev=(await db.query('SELECT id,reporte FROM importaciones_historicas WHERE empresa_id=$1 AND sucursal_id=$2 AND sha256=$3',[scope.empresa_id,scope.sucursal_id,sha])).rows[0];if(prev){const check=(await db.query('SELECT count(*)::int filas FROM ventas_historicas WHERE lote_id=$1',[prev.id])).rows[0];if(check.filas!==prev.reporte.filas)throw new Error('Lote previo incompleto');const result={idempotente:true,sin_cambios:true,lote:prev.id,sha256:sha,filas:check.filas};save('idempotencia',result);console.log(JSON.stringify(result));return;}}
 const products=(await db.query('SELECT id,codigo_barras,nombre,activo,deleted_at FROM productos WHERE empresa_id=$1',[scope.empresa_id])).rows;
 const plan=parseRows(input,products),report={...summarize(plan),sha256:sha,modo:apply?'apply':'dry-run',scope,lote:randomUUID()};
 save(apply?'plan-apply':'dry-run',report);
 if(Object.values(report.estados).reduce((s,v)=>s+v.filas,0)!==input.length)throw new Error('No concilia el número de filas');
 if(!apply){console.log(JSON.stringify({...report,conflictos:report.conflictos.length,incidencias:report.incidencias.length},null,2));return;}
 const backups=[];for(const script of ['backup-before-changes.cjs','restore-test.cjs']){const r=spawnSync(process.execPath,[path.join(__dirname,script)],{cwd:path.resolve(__dirname,'..'),encoding:'utf8',windowsHide:true});if(r.status!==0)throw new Error('Respaldo/restauración no verificado: '+script);backups.push(r.stdout.trim());}report.respaldos=backups;
 const archive=path.join(out,sha+'.xlsx');
 if(fs.existsSync(archive)){if(createHash('sha256').update(fs.readFileSync(archive)).digest('hex')!==sha)throw new Error('Copia fuente alterada');}else fs.writeFileSync(archive,bytes,{flag:'wx'});
 await db.query('BEGIN ISOLATION LEVEL SERIALIZABLE');
 try{
 await db.query('SELECT pg_advisory_xact_lock(20261116)');
 for(const [k,v] of Object.entries({...scope,solicitud_id:randomUUID()}))await db.query('SELECT set_config($1,$2,true)',['app.'+k,v]);
 await db.query('LOCK TABLE productos,ventas,venta_items,pagos,movimientos_inventario,lotes IN SHARE ROW EXCLUSIVE MODE');
 const fresh=(await db.query('SELECT id,codigo_barras,nombre,activo,deleted_at FROM productos WHERE empresa_id=$1',[scope.empresa_id])).rows;
 if(JSON.stringify(parseRows(input,fresh).catalog)!==JSON.stringify(plan.catalog))throw new Error('Catálogo cambió después de la vista previa');
 const before=(await db.query('SELECT id,stock_actual FROM productos ORDER BY id')).rows;
 const lots=(await db.query('SELECT * FROM lotes ORDER BY id')).rows;
 const movements=(await db.query('SELECT count(*) n FROM movimientos_inventario')).rows[0].n;
 const real=(await db.query('SELECT id,total,estado FROM ventas WHERE NOT es_simulada ORDER BY id')).rows;
 if(!installed){const migration='025_jumbo_history.sql';await db.query(fs.readFileSync(path.resolve(__dirname,'../src/database/migrations',migration),'utf8'));await db.query('INSERT INTO schema_migrations(nombre) VALUES($1)',[migration]);}
 await db.query('INSERT INTO importaciones_historicas(id,empresa_id,sucursal_id,sha256,archivo,hoja,usuario_id,reporte) VALUES($1,$2,$3,$4,$5,$6,$7,$8)',[report.lote,scope.empresa_id,scope.sucursal_id,sha,path.basename(file),'UTILIDAD',scope.usuario_id,report]);
 const ids=new Map();report.productos=[];
 for(const p of plan.catalog){let id=p.existente;if(!id){id=(await db.query(`INSERT INTO productos(empresa_id,sucursal_id,nombre,codigo_barras,unidad_medida_id,precio_compra,precio_venta,stock_minimo,stock_requiere_conteo,precio_requiere_confirmacion,precio_referencia_fecha,descripcion)
 VALUES($1,$2,$3,$4,NULL,$5,$6,NULL,true,true,$7,$8) RETURNING id`,[scope.empresa_id,scope.sucursal_id,p.nombre,p.codigo,p.ultima.costo_unitario,p.ultima.precio_unitario,p.ultima.fecha,'JUMBO: referencia histórica. Unidad, stock físico, stock mínimo y precio vigente pendientes de confirmar.'])).rows[0].id;}ids.set(p.codigo,id);report.productos.push({id,codigo:p.codigo,nombre:p.nombre,creado:!p.existente});}
 for(let i=0;i<plan.rows.length;i+=500){const batch=plan.rows.slice(i,i+500).map(r=>({...r,producto_id:r.estado==='VALIDA'?ids.get(r.codigo):null}));
 await db.query(`INSERT INTO ventas_historicas(empresa_id,sucursal_id,lote_id,fila,original,estado,validacion,producto_id,fecha,codigo,descripcion,cantidad,precio_unitario,importe,costo_unitario,costo_total)
 SELECT $1,$2,$3,x.fila,x.original,x.estado,x.validacion,x.producto_id,x.fecha,x.codigo,x.descripcion,x.cantidad,x.precio_unitario,x.importe,x.costo_unitario,x.costo_total
 FROM jsonb_to_recordset($4::jsonb) AS x(fila int,original jsonb,estado text,validacion jsonb,producto_id uuid,fecha date,codigo text,descripcion text,cantidad numeric,precio_unitario numeric,importe numeric,costo_unitario numeric,costo_total numeric)`,[scope.empresa_id,scope.sucursal_id,report.lote,JSON.stringify(batch)]);}
 const sums=(await db.query('SELECT estado,count(*)::int filas,sum(cantidad) unidades,sum(importe)*100 importe_centavos FROM ventas_historicas WHERE lote_id=$1 GROUP BY estado',[report.lote])).rows;
 for(const s of sums){const p=report.estados[s.estado];if(s.filas!==p.filas||Math.abs(Number(s.unidades)-p.unidades)>1e-6||Math.abs(Number(s.importe_centavos)-p.importe_centavos)>.01)throw new Error('Conciliación SQL fallida');}
 // Exclusión auditada: las relaciones y evidencia inmutable se conservan.
 report.demo=(await db.query(`INSERT INTO datos_demo_retirados(venta_id,empresa_id,sucursal_id,lote_importacion,motivo)
 SELECT id,empresa_id,sucursal_id,$1,'es_simulada=true; excluida del uso operativo y predictivo' FROM ventas WHERE es_simulada AND sucursal_id=$2 ON CONFLICT DO NOTHING RETURNING venta_id`,[report.lote,scope.sucursal_id])).rows;
 await db.query(`UPDATE ventas SET estado='ANULADA',motivo_anulacion='Retirada de demostración: sin cobro real',anulada_por=$1,anulada_en=now() WHERE es_simulada AND estado='COMPLETADA' AND sucursal_id=$2`,[scope.usuario_id,scope.sucursal_id]);
 const after=(await db.query('SELECT id,stock_actual FROM productos WHERE id=ANY($1::uuid[]) ORDER BY id',[before.map(p=>p.id)])).rows;
 if(JSON.stringify(before)!==JSON.stringify(after)||JSON.stringify(lots)!==JSON.stringify((await db.query('SELECT * FROM lotes ORDER BY id')).rows)||movements!==(await db.query('SELECT count(*) n FROM movimientos_inventario')).rows[0].n)throw new Error('Stock, lotes o movimientos cambiaron');
 if(JSON.stringify(real)!==JSON.stringify((await db.query('SELECT id,total,estado FROM ventas WHERE NOT es_simulada ORDER BY id')).rows))throw new Error('Ventas no simuladas cambiaron');
 report.verificaciones={filas:true,importes:true,unidades:true,stock_intacto:true,lotes_intactos:true,movimientos_intactos:true,ventas_no_simuladas_intactas:true};
 report.por_fecha=(await db.query("SELECT fecha::text,count(*)::int lineas,sum(cantidad) unidades,sum(importe) importe FROM ventas_historicas WHERE lote_id=$1 AND estado='VALIDA' GROUP BY fecha ORDER BY fecha",[report.lote])).rows;
 report.por_producto=(await db.query("SELECT codigo,max(descripcion) nombre,count(*)::int lineas,sum(cantidad) unidades,sum(importe) importe,count(*) FILTER(WHERE costo_total IS NULL)::int sin_costo FROM ventas_historicas WHERE lote_id=$1 AND estado='VALIDA' GROUP BY codigo ORDER BY sum(cantidad) DESC",[report.lote])).rows;
 await db.query('UPDATE importaciones_historicas SET reporte=$1 WHERE id=$2',[report,report.lote]);
 await db.query(`INSERT INTO audit_outbox(usuario_id,empresa_id,sucursal_id,solicitud_id,accion,recurso,recurso_id,payload) VALUES($1,$2,$3,current_setting('app.solicitud_id')::uuid,'IMPORTACION_JUMBO','importaciones_historicas',$4,$5)`,[scope.usuario_id,scope.empresa_id,scope.sucursal_id,report.lote,{resultado:'ACEPTADO',cantidad:input.length,desde:report.desde,hasta:report.hasta}]);
 await db.query('COMMIT');save('apply',report);console.log(JSON.stringify({...report,productos:report.productos.length,conflictos:report.conflictos.length,incidencias:report.incidencias.length,demo:report.demo.length,por_fecha:report.por_fecha.length,por_producto:report.por_producto.slice(0,5)},null,2));
 }catch(e){await db.query('ROLLBACK');throw e;}
 }finally{await db.end();}
}
main().catch(e=>{const safe={error:e.code||'IMPORTACION_FALLIDA',mensaje:e.code?'Comprobación de base fallida; transacción revertida.':e.message,fecha:new Date().toISOString()};save('error',safe);console.error(JSON.stringify(safe));process.exitCode=1;});
