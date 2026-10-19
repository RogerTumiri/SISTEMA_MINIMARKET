import 'reflect-metadata';
import 'dotenv/config';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readFileSync,readdirSync} from 'node:fs';
import {join} from 'node:path';
const {Client} = require('pg');

// Sólo crea y elimina su propia base desechable. No escribe en la base del negocio.
async function main() {
  const root = process.env.DATABASE_ADMIN_URL;
  if (!root) throw new Error('DATABASE_ADMIN_URL no configurada');
  const name = 'mm_commerce_test_' + Date.now();
  const admin = new Client({connectionString: root});
  let fixture: any, db: any, created = false;
  try {
    await admin.connect();
    await admin.query('CREATE DATABASE ' + name); created = true;
    const url = new URL(root); url.pathname = '/' + name;
    fixture = new Client({connectionString: url.toString()}); await fixture.connect();
    for (const file of readdirSync(join(__dirname,'../src/database/migrations')).filter(f=>f.endsWith('.sql')).sort()) {
      await fixture.query(readFileSync(join(__dirname,'../src/database/migrations',file),'utf8'));
    }
    process.env.DB_NAME = name;
    const sources = require('../src/database/data-source'); db = sources.DatabaseConnection;
    await db.initialize();
    const company = '00000000-0000-4000-8000-000000000001', branch = '00000000-0000-4000-8000-000000000002';
    const userId = randomUUID();
    await fixture.query("INSERT INTO usuarios(id,rol_id,nombre_completo,email,username,password_hash,empresa_id,sucursal_id) SELECT $1,id,'Prueba comercial','test@commerce.invalid','test','disabled-test-login',$2,$3 FROM roles WHERE nombre='ADMINISTRADOR'",[userId,company,branch]);
    const {requestContext} = require('../src/modules/auditoria/audit');
    const {databaseScope} = require('../src/database/request-scope');
    const scoped = (fn:any) => requestContext.run({requestId:randomUUID(),userId,companyId:company,branchId:branch},()=>db.transaction(async(m:any)=>{
      await m.query("SELECT set_config('app.empresa_id',$1,true),set_config('app.sucursal_id',$2,true),set_config('app.usuario_id',$3,true)",[company,branch,userId]);
      return databaseScope.run(m,()=>fn(m));
    }));
    const products = await scoped(async(m:any)=>{
      const [unit] = await m.query('SELECT id FROM unidades_medida LIMIT 1');
      const svc = new (require('../src/modules/productos/productos.service').ProductosService)();
      const result=[];
      for (const [nombre,precio,aplica] of [['Bebida prueba',20,true],['Galleta prueba',10,false]]) {
        result.push(await svc.crear({nombre,unidad_medida_id:unit.id,precio_compra:5,precio_venta:precio,stock_actual:100,aplica_impuesto:aplica,porcentaje_impuesto:13}));
      }
      await new (require('../src/modules/cajas/cajas.service').CajasService)().abrir(userId,0);
      return result;
    });
    const express = require('express'), request = require('supertest');
    const productService=new (require('../src/modules/productos/productos.service').ProductosService)();
    await assert.rejects(()=>scoped(()=>productService.crear({nombre:'  BEBÍDA   PRUEBA  ',precio_compra:1,precio_venta:2})),(e:any)=>e.code==='PRODUCTO_DUPLICADO'&&e.statusCode===409);
    const same=await scoped(()=>productService.duplicado('bebida prueba'));
    assert.equal(same.id,products[0].id);
    await fixture.query('UPDATE productos SET activo=false WHERE id=$1',[products[0].id]);
    assert.equal((await scoped(()=>productService.duplicado('Bebída Prueba'))).activo,false);
    await fixture.query('UPDATE productos SET activo=true WHERE id=$1',[products[0].id]);
    const [unitForDuplicate]=(await fixture.query('SELECT unidad_medida_id FROM productos WHERE id=$1',[products[0].id])).rows;
    await assert.rejects(()=>fixture.query('INSERT INTO productos(nombre,unidad_medida_id,precio_compra,precio_venta,empresa_id,sucursal_id) VALUES($1,$2,1,2,$3,$4)',['BEBIDA  PRUEBA',unitForDuplicate.unidad_medida_id,company,branch]),(e:any)=>e.code==='23505'&&e.constraint==='productos_nombre_empresa');
    const anotherCompany=randomUUID(),anotherBranch=randomUUID();
    await fixture.query("INSERT INTO empresas(id,nombre) VALUES($1,'Otra empresa de prueba')",[anotherCompany]);
    await fixture.query("INSERT INTO sucursales(id,empresa_id,nombre) VALUES($1,$2,'Prueba')",[anotherBranch,anotherCompany]);
    const [otherUnit]=(await fixture.query("INSERT INTO unidades_medida(nombre,simbolo,empresa_id,sucursal_id) VALUES('Unidad prueba','test',$1,$2) RETURNING id",[anotherCompany,anotherBranch])).rows;
    await fixture.query('INSERT INTO productos(nombre,unidad_medida_id,precio_compra,precio_venta,empresa_id,sucursal_id) VALUES($1,$2,1,2,$3,$4)',['Bebida prueba',otherUnit.id,anotherCompany,anotherBranch]);
    console.log('PASS: nombres sin tildes/mayúsculas/espacios, inactivos, rechazo 409, protección SQL y aislamiento entre empresas');
    let testRole='ADMINISTRADOR';
    const app = express(); app.use(express.json());
    app.use((req:any,_res:any,next:any)=>{
      // Identidad ficticia exclusiva de esta aplicación de pruebas aislada.
      req.user={id:userId,username:'test',rol:testRole,empresaId:company,sucursalId:branch};
      requestContext.run({requestId:randomUUID(),userId,companyId:company,branchId:branch},next);
    });
    const {businessContext} = require('../src/shared/middleware/business-context.middleware');
    for (const module of ['ventas','compras','inventario','reportes','proveedores','productos']) app.use('/'+module,businessContext,require('../src/modules/'+module+'/'+module+'.routes').default);
    app.use(require('../src/shared/middleware/errorHandler.middleware').errorHandler);
    const client = request(app);
    const basket = {items:[{producto_id:products[0].id,cantidad:3},{producto_id:products[1].id,cantidad:4}]};
    const pay = (monto:number)=>client.post('/ventas').send({...basket,pagos:[{metodo_pago:'EFECTIVO',monto}]});
    const first = (await pay(100).expect(201)).body.data;
    assert.equal(Number(first.total),100); assert.equal(Number(first.impuesto_monto),0); assert.equal(first.vuelto,0);
    testRole='VENDEDOR';
    const sellerHistory=(await client.get('/ventas?vendedor_id='+randomUUID()).expect(200)).body.data;
    assert.ok(sellerHistory.some((sale:any)=>sale.id===first.id));
    await client.post('/ventas/'+first.id+'/anular').send({motivo:'No permitido'}).expect(403);
    await client.post('/productos/'+products[0].id+'/imagen').expect(403);
    testRole='ADMINISTRADOR';
    const photo=await require('sharp')({create:{width:1600,height:1200,channels:3,background:'#3b6ff0'}}).jpeg().toBuffer();
    const photographed=(await client.post('/productos/'+products[0].id+'/imagen').attach('imagen',photo,'producto.jpg').expect(200)).body.data;
    assert.ok(photographed.imagen_url.startsWith('/uploads/img/productos/'+company+'/'));
    assert.ok(photographed.imagen_bytes<=150*1024);
    assert.equal((await client.get('/productos/'+products[0].id).expect(200)).body.data.imagen_url,photographed.imagen_url);
    await client.delete('/productos/'+products[0].id+'/imagen').expect(200);
    assert.equal((await client.get('/productos/'+products[0].id).expect(200)).body.data.imagen_url,null);
    console.log('PASS: historial del vendedor tras vender, permisos de anulación, carga y eliminación de foto persistida');
    const second = (await pay(200).expect(201)).body.data;
    assert.equal(Number(second.total),100); assert.equal(second.vuelto,100);
    await pay(99).expect(400);
    let stock = Number((await fixture.query('SELECT stock_actual FROM productos WHERE id=$1',[products[0].id])).rows[0].stock_actual);
    assert.equal(stock,94);
    console.log('PASS: Bs. 100 exactos, vuelto de Bs. 100 con Bs. 200, sin impuestos; pago insuficiente revierte stock');
    await client.post('/inventario/ajustes').send({producto_id:products[0].id,tipo:'ENTRADA',cantidad:7,motivo:'Prueba aislada'}).expect(201);
    const purchase=(await client.post('/compras').send({items:[{producto_id:products[0].id,cantidad:5,precio_unitario:4}]}).expect(201)).body.data;
    assert.ok(purchase.id);
    stock=Number((await fixture.query('SELECT stock_actual FROM productos WHERE id=$1',[products[0].id])).rows[0].stock_actual);
    assert.equal(stock,106);
    assert.equal(Number((await scoped((m:any)=>m.query('SELECT diferencia FROM inventario_conciliacion WHERE id=$1',[products[0].id])))[0].diferencia),0);
    console.log('PASS: ajuste + compra confirmada actualizan stock una sola vez y concilian con kardex');
    await fixture.query("UPDATE ventas SET created_at='2026-10-18T02:22:00Z' WHERE id=ANY($1::uuid[])",[[first.id,second.id]]);
    const range = {desde:'2026-10-17T04:00:00.000Z',hasta:'2026-10-18T03:59:59.999999Z'};
    const history=await client.get('/ventas').query(range).expect(200);
    assert.equal(history.body.meta.total,2);
    const report=await client.get('/reportes/ventas').query(range).expect(200);
    assert.equal(report.body.data.resumen.total_ventas,2); assert.equal(report.body.data.resumen.monto_total,200);
    const profits=await client.get('/reportes/ganancias').query(range).expect(200);
    assert.equal(Number(profits.body.data.ventas_total),200);
    const bufferParser=(res:any,cb:any)=>{const chunks:Buffer[]=[];res.on('data',(c:Buffer)=>chunks.push(c));res.on('end',()=>cb(null,Buffer.concat(chunks)));};
    const excel=await client.get('/reportes/ventas/export-excel').query(range).buffer(true).parse(bufferParser).expect(200);
    const book = new (require('exceljs').Workbook)(); await book.xlsx.load(excel.body);
    assert.equal(book.getWorksheet('Ventas').rowCount,8);
    assert.equal(book.getWorksheet('Resumen').getCell('A6').value.result,200);
    const pdf=await client.get('/reportes/ventas/export-pdf').query(range).buffer(true).parse(bufferParser).expect(200);
    assert.equal(pdf.body.subarray(0,4).toString(),'%PDF');
    const receipt=await client.get('/ventas/'+first.id+'/recibo').query({format:'pdf'}).buffer(true).parse(bufferParser).expect(200);
    assert.equal(receipt.body.subarray(0,4).toString(),'%PDF');
    console.log('PASS: venta nocturna visible en historial, resumen, ganancias, Excel y recibo PDF');
    const supplier=(await client.post('/proveedores').send({nombre_empresa:'Proveedor prueba de lotes',telefono:'70000001'}).expect(201)).body.data;
    assert.ok(supplier.id);
    const soon=new Date(Date.now()+10*86400000).toISOString().slice(0,10);
    const expired=new Date(Date.now()-2*86400000).toISOString().slice(0,10);
    const before=Number((await fixture.query('SELECT stock_actual FROM productos WHERE id=$1',[products[0].id])).rows[0].stock_actual);
    const draft=(await client.post('/compras').send({estado:'BORRADOR',proveedor_id:supplier.id,items:[
      {producto_id:products[0].id,cantidad:3,precio_unitario:4,lote_codigo:'EXPIRADO',fecha_vencimiento:expired},
      {producto_id:products[0].id,cantidad:5,precio_unitario:4,lote_codigo:'PROXIMO',fecha_vencimiento:soon}
    ]}).expect(201)).body.data;
    await client.post('/compras/'+draft.id+'/aprobar').send({}).expect(200);
    assert.equal(Number((await fixture.query('SELECT stock_actual FROM productos WHERE id=$1',[products[0].id])).rows[0].stock_actual),before);
    await client.post('/compras/'+draft.id+'/recibir').send({}).expect(200);
    await client.post('/compras/'+draft.id+'/recibir').send({}).expect(409);
    assert.equal(Number((await fixture.query('SELECT stock_actual FROM productos WHERE id=$1',[products[0].id])).rows[0].stock_actual),before+8);
    let alerts=(await client.get('/inventario/vencimientos').expect(200)).body.data.lotes;
    assert.equal(alerts.length,2);assert.equal(alerts[0].codigo,'EXPIRADO');assert.equal(Number(alerts[0].cantidad_disponible),3);
    const lotSale=(await client.post('/ventas').send({items:[{producto_id:products[0].id,cantidad:3}],pagos:[{metodo_pago:'EFECTIVO',monto:60}]}).expect(201)).body.data;
    alerts=(await client.get('/inventario/vencimientos').expect(200)).body.data.lotes;
    assert.equal(alerts.length,1);assert.equal(alerts[0].codigo,'PROXIMO');
    await client.post('/ventas/'+lotSale.id+'/anular').send({motivo:'Prueba aislada de reversión de lote'}).expect(200);
    alerts=(await client.get('/inventario/vencimientos').expect(200)).body.data.lotes;
    assert.equal(alerts.length,2);assert.equal(Number(alerts[0].cantidad_disponible),3);
    await client.put('/compras/lotes/'+alerts[0].id).send({codigo:'CORREGIDO',fecha_vencimiento:soon}).expect(200);
    await client.put('/compras/lotes/'+alerts[0].id).send({codigo:'INCORRECTO',fecha_vencimiento:'2026-02-30'}).expect(400);
    await client.post('/inventario/ajustes').send({producto_id:products[0].id,tipo:'AJUSTE',cantidad:2,motivo:'Conteo real aislado'}).expect(201);
    assert.equal(Number((await fixture.query('SELECT stock_actual FROM productos WHERE id=$1',[products[0].id])).rows[0].stock_actual),2);
    await client.post('/inventario/ajustes').send({producto_id:products[0].id,tipo:'AJUSTE',cantidad:0,motivo:'Conteo sin existencias'}).expect(201);
    assert.equal((await client.get('/inventario/vencimientos').expect(200)).body.data.lotes.length,0);
    console.log('PASS: proveedor, recepción única, fechas, avisos FEFO, anulación y conteo físico a cero');
  } finally {
    if (db?.isInitialized) await db.destroy();
    if (fixture) await fixture.end();
    if (created && /^mm_commerce_test_\d+$/.test(name)) await admin.query('DROP DATABASE '+name+' WITH (FORCE)');
    await admin.end();
  }
}
main().catch(e=>{console.error(e.message); process.exitCode=1;});
