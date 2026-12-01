import 'reflect-metadata';
import 'dotenv/config';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readFileSync,readdirSync,existsSync,mkdirSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
const {Client} = require('pg');

// Sólo crea y elimina su propia base desechable. No escribe en la base del negocio.
// Con TEST_POSTGRES_URL (servidor desechable, p. ej. un contenedor temporal) crea además un
// usuario temporal del grupo minimarket_runtime para que la aplicación opere bajo RLS, y lo elimina.
async function main() {
  const isolated = process.env.TEST_POSTGRES_URL;
  const root = isolated || process.env.DATABASE_ADMIN_URL;
  if (!root) throw new Error('Se requiere TEST_POSTGRES_URL (servidor desechable) o DATABASE_ADMIN_URL');
  const stamp = Date.now();
  const name = 'mm_commerce_test_' + stamp;
  const runtimeRole = 'mm_commerce_test_rt_' + stamp, identityRole = 'mm_commerce_test_id_' + stamp;
  const admin = new Client({connectionString: root});
  let fixture: any, db: any, identity: any, created = false, roleCreated = false, identityCreated = false;
  const testImages:string[]=[];
  try {
    await admin.connect();
    await admin.query('CREATE DATABASE ' + name); created = true;
    const url = new URL(root); url.pathname = '/' + name;
    fixture = new Client({connectionString: url.toString()}); await fixture.connect();
    for (const file of readdirSync(join(__dirname,'../src/database/migrations')).filter(f=>f.endsWith('.sql')).sort()) {
      await fixture.query(readFileSync(join(__dirname,'../src/database/migrations',file),'utf8'));
    }
    if (isolated) {
      await admin.query("CREATE USER "+runtimeRole+" PASSWORD 'isolated-test-only' NOSUPERUSER NOBYPASSRLS"); roleCreated = true;
      await admin.query('GRANT minimarket_runtime TO '+runtimeRole);
      await admin.query("CREATE USER "+identityRole+" PASSWORD 'isolated-test-only' NOSUPERUSER NOBYPASSRLS"); identityCreated = true;
      await admin.query('GRANT minimarket_identity TO '+identityRole);
      process.env.DB_HOST = url.hostname; process.env.DB_PORT = url.port || '5432';
      process.env.DB_USER = runtimeRole; process.env.DB_PASSWORD = 'isolated-test-only';
      // Ninguna conexión secundaria del .env puede apuntar a la instalación en uso.
      for (const key of ['DATABASE_ADMIN_URL','OUTBOX_DATABASE_URL','AUDIT_ADMIN_DATABASE_URL','AUDIT_WRITER_DATABASE_URL','AUDIT_READER_DATABASE_URL']) delete process.env[key];
      const identityUrl = new URL(url.toString()); identityUrl.username = identityRole; identityUrl.password = 'isolated-test-only';
      process.env.IDENTITY_DATABASE_URL = identityUrl.toString();
    }
    process.env.DB_NAME = name;
    const sources = require('../src/database/data-source'); db = sources.DatabaseConnection;
    await db.initialize();
    if (isolated) { identity = sources.IdentityDataSource; await identity.initialize(); }
    const company = '00000000-0000-4000-8000-000000000001', branch = '00000000-0000-4000-8000-000000000002';
    let userId = randomUUID();
    const adminId=userId;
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
        // El stock inicial entra como movimiento de ajuste (EXISTENCIA_INICIAL), no por la ficha.
        result.push(await svc.crear({nombre,unidad_medida_id:unit.id,precio_compra:5,precio_venta:precio,stock_inicial:100,motivo_stock_inicial:'Conteo inicial de prueba',aplica_impuesto:aplica,porcentaje_impuesto:13}));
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
    // Tienda única (migración 018): no se admite otra tienda; la de ejemplo ...0003 queda inactiva.
    const inactiveBranch='00000000-0000-4000-8000-000000000003';
    assert.deepEqual((await fixture.query('SELECT id FROM sucursales WHERE activa')).rows.map((r:any)=>r.id),[branch]);
    await assert.rejects(()=>fixture.query("INSERT INTO sucursales(id,empresa_id,nombre) VALUES($1,$2,'Prueba')",[randomUUID(),company]),(e:any)=>/una sola tienda/.test(e.message));
    // Los datos de otra tienda (inactiva) no colisionan con el nombre ni son visibles desde la activa.
    const [otherUnit]=(await fixture.query("INSERT INTO unidades_medida(nombre,simbolo,empresa_id,sucursal_id) VALUES('Unidad prueba','test',$1,$2) RETURNING id",[company,inactiveBranch])).rows;
    const [otherProduct]=(await fixture.query('INSERT INTO productos(nombre,unidad_medida_id,precio_compra,precio_venta,empresa_id,sucursal_id) VALUES($1,$2,1,2,$3,$4) RETURNING id',['Bebida prueba',otherUnit.id,company,inactiveBranch])).rows;
    assert.equal((await scoped(()=>productService.duplicado('Bebida prueba'))).id,products[0].id);
    assert.equal((await scoped((m:any)=>m.query('SELECT id FROM productos WHERE id=$1',[otherProduct.id]))).length,0);
    if (isolated) assert.equal((await db.query('SELECT id FROM productos')).length,0); // RLS sin contexto: nada visible
    console.log('PASS: nombres sin tildes/mayúsculas/espacios, inactivos, rechazo 409, protección SQL, tienda única y aislamiento por tienda');
    let testRole='ADMINISTRADOR';
    const app = express(); app.use(express.json());
    app.use((req:any,_res:any,next:any)=>{
      // Identidad ficticia exclusiva de esta aplicación de pruebas aislada.
      req.user={id:userId,username:'test',rol:testRole,empresaId:company,sucursalId:branch};
      requestContext.run({requestId:randomUUID(),userId,companyId:company,branchId:branch},next);
    });
    const {businessContext} = require('../src/shared/middleware/business-context.middleware');
    app.use('/uploads',express.static(join(__dirname,'../uploads')));
    for (const module of ['ventas','compras','inventario','reportes','proveedores','productos','cajas']) app.use('/'+module,businessContext,require('../src/modules/'+module+'/'+module+'.routes').default);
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
    assert.equal(book.getWorksheet('Recibos').rowCount,3);               // encabezado + 2 recibos
    assert.equal(book.getWorksheet('Detalle de artículos').rowCount,5);  // encabezado + 2 artículos por recibo
    assert.equal(book.getWorksheet('Resumen').getCell('B6').value,200);
    const pdf=await client.get('/reportes/ventas/export-pdf').query(range).buffer(true).parse(bufferParser).expect(200);
    assert.equal(pdf.body.subarray(0,4).toString(),'%PDF');
    const receipt=await client.get('/ventas/'+first.id+'/recibo').query({format:'pdf'}).buffer(true).parse(bufferParser).expect(200);
    assert.equal(receipt.body.subarray(0,4).toString(),'%PDF');
    const thermalData=(await client.get('/ventas/'+first.id+'/recibo').query({format:'json'}).expect(200)).body.data;
    assert.equal(thermalData.id,first.id);
    assert.ok(thermalData.items.length>0 && thermalData.pagos.length>0);
    assert.ok(thermalData.negocio_nombre && thermalData.vendedor_nombre);
    assert.equal(Number(thermalData.total),Number(first.total));
    console.log('PASS: datos del recibo HTML incluyen negocio, vendedor, productos, pagos y total de la venta');
    for(const paper of ['58mm','80mm','a4','letter']) {
      const printed=await client.get('/ventas/'+first.id+'/recibo').query({format:'pdf',paper}).buffer(true).parse(bufferParser).expect(200);
      assert.ok(Number(printed.headers['x-receipt-width'])>0);
      assert.ok(Number(printed.headers['x-receipt-height'])>0);
      assert.match(printed.headers['content-disposition'],/^inline;/);
      assert.equal(printed.body.subarray(0,4).toString(),'%PDF');
    }
    await client.get('/ventas/'+first.id+'/recibo').query({format:'pdf',paper:'invalid'}).expect(400);
    console.log('PASS: recibos 58/80 mm, A4 y Carta con dimensiones; papel inválido rechazado');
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

    // P03 — Recepción por presentación: 2 paquetes de 6 unidades a Bs 30 por paquete.
    const packProduct=(await client.post('/productos').send({nombre:'Agua prueba P03',presentacion:'600 ml',
      unidad_medida_id:unitForDuplicate.unidad_medida_id,precio_venta:7}).expect(201)).body.data;
    assert.equal(Number(packProduct.stock_actual),0);
    const packDraft=(await client.post('/compras').send({estado:'BORRADOR',proveedor_id:supplier.id,numero_factura:'P03-PAQ',items:[
      {producto_id:packProduct.id,presentacion_nombre:'Paquete x6',presentacion_cantidad:2,unidades_por_presentacion:6,costo_presentacion:30}
    ]}).expect(201)).body.data;
    await client.post('/compras').send({items:[{producto_id:packProduct.id,presentacion_cantidad:2,unidades_por_presentacion:6,costo_presentacion:30,cantidad:12}]}).expect(400);
    await client.post('/compras/'+packDraft.id+'/aprobar').send({}).expect(200);
    assert.equal(Number((await fixture.query('SELECT stock_actual FROM productos WHERE id=$1',[packProduct.id])).rows[0].stock_actual),0);
    await client.post('/compras/'+packDraft.id+'/recibir').send({}).expect(200);
    await client.post('/compras/'+packDraft.id+'/recibir').send({}).expect(409);
    const [packItem]=(await fixture.query('SELECT * FROM compra_items WHERE compra_id=$1',[packDraft.id])).rows;
    assert.equal(Number(packItem.cantidad),12); assert.equal(Number(packItem.presentacion_cantidad),2);
    assert.equal(Number(packItem.unidades_por_presentacion),6); assert.equal(Number(packItem.costo_presentacion),30);
    assert.equal(Number(packItem.costo_unitario),5); assert.equal(Number(packItem.precio_unitario),5); assert.equal(Number(packItem.subtotal),60);
    const [packPurchase]=(await fixture.query('SELECT estado,total FROM compras WHERE id=$1',[packDraft.id])).rows;
    assert.equal(packPurchase.estado,'CONFIRMADA'); assert.equal(Number(packPurchase.total),60);
    const [packStock]=(await fixture.query('SELECT stock_actual,costo_promedio,ultimo_costo FROM productos WHERE id=$1',[packProduct.id])).rows;
    assert.equal(Number(packStock.stock_actual),12); assert.equal(Number(packStock.costo_promedio),5); assert.equal(Number(packStock.ultimo_costo),5);
    const packLots=(await fixture.query('SELECT l.id FROM lotes l JOIN compra_items ci ON ci.id=l.compra_item_id WHERE ci.compra_id=$1',[packDraft.id])).rows;
    assert.equal(packLots.length,1);
    const packMoves=(await fixture.query("SELECT tipo_movimiento,cantidad_cambio,stock_anterior,stock_resultante,precio_costo FROM movimientos_inventario WHERE producto_id=$1",[packProduct.id])).rows;
    assert.equal(packMoves.length,1);
    const [packMove]=(await fixture.query("SELECT * FROM movimientos_inventario WHERE compra_id=$1 AND tipo_movimiento='COMPRA'",[packDraft.id])).rows;
    assert.equal(packMove.producto_id,packProduct.id); assert.equal(Number(packMove.cantidad_cambio),12);
    assert.equal(Number(packMove.stock_anterior),0); assert.equal(Number(packMove.stock_resultante),12); assert.equal(Number(packMove.precio_costo),5);
    assert.equal(Number((await scoped((m:any)=>m.query('SELECT diferencia FROM inventario_conciliacion WHERE id=$1',[packProduct.id])))[0].diferencia),0);
    const lastPack=(await client.get('/compras/ultima-presentacion/'+packProduct.id).expect(200)).body.data;
    assert.equal(lastPack.presentacion_nombre,'Paquete x6'); assert.equal(Number(lastPack.unidades_por_presentacion),6);
    console.log('PASS: P03 recepción por presentación: 2 paquetes x 6 a Bs 30 = 12 unidades, costo unitario Bs 5, total Bs 60, 1 lote y 1 movimiento COMPRA vinculados a la compra');

    // Optional real-photo scenario. Every commercial operation still targets
    // the disposable database; input photos are read without changing them.
    if(process.argv.includes('--real-photos')){
      const evidence:any={priceReference:{product:'Pepsi 2 L CBN',retailBOB:10,
        source:'https://www.hipermaxi.com/la-paz/hipermaxi-calacoto/producto/229874/gaseosa-pepsi-2-l-cbn',
        consulted:'2026-10-21',purchaseCostBOB:8,purchaseCostKind:'supuesto de prueba, no cotización de proveedor'},photos:[]};
      const qaProducts=[];
      for(const [file,label] of [['pepsi.jpg','Pepsi 2 L QA'],['cocacola.jpg','Coca Cola QA'],['galletas.jpg','Galletas QA']]){
        const override='QA_PHOTO_'+file.split('.')[0].toUpperCase();
        const inputFile=process.env[override] || join(__dirname,'../uploads/img',file);
        assert.ok(existsSync(inputFile),'Foto real requerida: '+file+' (puede usarse '+override+')');
        const input=readFileSync(inputFile);
        const p=(await client.post('/productos').send({nombre:label,codigo_barras:'QA-'+randomUUID(),
          unidad_medida_id:unitForDuplicate.unidad_medida_id,precio_compra:8,precio_venta:10,stock_minimo:2}).expect(201)).body.data;
        const started=performance.now();
        const saved=(await client.post('/productos/'+p.id+'/imagen').attach('imagen',input,file).expect(200)).body.data;
        testImages.push(saved.imagen_url);
        const thumb=saved.imagen_url.replace(/\.webp$/,'-300.webp');
        const fullResponse=await client.get(saved.imagen_url).buffer(true).parse(bufferParser).expect(200);
        const thumbResponse=await client.get(thumb).buffer(true).parse(bufferParser).expect(200);
        const sharp=require('sharp');
        const metadata=await sharp(fullResponse.body).metadata();
        assert.equal(metadata.format,'webp');assert.ok(!metadata.exif);
        assert.ok(saved.imagen_bytes<=150*1024);assert.ok(Math.max(metadata.width,metadata.height)<=800);
        for(const role of ['ADMINISTRADOR','VENDEDOR']){
          testRole=role;
          const catalog=(await client.get('/productos').query({search:label}).expect(200)).body.data;
          assert.equal(catalog[0].imagen_url,saved.imagen_url);
          assert.equal((await client.get('/productos/'+p.id).expect(200)).body.data.imagen_url,saved.imagen_url);
          assert.equal((await client.get('/productos/barcode/'+p.codigo_barras).expect(200)).body.data.imagen_url,saved.imagen_url);
        }
        testRole='ADMINISTRADOR';
        await client.put('/productos/'+p.id).send({descripcion:'Edición posterior conservando la imagen'}).expect(200);
        assert.equal((await client.get('/productos/'+p.id).expect(200)).body.data.imagen_url,saved.imagen_url);
        qaProducts.push(p);
        evidence.photos.push({file,inputBytes:input.length,optimizedBytes:fullResponse.body.length,
          thumbnailBytes:thumbResponse.body.length,uploadAndReadMs:Math.round(performance.now()-started)});
      }
      const pepsi=qaProducts[0];
      const buy=(await client.post('/compras').send({estado:'BORRADOR',proveedor_id:supplier.id,
        items:[{producto_id:pepsi.id,cantidad:12,precio_unitario:8,lote_codigo:'QA-PEPSI',fecha_vencimiento:soon}]}).expect(201)).body.data;
      await client.post('/compras/'+buy.id+'/aprobar').send({}).expect(200);
      await client.post('/compras/'+buy.id+'/recibir').send({}).expect(200);
      await client.post('/compras/'+buy.id+'/recibir').send({}).expect(409);
      const stockOf=async()=>Number((await client.get('/productos/'+pepsi.id).expect(200)).body.data.stock_actual);
      assert.equal(await stockOf(),12);
      const sellerId=randomUUID();
      await fixture.query("INSERT INTO usuarios(id,rol_id,nombre_completo,email,username,password_hash,empresa_id,sucursal_id) SELECT $1,id,'Vendedor QA','seller@commerce.invalid','seller-qa','disabled-test-login',$2,$3 FROM roles WHERE nombre='VENDEDOR'",[sellerId,company,branch]);
      userId=sellerId;testRole='VENDEDOR';
      await client.post('/cajas/abrir').send({monto_apertura:50}).expect(201);
      const sale=(await client.post('/ventas').send({items:[{producto_id:pepsi.id,cantidad:3}],pagos:[{metodo_pago:'EFECTIVO',monto:50}]}).expect(201)).body.data;
      assert.equal(Number(sale.total),30);assert.equal(sale.vuelto,20);assert.equal(await stockOf(),9);
      const qr=(await client.post('/ventas').send({items:[{producto_id:pepsi.id,cantidad:2}],pagos:[{metodo_pago:'QR',monto:20}]}).expect(201)).body.data;
      assert.equal(Number(qr.total),20);assert.equal(await stockOf(),7);
      await client.post('/ventas').send({items:[{producto_id:pepsi.id,cantidad:8}],pagos:[{metodo_pago:'EFECTIVO',monto:80}]}).expect(400);
      assert.equal(await stockOf(),7);
      await client.post('/ventas').send({items:[{producto_id:pepsi.id,cantidad:1}],pagos:[{metodo_pago:'EFECTIVO',monto:9}]}).expect(400);
      assert.equal(await stockOf(),7);
      const own=(await client.get('/ventas?vendedor_id='+adminId).expect(200)).body.data;
      assert.deepEqual(new Set(own.map((v:any)=>v.id)),new Set([sale.id,qr.id]));
      await client.get('/ventas/'+first.id).expect(403);
      await client.post('/ventas/'+sale.id+'/anular').send({motivo:'Vendedor no permitido'}).expect(403);
      const closed=(await client.post('/cajas/cerrar').send({monto_cierre:80}).expect(200)).body.data.resumen;
      assert.equal(closed.total_ventas,2);assert.equal(closed.monto_total_ventas,50);
      assert.equal(closed.monto_esperado,80);assert.equal(closed.diferencia,0);assert.equal(closed.estado_cuadre,'CORRECTO');
      userId=adminId;testRole='ADMINISTRADOR';
      const adminHistory=(await client.get('/ventas').expect(200)).body.data;
      assert.ok(adminHistory.some((v:any)=>v.id===sale.id));assert.ok(adminHistory.some((v:any)=>v.id===qr.id));
      const profit=(await fixture.query('SELECT sum((precio_unitario-precio_costo)*cantidad)::numeric as value FROM venta_items WHERE venta_id=ANY($1::uuid[])',[[sale.id,qr.id]])).rows[0];
      assert.equal(Number(profit.value),10);
      const reconciliation=await scoped((m:any)=>m.query('SELECT diferencia FROM inventario_conciliacion WHERE id=$1',[pepsi.id]));
      assert.equal(Number(reconciliation[0].diferencia),0);
      evidence.operations={purchaseUnits:12,purchaseTotal:96,soldUnits:5,salesTotal:50,change:20,remainingStock:7,
        grossProfit:10,cashOpening:50,cashExpected:80,cashDifference:0};
      const output=join(__dirname,'../../tmp');mkdirSync(output,{recursive:true});
      writeFileSync(join(output,'qa-real-photos-commerce.json'),JSON.stringify(evidence,null,2));
      console.log('PASS: tres fotos reales persistidas/listadas/buscadas como administrador y vendedor, y conservadas tras editar');
      console.log('PASS: Pepsi QA compra 12 x Bs.8, ventas efectivo/QR 5 x Bs.10, vuelto Bs.20, stock 7, margen Bs.10 y caja Bs.80 cuadrada');
    }
  } finally {
    for(const url of testImages)await require('../src/modules/productos/product-images').removeProductImage(url);
    if (identity?.isInitialized) await identity.destroy();
    if (db?.isInitialized) await db.destroy();
    if (fixture) await fixture.end();
    if (created && /^mm_commerce_test_\d+$/.test(name)) await admin.query('DROP DATABASE '+name+' WITH (FORCE)');
    if (roleCreated && /^mm_commerce_test_rt_\d+$/.test(runtimeRole)) await admin.query('DROP ROLE '+runtimeRole);
    if (identityCreated && /^mm_commerce_test_id_\d+$/.test(identityRole)) await admin.query('DROP ROLE '+identityRole);
    await admin.end();
  }
}
main().catch(e=>{console.error(e.stack || e.message); process.exitCode=1;});
