import {test} from 'node:test';
import assert from 'node:assert/strict';
import {summarizeSales} from '../src/modules/reportes/sales-report';
import {salesReportExcel,salesReportPdf} from '../src/modules/reportes/report-exports';

const desde='2026-10-17T04:00:00Z',hasta='2026-10-19T03:59:59Z';
const sale=(id:number,estado='COMPLETADA')=>({numero_recibo:`REC-${id}`,created_at:'2026-10-18T02:22:00Z',estado,
  subtotal:100,descuento_monto:10,impuesto_monto:0,total:90,usuario:{nombre_completo:'Vendedor de prueba'},
  items:[{producto_id:'p',nombre_producto:'Arroz',cantidad:2.5,precio_costo:20,subtotal:100}],pagos:[{metodo_pago:'EFECTIVO',monto:90}]});

test('report reconciles discounts, cancellations, fractional units and Bolivia midnight',()=>{
  const r=summarizeSales([sale(1),sale(2,'ANULADA')],desde,hasta);
  assert.equal(r.resumen.monto_total,90);assert.equal(r.resumen.total_anuladas,1);
  assert.equal(r.ganancias.ganancia_bruta,40);assert.equal(r.ganancias.ventas_total,90);
  assert.deepEqual(r.serie.map(p=>p.monto),[90,0]);assert.equal(r.serie[0].periodo,'2026-10-17');
  assert.equal(r.top_productos[0].cantidad,2.5);assert.equal(r.resumen.por_metodo_pago.EFECTIVO,90);
});

test('Excel includes all rows beyond UI limit, typed amounts, cached formulas and filters',async()=>{
  const r=summarizeSales(Array.from({length:130},(_,i)=>sale(i,i===0?'ANULADA':'COMPLETADA')),desde,hasta);
  const book=salesReportExcel(r),detail=book.getWorksheet('Ventas')!,summary=book.getWorksheet('Resumen')!;
  assert.equal(detail.rowCount,136);assert.equal(detail.getCell('G7').value,90);
  assert.ok(detail.getCell('B7').value instanceof Date);
  assert.equal((summary.getCell('A6').value as any).result,11610);
  assert.equal((summary.getCell('C6').value as any).result,129);
  assert.equal(detail.autoFilter,'A6:I136');
  assert.ok((await book.xlsx.writeBuffer()).byteLength>1000);
});

test('empty report has zero indicators and long PDF paginates without blank footer pages',async()=>{
  const empty=summarizeSales([],desde,hasta);assert.equal(empty.resumen.ticket_promedio,0);
  assert.equal(empty.ganancias.margen_porcentaje,0);assert.ok(empty.serie.every(p=>p.monto===0));
  for(const count of [0,130]){
    const doc=salesReportPdf(summarizeSales(Array.from({length:count},(_,i)=>sale(i)),desde,hasta));
    const pages=doc.bufferedPageRange().count;
    assert.ok(count===0?pages===1:pages>1&&pages<15);
    const chunks:Buffer[]=[];
    const done=new Promise<Buffer>((resolve,reject)=>{doc.on('data',c=>chunks.push(c));doc.on('end',()=>resolve(Buffer.concat(chunks)));doc.on('error',reject);});
    doc.end();const data=await done;
    assert.equal((data.toString('latin1').match(/\/Type \/Page\b/g)||[]).length,pages);
  }
});
