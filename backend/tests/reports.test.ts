import {test} from 'node:test';
import assert from 'node:assert/strict';
import {buildSalesReport,SalesAggregates,SalesDetail,parseOrigen} from '../src/modules/reportes/sales-report';
import {salesReportExcel,salesReportPdf} from '../src/modules/reportes/report-exports';

const desde='2026-10-17T04:00:00Z',hasta='2026-10-19T03:59:59Z';
const after=new Date('2026-12-01T12:00:00Z');
const product=(over:any={})=>({producto_id:'p1',codigo:'7790001',nombre:'Gaseosa',presentacion:'2 L',nombre_vendido:'Gaseosa 2 L',unidad:'und',
  unidades:'10.000',ingresos:'90.00',costo:'41.67',lineas:4,lineas_sin_costo:0,ingresos_sin_costo:'0',...over});
const aggregates=(over:Partial<SalesAggregates>={}):SalesAggregates=>({
  totals:{ventas:4,anuladas:1,monto_anulado:'9.00',total:'90.00',subtotal:'90.00',descuentos:'0',impuestos:'0',simuladas:0,importe_simulado:'0'},
  productos:[product()],pagos:[{metodo_pago:'EFECTIVO',monto:'60.00'},{metodo_pago:'QR',monto:'30.00'}],
  serie:[{periodo:'2026-10-17',monto:'90.00',ventas:4}],conciliacion:{recibos_descuadrados:0,pagos_descuadrados:0},ventas:[],...over});
const emptyDetail:SalesDetail={lineas:[],recibos:[]};

test('indicadores: ingresos, costo de lo vendido, ganancia bruta y margen concilian',()=>{
  const r=buildSalesReport(aggregates(),desde,hasta,'real',after);
  assert.equal(r.resumen.monto_total,90);assert.equal(r.resumen.total_ventas,4);assert.equal(r.resumen.ticket_promedio,22.5);
  assert.equal(r.resumen.total_anuladas,1);assert.equal(r.resumen.monto_anulado,9,'las anuladas se informan aparte, no suman');
  assert.deepEqual(r.ganancias,{ingresos_productos:90,descuentos_globales:0,ventas_total:90,costo_total:41.67,ganancia_bruta:48.33,
    margen_porcentaje:53.7,ingresos_sin_costo:0,lineas_sin_costo:0});
  assert.deepEqual(r.ventas_por_producto,[{producto_id:'p1',codigo:'7790001',nombre:'Gaseosa 2 L',unidad:'und',unidades:10,ingresos:90,costo:41.67,
    ganancia_bruta:48.33,margen:53.7,sin_costo:false,ingresos_sin_costo:0}]);
  assert.equal(r.conciliacion.cuadra,true);
  assert.deepEqual(r.serie.map(p=>[p.periodo,p.monto]),[['2026-10-17',90],['2026-10-18',0]],'incluye días sin ventas, en hora de Bolivia');
  assert.equal(r.resumen.por_metodo_pago.QR,30);assert.equal(r.periodo.acumulado,false);assert.deepEqual(r.advertencias,[]);
});

test('descuentos globales e impuestos históricos: neto, cobrado y conciliación',()=>{
  const r=buildSalesReport(aggregates({totals:{ventas:2,anuladas:0,monto_anulado:'0',total:'98.20',subtotal:'100.00',descuentos:'10.00',impuestos:'8.20',simuladas:0,importe_simulado:'0'},
    productos:[product({ingresos:'100.00',costo:'60.00'})],pagos:[{metodo_pago:'EFECTIVO',monto:'98.20'}]}),desde,hasta,'real',after);
  assert.equal(r.ganancias.ventas_total,90,'ingresos netos = líneas − descuentos, sin impuestos');
  assert.equal(r.ganancias.ganancia_bruta,30);assert.equal(r.ganancias.margen_porcentaje,33.33);
  assert.equal(r.conciliacion.total_calculado,98.2);assert.equal(r.conciliacion.cuadra,true);
});

test('la conciliación detecta diferencias entre líneas, recibos y pagos',()=>{
  const r=buildSalesReport(aggregates({pagos:[{metodo_pago:'EFECTIVO',monto:'80.00'}],conciliacion:{recibos_descuadrados:1,pagos_descuadrados:1}}),desde,hasta,'real',after);
  assert.equal(r.conciliacion.diferencia_pagos,10);assert.equal(r.conciliacion.cuadra,false);
});

test('ganancia negativa: se explica (venta bajo costo, líneas sin costo) y no se maquilla',()=>{
  const r=buildSalesReport(aggregates({productos:[
    product({producto_id:'g',nombre:'Galleta',presentacion:null,nombre_vendido:'Galleta',ingresos:'510.00',costo:'987.47',unidades:'51'}),
    product({producto_id:'n',nombre:'Nuevo',presentacion:null,ingresos:'20.00',costo:'0',lineas_sin_costo:2,ingresos_sin_costo:'20.00'})],
    totals:{ventas:9,anuladas:0,monto_anulado:'0',total:'530.00',subtotal:'530.00',descuentos:'0',impuestos:'0',simuladas:0,importe_simulado:'0'},
    pagos:[{metodo_pago:'EFECTIVO',monto:'530.00'}]}),desde,hasta,'real',after);
  assert.equal(r.ganancias.ganancia_bruta,null);assert.equal(r.ventas_por_producto[0].ganancia_bruta,-477.47);
  assert.equal(r.ventas_por_producto[1].sin_costo,true);assert.equal(r.ganancias.ingresos_sin_costo,20);
  assert.match(r.advertencias.join(' | '),/por debajo de su costo registrado: Galleta/);
  assert.match(r.advertencias.join(' | '),/no tienen costo registrado/);
});

test('real y simulado se separan; un año sin terminar se marca como acumulado',()=>{
  assert.equal(parseOrigen(undefined),'real');assert.equal(parseOrigen('simulado'),'simulado');assert.equal(parseOrigen('x'),'real');
  const simulated=buildSalesReport(aggregates({totals:{ventas:4,anuladas:0,monto_anulado:'0',total:'90.00',subtotal:'90.00',descuentos:'0',impuestos:'0',simuladas:4,importe_simulado:'90.00'}}),desde,hasta,'simulado',after);
  assert.match(simulated.advertencias[0],/demostración/);
  const year=buildSalesReport(aggregates({serie:[{periodo:'2026-10',monto:'90.00',ventas:4}]}),'2026-01-01T04:00:00Z','2027-01-01T03:59:59Z','real',new Date('2026-11-13T15:00:00Z'));
  assert.equal(year.periodo.anual,true);assert.equal(year.periodo.anio,2026);assert.equal(year.periodo.acumulado,true);
  assert.match(year.periodo.etiqueta,/01\/01\/2026 al 31\/12\/2026 \(acumulado al 13\/11\/2026\)/);
  assert.equal(year.agrupacion,'mes');assert.equal(year.serie.length,12);assert.equal(year.serie[9].monto,90);
  const closed=buildSalesReport(aggregates(),'2025-01-01T04:00:00Z','2026-01-01T03:59:59Z','real',new Date('2026-11-13T15:00:00Z'));
  assert.equal(closed.periodo.acumulado,false);
});

test('Excel: resumen, ventas por producto, detalle de artículos y recibos',async()=>{
  const r=buildSalesReport(aggregates(),desde,hasta,'real',after);
  const detail:SalesDetail={
    lineas:Array.from({length:130},(_,i)=>({numero_recibo:`REC-${i}`,created_at:new Date('2026-10-18T02:22:00Z'),vendedor:'Vendedor de prueba',estado:'COMPLETADA',es_simulada:false,
      codigo:'7790001',producto:'Gaseosa 2 L',presentacion_venta:i===0?'1 × Paquete x6':null,cantidad:'2.000',unidad:'und',precio_unitario:'9.00',descuento_item:'0.00',
      costo_unitario:'4.1667',subtotal:'18.00',costo:'8.33'})),
    recibos:[{numero_recibo:'REC-0',created_at:new Date('2026-10-18T02:22:00Z'),vendedor:null,estado:'ANULADA',es_simulada:false,articulos:1,
      subtotal:'18.00',descuento_monto:'0',impuesto_monto:'0',total:'18.00',pagos:'EFECTIVO 18.00',motivo_anulacion:'Cliente devolvió'}]};
  const book=salesReportExcel(r,detail);
  assert.deepEqual(book.worksheets.map(w=>w.name),['Historial Jumbo','Resumen','Ventas por producto','Detalle de artículos','Recibos']);
  const products=book.getWorksheet('Ventas por producto')!,lines=book.getWorksheet('Detalle de artículos')!,receipts=book.getWorksheet('Recibos')!;
  assert.deepEqual((products.getRow(2).values as any[]).slice(1,9),['7790001','Gaseosa 2 L','und',10,90,41.67,48.33,53.7]);
  assert.equal(products.getRow(3).getCell(2).value,'Total');assert.equal(products.getRow(3).getCell(7).value,48.33);
  assert.equal(lines.rowCount,131,'todas las líneas, sin el límite de la pantalla');
  assert.equal(lines.getCell('A2').value,'REC-0');assert.ok(lines.getCell('B2').value instanceof Date);
  assert.equal(lines.getCell('H2').value,'1 × Paquete x6');assert.equal(lines.getCell('M2').value,4.1667);assert.equal(lines.getCell('N2').value,18);
  assert.equal(lines.autoFilter && (lines.autoFilter as any).to,'O131');
  assert.equal(receipts.getCell('D2').value,'ANULADA');assert.equal(receipts.getCell('L2').value,'Cliente devolvió');
  assert.match(String(book.getWorksheet('Resumen')!.getCell('A3').value),/Ventas reales/);
  const demo=salesReportExcel(buildSalesReport(aggregates({totals:{...aggregates().totals,simuladas:4,importe_simulado:'90.00'}}),desde,hasta,'simulado',after),emptyDetail);
  assert.match(String(demo.getWorksheet('Resumen')!.getCell('A3').value),/DEMOSTRACIÓN.*4 ventas simuladas/);
  assert.ok((await book.xlsx.writeBuffer()).byteLength>1000);
});

test('PDF: resumen sin páginas de recibos, también con catálogo grande o período vacío',async()=>{
  const empty=buildSalesReport(aggregates({totals:{ventas:0,anuladas:0,monto_anulado:'0',total:'0',subtotal:'0',descuentos:'0',impuestos:'0',simuladas:0,importe_simulado:'0'},
    productos:[],pagos:[],serie:[]}),desde,hasta,'real',after);
  assert.equal(empty.resumen.ticket_promedio,0);assert.equal(empty.ganancias.margen_porcentaje,0);assert.ok(empty.serie.every(p=>p.monto===0));
  const many=buildSalesReport(aggregates({productos:Array.from({length:400},(_,i)=>product({producto_id:'p'+i,nombre:'Producto '+i,ingresos:'1.00',costo:'0.50'})),
    totals:{ventas:400,anuladas:0,monto_anulado:'0',total:'400.00',subtotal:'400.00',descuentos:'0',impuestos:'0',simuladas:0,importe_simulado:'0'},
    pagos:[{metodo_pago:'EFECTIVO',monto:'400.00'}],serie:Array.from({length:12},(_,i)=>({periodo:`2026-${String(i+1).padStart(2,'0')}`,monto:'33.33',ventas:30}))}),
    '2026-01-01T04:00:00Z','2027-01-01T03:59:59Z','real',new Date('2027-02-01T00:00:00Z'));
  assert.equal(many.conciliacion.cuadra,true);
  for(const [report,min,max] of [[empty,1,1],[many,8,13]] as const){
    const doc=salesReportPdf(report);
    const pages=doc.bufferedPageRange().count;
    assert.ok(pages>=min&&pages<=max,`páginas: ${pages}`);
    const chunks:Buffer[]=[];
    const done=new Promise<Buffer>((resolve,reject)=>{doc.on('data',c=>chunks.push(c));doc.on('end',()=>resolve(Buffer.concat(chunks)));doc.on('error',reject);});
    doc.end();const data=await done;
    assert.equal((data.toString('latin1').match(/\/Type \/Page\b/g)||[]).length,pages,'sin páginas en blanco de más');
  }
});

test('métodos de pago: distribución con origen; el sistema anterior nunca aparece como QR',async()=>{
  const {paymentShares}=await import('../src/modules/reportes/payment-shares');
  const r=buildSalesReport(aggregates(),desde,hasta,'real',after);
  assert.deepEqual(r.resumen.distribucion_pagos,[
    {metodo:'EFECTIVO',origen:'POS',etiqueta:'Efectivo',monto:60,porcentaje:66.67},
    {metodo:'QR',origen:'POS',etiqueta:'QR',monto:30,porcentaje:33.33}]);
  // POS (90) + sistema anterior (310): el anterior va como efectivo, separado del POS.
  const merged=paymentShares([...r.resumen.distribucion_pagos,{metodo:'EFECTIVO',origen:'SISTEMA_ANTERIOR',monto:310}]);
  assert.deepEqual(merged.map(p=>[p.etiqueta,p.monto,p.porcentaje]),[['Efectivo · sistema anterior',310,77.5],['Efectivo',60,15],['QR',30,7.5]]);
  assert.equal(merged.filter(p=>p.origen==='SISTEMA_ANTERIOR'&&p.metodo!=='EFECTIVO').length,0);
  assert.equal(merged.reduce((s,p)=>s+p.monto,0),400);
  // Solo efectivo: la distribución muestra únicamente efectivo, y no lista métodos sin importe.
  const cash=buildSalesReport(aggregates({pagos:[{metodo_pago:'EFECTIVO',monto:'90.00'},{metodo_pago:'QR',monto:'0'}]}),desde,hasta,'real',after);
  assert.deepEqual(cash.resumen.distribucion_pagos.map(p=>[p.metodo,p.porcentaje]),[['EFECTIVO',100]]);
});

test('etiquetas: "todas" sin ventas de demostración no habla de simuladas; el PDF dice Ventas registradas',async()=>{
  const all=salesReportExcel(buildSalesReport(aggregates(),desde,hasta,'todos',after),emptyDetail);
  const note=String(all.getWorksheet('Resumen')!.getCell('A3').value);
  assert.match(note,/No hay ventas de demostración/);assert.doesNotMatch(note,/Cobrado \+ simulado|Incluye 0/);
  const resumen=all.getWorksheet('Resumen')!;
  assert.equal(resumen.getCell('A6').value,'Ventas registradas');
  const doc=salesReportPdf(buildSalesReport(aggregates(),desde,hasta,'real',after));doc.end();
});
