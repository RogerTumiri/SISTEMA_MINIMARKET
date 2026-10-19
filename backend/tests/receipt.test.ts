import {test} from 'node:test';
import assert from 'node:assert/strict';
import {crearReciboPdf} from '../src/modules/ventas/recibo';

test('thermal receipt measures content, wraps long names and uses one page', async()=>{
  let previousHeight=0;
  for(const count of [1,3,50]) {
    const doc=crearReciboPdf({numero_recibo:'PRUEBA',created_at:'2026-10-18T02:22:00Z',total:count*20,
      items:Array.from({length:count},()=>({nombre_producto:'Producto de prueba con un nombre largo que debe ocupar varias líneas sin recortarse',cantidad:1,precio_unitario:20,subtotal:20})),
      pagos:[{metodo_pago:'EFECTIVO',monto:count*20}]});
    assert.ok(Math.abs(doc.page.width-80*72/25.4)<0.01);
    assert.ok(doc.page.height>previousHeight);
    if(count===1)assert.ok(doc.page.height<300,'Un producto no debe generar una tira larga vacía');
    previousHeight=doc.page.height;
    const chunks:Buffer[]=[];
    const done=new Promise<Buffer>((resolve,reject)=>{doc.on('data',c=>chunks.push(c));doc.on('end',()=>resolve(Buffer.concat(chunks)));doc.on('error',reject);});
    doc.end(); const bytes=await done;
    assert.equal((bytes.toString('latin1').match(/\/Type \/Page\b/g)||[]).length,1);
  }
});
