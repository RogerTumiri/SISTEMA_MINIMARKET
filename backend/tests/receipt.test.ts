import {test} from 'node:test';
import assert from 'node:assert/strict';
import {crearReciboPdf, receiptPapers} from '../src/modules/ventas/recibo';
import {receiptBusiness} from '../src/modules/ventas/receipt-business';
import {inflateSync} from 'node:zlib';

test('sale and test receipts exclude legacy NIT on every paper and preserve branch identity', async()=>{
  for (const branch of ['JUMBO','Líder']) {
    const config={nombre_negocio:branch,direccion:'Av. Potosí',nit:'LEGACY-TAX-001',nit_ruc:'LEGACY-TAX-002'};
    const business=receiptBusiness(config,'David');
    assert.ok(!('nit' in business));
    assert.ok(!('nit_ruc' in business));
    for(const paper of receiptPapers) {
      // Even an older caller that still supplies the field cannot print it.
      const legacy={...business,nit:config.nit};
      const doc=crearReciboPdf({numero_recibo:'QA-NO-FISCAL',created_at:'2026-10-28T14:00:00Z',total:20,
        items:[{nombre_producto:'Producto de prueba',cantidad:1,precio_unitario:20,subtotal:20}],
        pagos:[{metodo_pago:'EFECTIVO',monto:20}]},paper,legacy);
      const chunks:Buffer[]=[];
      const bytes=new Promise<Buffer>((resolve,reject)=>{doc.on('data',c=>chunks.push(c));doc.on('end',()=>resolve(Buffer.concat(chunks)));doc.on('error',reject);});
      doc.end();
      // PDFKit's standard-font text is encoded in hex inside compressed streams.
      const streams=[...(await bytes).toString('latin1').matchAll(/stream\r?\n([\s\S]*?)\r?\nendstream/g)];
      const text=streams.flatMap(m=>[...inflateSync(Buffer.from(m[1],'latin1')).toString('latin1').matchAll(/<([a-f\d]+)>/gi)]
        .map(m=>Buffer.from(m[1],'hex').toString('latin1'))).join('');
      assert.ok(text.includes(branch.toUpperCase()),paper);
      assert.ok(text.includes('Av. Potosí'),paper);
      assert.ok(text.includes('TOTAL: Bs. 20.00'),paper);
      assert.ok(!text.includes('NIT')&&!text.includes('LEGACY-TAX'),paper);
    }
  }
});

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

test('all paper formats preserve dimensions and long receipts paginate only on sheets', async()=>{
  for(const paper of receiptPapers) {
    for(const count of [1,100]) {
      const doc=crearReciboPdf({numero_recibo:'QA-PAPER',created_at:'2026-10-21T14:00:00Z',total:count*10,
        items:Array.from({length:count},(_,i)=>({nombre_producto:`${i} Producto con nombre largo para comprobar ajuste en rollo de papel angosto`,cantidad:1,precio_unitario:10,subtotal:10})),
        pagos:[{metodo_pago:'EFECTIVO',monto:count*10}]},paper);
      const width=paper==='58mm'?58*72/25.4:paper==='80mm'?80*72/25.4:paper==='a4'?595.28:612;
      assert.ok(Math.abs(doc.page.width-width)<0.01);
      if(paper==='a4')assert.equal(doc.page.height,841.89);
      if(paper==='letter')assert.equal(doc.page.height,792);
      if(paper.endsWith('mm')&&count===1)assert.ok(doc.page.height<300);
      const chunks:Buffer[]=[];
      const done=new Promise<Buffer>((resolve,reject)=>{doc.on('data',c=>chunks.push(c));doc.on('end',()=>resolve(Buffer.concat(chunks)));doc.on('error',reject);});
      doc.end();const pdf=(await done).toString('latin1');
      const pages=(pdf.match(/\/Type \/Page\b/g)||[]).length;
      assert.ok(paper.endsWith('mm')||count===1?pages===1:pages>1,`${paper}: ${count} items, ${pages} pages`);
      assert.match(pdf,/\/PrintScaling \/None/);
    }
  }
});


test('branch profile validates margins/feed and PDF height adds only configured feed', async()=>{
  const {receiptProfile}=await import('../src/modules/ventas/receipt-profile');
  assert.equal(receiptProfile({recibo_papel:'58mm'}).paper,'58mm');
  for(const config of [{recibo_papel:'bogus'},{recibo_margen_mm:'NaN'},{recibo_margen_mm:'7'},{recibo_avance_mm:'-1'},{recibo_dialogo_directo:'yes'}] as Record<string,string>[]) {
    assert.throws(()=>receiptProfile(config), /Papel inválido/);
  }
  for (const paper of ['58mm','80mm'] as const) {
    const heights:number[]=[];
    for (const feed of [0,10]) {
      const doc=crearReciboPdf({numero_recibo:'SHORT',created_at:new Date(),total:1,items:[],pagos:[]},paper,
        {nombre:'QA',margen_mm:2,avance_mm:feed});
      heights.push(doc.page.height);
      assert.equal((doc.page.dictionary.data as any).Rotate,0);
      assert.ok(doc.page.height < 297*72/25.4);
      doc.resume(); doc.end();
    }
    assert.ok(Math.abs(heights[1]-heights[0]-10*72/25.4)<0.01);
  }
});
