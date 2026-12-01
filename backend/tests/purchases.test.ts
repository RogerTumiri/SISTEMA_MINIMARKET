import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import request from 'supertest';
import {randomUUID} from 'crypto';
import * as identity from '../src/shared/middleware/authenticate.middleware';
import {databaseScope} from '../src/database/request-scope';
import {Producto} from '../src/database/entities/producto.entity';
import {Proveedor} from '../src/database/entities/proveedor.entity';
import {UnidadMedida} from '../src/database/entities/unidad-medida.entity';
import {Compra} from '../src/database/entities/compra.entity';
import {CompraItem} from '../src/database/entities/compra-item.entity';
import {MovimientoInventario} from '../src/database/entities/movimiento-inventario.entity';
import {lineSubtotalCents,centsToDecimal,milliToDecimal,toCents,toMilli,requiresWholeQuantity} from '../src/modules/compras/purchase-rules';

const ids={soda:randomUUID(),rice:randomUUID(),off:randomUUID(),missing:randomUUID(),supplier:randomUUID(),oldSupplier:randomUUID()};

// In-memory stand-in for the request transaction. Saving a movement mimics the
// PostgreSQL trigger that writes productos.stock_actual; a failed transaction
// restores the previous state like a rollback.
class FakeManager {
  products=new Map<string,any>([
    [ids.soda,{id:ids.soda,nombre:'Gaseosa 2L',activo:true,stock_actual:'10.000',precio_compra:'5.00',costo_promedio:'5.0000',ultimo_costo:'5.0000',precio_venta:'9.00',unidad_medida_id:1}],
    [ids.rice,{id:ids.rice,nombre:'Arroz a granel',activo:true,stock_actual:'0.000',precio_compra:'0.00',costo_promedio:null,ultimo_costo:null,precio_venta:'12.00',unidad_medida_id:2}],
    [ids.off,{id:ids.off,nombre:'Descontinuado',activo:false,stock_actual:'3.000',precio_compra:'2.00',precio_venta:'4.00',unidad_medida_id:1}],
  ]);
  suppliers=new Map<string,any>([[ids.supplier,{id:ids.supplier,activo:true}],[ids.oldSupplier,{id:ids.oldSupplier,activo:false}]]);
  units=new Map<number,any>([[1,{id:1,nombre:'Unidad',simbolo:'und'}],[2,{id:2,nombre:'Kilogramo',simbolo:'kg'}]]);
  compras:any[]=[];movements:any[]=[];lots:any[][]=[];productUpdates:any[]=[];
  private state(){return JSON.stringify({p:[...this.products],c:this.compras,m:this.movements,l:this.lots,a:[...this.lotAvailable]});}
  private restore(s:string){const v=JSON.parse(s);this.products=new Map(v.p);this.compras=v.c;this.movements=v.m;this.lots=v.l;this.lotAvailable=new Map(v.a);}
  async transaction(cb:(m:any)=>Promise<any>){const before=this.state();try{return await cb(this);}catch(e){this.restore(before);throw e;}}
  async findOne(entity:any,opts:any){
    const id=opts.where.id;
    const source:Map<any,any>|null=entity===Producto?this.products:entity===Proveedor?this.suppliers:entity===UnidadMedida?this.units:null;
    if(source){const row=source.get(id);return row?{...row}:null;}
    if(entity===Compra){const row=this.compras.find(c=>c.id===id);return row?{...row}:null;}
    throw new Error('findOne no simulado');
  }
  async find(entity:any,opts:any){
    if(entity!==CompraItem)throw new Error('find no simulado');
    return this.compras.find(c=>c.id===opts.where.compra_id)!.items.map((i:any)=>({...i})).sort((a:any,b:any)=>a.producto_id.localeCompare(b.producto_id));
  }
  create(_entity:any,obj:any){return {...obj};}
  async save(entity:any,obj:any){
    if(entity===Compra){const saved={...obj,items:obj.items.map((i:any)=>({...i,id:randomUUID(),compra_id:obj.id}))};this.compras.push(saved);return saved;}
    if(entity===MovimientoInventario){
      const product=this.products.get(obj.producto_id)!;
      assert.equal(product.stock_actual,obj.stock_anterior,'el movimiento parte del stock vigente');
      product.stock_actual=obj.stock_resultante;this.movements.push(obj);return obj;
    }
    throw new Error('save no simulado');
  }
  async update(entity:any,id:string,patch:any){
    if(entity===Producto){this.productUpdates.push({id,...patch});Object.assign(this.products.get(id)!,patch);return;}
    if(entity===Compra){Object.assign(this.compras.find(c=>c.id===id)!,patch);return;}
    throw new Error('update no simulado');
  }
  lotAvailable=new Map<string,string>();
  async query(sql:string,params:any[]){
    if(/INSERT INTO lotes/.test(sql)){
      this.lots.push(params);
      const item=this.compras.flatMap(c=>c.items).find((i:any)=>i.id===params[0]);
      this.lotAvailable.set(params[0],item.cantidad);return [];
    }
    if(/FROM lotes WHERE compra_item_id/.test(sql))return [{disponible:this.lotAvailable.get(params[0])||'0'}];
    if(/FROM compra_items ci JOIN compras c/.test(sql)){
      const previous=this.compras.filter(c=>c.estado==='CONFIRMADA'&&c.id!==params[1]).flatMap(c=>c.items).filter((i:any)=>i.producto_id===params[0]);
      return previous.slice(-1);
    }
    throw new Error('query no simulada: '+sql.slice(0,60));
  }
}

function setup(){
  const db=new FakeManager();
  const auth=mock.method(identity,'authenticate',(req:any,_res:any,next:any)=>{
    req.user={id:'admin-1',rol:req.headers['x-test-role']||'ADMINISTRADOR',empresaId:'e',sucursalId:'s'};next();
  });
  delete require.cache[require.resolve('../src/modules/compras/compras.routes')];
  const router=require('../src/modules/compras/compras.routes').default;
  const {errorHandler}=require('../src/shared/middleware/errorHandler.middleware');
  const app=express();app.use(express.json());
  app.use((_req,_res,next)=>databaseScope.run(db as any,next));
  app.use('/compras',router);app.use(errorHandler);
  return {db,app,restore:()=>auth.mock.restore()};
}

const line=(producto_id:string,cantidad:any,precio_unitario:any,extra:any={})=>({producto_id,cantidad,precio_unitario,...extra});

test('money and quantity rules use exact decimals',()=>{
  assert.equal(centsToDecimal(lineSubtotalCents(toMilli(1.5),toCents(12.35))),'18.53');
  assert.equal(centsToDecimal(toCents(0.1)+toCents(0.2)),'0.30');
  assert.equal(milliToDecimal(toMilli(0.005)),'0.005');
  assert.equal(centsToDecimal(0n),'0.00');
  assert.equal(requiresWholeQuantity({simbolo:'und'}),true);
  assert.equal(requiresWholeQuantity({simbolo:'kg'}),false);
});

test('purchase with the automatic cost updates stock, movement, lot and server total',async()=>{
  const {db,app,restore}=setup();
  try{
    const r=await request(app).post('/compras').send({proveedor_id:ids.supplier,estado:'CONFIRMADA',items:[line(ids.soda,12,5)]}).expect(201);
    assert.equal(r.body.data.total,'60.00');
    assert.equal(r.body.data.items[0].subtotal,'60.00');
    assert.equal(db.products.get(ids.soda).stock_actual,'22.000');
    assert.equal(db.products.get(ids.soda).precio_compra,'5.00');
    assert.equal(db.movements.length,1);
    assert.equal(db.movements[0].tipo_movimiento,'COMPRA');
    assert.equal(db.movements[0].precio_costo,'5.00');
    assert.equal(db.lots.length,1);
    assert.equal(db.products.get(ids.soda).precio_venta,'9.00','el precio de venta no cambia');
    assert.equal(db.productUpdates.length,0,'mismo costo: no se reescribe el producto');
  }finally{restore();}
});

test('edited cost becomes the reference purchase price (rule A)',async()=>{
  const {db,app,restore}=setup();
  try{
    const r=await request(app).post('/compras').send({estado:'CONFIRMADA',items:[line(ids.soda,10,6.5)]}).expect(201);
    assert.equal(r.body.data.items[0].precio_unitario,'6.50');
    assert.equal(r.body.data.total,'65.00');
    assert.equal(db.products.get(ids.soda).precio_compra,'6.50');
    // Último costo 6,50; promedio ponderado: (10×5,00 + 10×6,50) / 20 = 5,75.
    assert.deepEqual(db.productUpdates,[{id:ids.soda,precio_compra:'6.50',ultimo_costo:'6.5000',costo_promedio:'5.7500'}]);
    assert.equal(db.products.get(ids.soda).stock_actual,'20.000');
  }finally{restore();}
});

test('several lines, fractional units and two lots of one product accumulate exactly',async()=>{
  const {db,app,restore}=setup();
  try{
    const r=await request(app).post('/compras').send({estado:'CONFIRMADA',items:[
      line(ids.rice,1.5,12.35),
      line(ids.soda,5,4,{lote_codigo:'A'}),
      line(ids.soda,5,6,{lote_codigo:'B'}),
    ]}).expect(201);
    assert.equal(r.body.data.total,'68.53');
    assert.equal(db.products.get(ids.rice).stock_actual,'1.500');
    assert.equal(db.products.get(ids.rice).precio_compra,'12.35');
    assert.equal(db.products.get(ids.soda).stock_actual,'20.000');
    assert.equal(db.products.get(ids.soda).precio_compra,'6.00','gana el último costo registrado');
    assert.deepEqual(db.movements.filter(m=>m.producto_id===ids.soda).map(m=>m.precio_costo),['4.00','6.00']);
    // (10×5 + 5×4)/15 = 4,6667 → (15×4,6667 + 5×6)/20 = 5,0000
    assert.equal(db.products.get(ids.soda).costo_promedio,'5.0000');
    assert.equal(db.products.get(ids.rice).costo_promedio,'12.3500','sin costo previo: toma el de la compra');
    assert.equal(db.movements.length,3);
    assert.equal(db.lots.length,3);
  }finally{restore();}
});

test('draft keeps stock untouched until the approved purchase is received',async()=>{
  const {db,app,restore}=setup();
  try{
    const r=await request(app).post('/compras').send({estado:'BORRADOR',items:[line(ids.soda,4,7)]}).expect(201);
    assert.equal(db.products.get(ids.soda).stock_actual,'10.000');
    assert.equal(db.movements.length,0);
    db.compras[0].estado='APROBADA';
    await request(app).post(`/compras/${r.body.data.id}/recibir`).send({}).expect(200);
    assert.equal(db.products.get(ids.soda).stock_actual,'14.000');
    assert.equal(db.products.get(ids.soda).precio_compra,'7.00');
    assert.equal(db.compras[0].estado,'CONFIRMADA');
    await request(app).post(`/compras/${r.body.data.id}/recibir`).send({}).expect(409);
    assert.equal(db.movements.length,1,'no se recibe dos veces');
  }finally{restore();}
});

test('API rejects invalid purchases and writes nothing',async()=>{
  const {db,app,restore}=setup();
  try{
    const cases:[any,number,RegExp?][]=[
      [{items:[line(ids.soda,0,5)]},400,/mayor que cero/],
      [{items:[line(ids.soda,-2,5)]},400,/mayor que cero/],
      [{items:[line(ids.soda,1,-1)]},400,/negativo/],
      [{items:[line(ids.soda,1,1.234)]},400,/2 decimales/],
      [{items:[line(ids.rice,1.0005,1)]},400,/3 decimales/],
      [{items:[line(ids.soda,1.5,5)]},400,/unidades enteras/],
      [{items:[line(ids.soda,'5',5)]},400,/número/],
      [{items:[line(ids.soda,1,100000.01)]},400,/superar/],
      [{items:[line(ids.missing,1,5)]},404],
      [{items:[line(ids.off,1,5)]},400,/desactivado/],
      [{items:[line(ids.soda,1,5)],total:1},400,/calcula el servidor/],
      [{items:[line(ids.soda,1,5,{subtotal:0.01})]},400,/calcula el servidor/],
      [{items:[line(ids.soda,1,5),line(ids.soda,2,5)]},400,/más de una vez/],
      [{proveedor_id:ids.oldSupplier,items:[line(ids.soda,1,5)]},400,/proveedor/i],
      [{proveedor_id:ids.missing,items:[line(ids.soda,1,5)]},400,/proveedor/i],
      [{items:[]},400,/al menos un producto/],
      [{items:[line(ids.soda,3,5),line(ids.off,1,5)]},400,/desactivado/],
    ];
    for(const [body,status,message] of cases){
      const r=await request(app).post('/compras').send({estado:'CONFIRMADA',...body});
      assert.equal(r.status,status,JSON.stringify(body));
      if(message)assert.match(r.body.error.message,message,JSON.stringify(body));
    }
    assert.equal(db.compras.length,0);
    assert.equal(db.movements.length,0);
    assert.equal(db.lots.length,0);
    assert.equal(db.products.get(ids.soda).stock_actual,'10.000');
    assert.equal(db.products.get(ids.soda).precio_compra,'5.00');
  }finally{restore();}
});

test('seller cannot register or receive purchases',async()=>{
  const {db,app,restore}=setup();
  try{
    const r=await request(app).post('/compras').set('x-test-role','VENDEDOR').send({estado:'CONFIRMADA',items:[line(ids.soda,1,5)]});
    assert.equal(r.status,403);
    assert.equal(r.body.error.code,'SIN_PERMISOS');
    await request(app).post(`/compras/${randomUUID()}/recibir`).set('x-test-role','VENDEDOR').send({}).expect(403);
    assert.equal(db.compras.length,0);
    assert.equal(db.movements.length,0);
  }finally{restore();}
});

const pack=(producto_id:string,presentacion_cantidad:any,unidades_por_presentacion:any,costo_presentacion:any,extra:any={})=>
  ({producto_id,presentacion_nombre:'Paquete',presentacion_cantidad,unidades_por_presentacion,costo_presentacion,...extra});

test('purchase by presentation converts packs to base units and unit cost',async()=>{
  const {db,app,restore}=setup();
  try{
    // 2 paquetes de 12 botellas a Bs. 60 cada uno → 24 botellas a Bs. 5 por unidad.
    const r=await request(app).post('/compras').send({estado:'CONFIRMADA',items:[pack(ids.soda,2,12,60)]}).expect(201);
    const item=r.body.data.items[0];
    assert.equal(item.cantidad,'24.000');assert.equal(item.costo_unitario,'5.0000');assert.equal(item.precio_unitario,'5.00');
    assert.equal(item.subtotal,'120.00');assert.equal(r.body.data.total,'120.00');
    assert.equal(item.presentacion_cantidad,'2.000');assert.equal(item.unidades_por_presentacion,'12.000');assert.equal(item.costo_presentacion,'60.00');
    assert.equal(db.products.get(ids.soda).stock_actual,'34.000','el stock sube en unidades base, no en paquetes');
    assert.equal(db.movements[0].cantidad_cambio,'24.000');
  }finally{restore();}
});

test('pack cost that does not divide evenly keeps the exact total and a 4-decimal unit cost',async()=>{
  const {db,app,restore}=setup();
  try{
    // 1 caja de 12 a Bs. 50: 4,1667 por unidad; el total sigue siendo 50,00 exacto.
    const r=await request(app).post('/compras').send({estado:'CONFIRMADA',items:[pack(ids.soda,1,12,50)]}).expect(201);
    assert.equal(r.body.data.total,'50.00');
    assert.equal(r.body.data.items[0].costo_unitario,'4.1667');
    assert.equal(db.products.get(ids.soda).ultimo_costo,'4.1667');
    // (10×5,0000 + 12×4,1667) / 22 = 4,5455
    assert.equal(db.products.get(ids.soda).costo_promedio,'4.5455');
    const bad:[any,RegExp][]=[
      [{...pack(ids.soda,1,12,50),cantidad:12},/presentación/],
      [{producto_id:ids.soda,presentacion_cantidad:1,unidades_por_presentacion:12},/presentación/],
      [pack(ids.soda,0,12,50),/mayor que cero/],
      [pack(ids.soda,1,0,50),/mayores que cero/],
      [pack(ids.soda,1,12,-1),/negativo/],
      [pack(ids.soda,1,2.5,10),/unidades enteras/],
      [{...pack(ids.soda,1,12,50),costo_unitario:0.01},/calcula el servidor/],
    ];
    for(const [item,message] of bad){
      const response=await request(app).post('/compras').send({estado:'CONFIRMADA',items:[item]});
      assert.equal(response.status,400,JSON.stringify(item));assert.match(response.body.error.message,message);
    }
    assert.equal(db.compras.length,1);
  }finally{restore();}
});

test('cancelling a received purchase compensates stock and average; sold units block it',async()=>{
  const {db,app,restore}=setup();
  try{
    const first=await request(app).post('/compras').send({estado:'CONFIRMADA',items:[pack(ids.soda,1,10,80)]}).expect(201);
    assert.equal(db.products.get(ids.soda).stock_actual,'20.000');
    assert.equal(db.products.get(ids.soda).costo_promedio,'6.5000');
    await request(app).post(`/compras/${first.body.data.id}/anular`).send({motivo:'x'}).expect(400);
    await request(app).post(`/compras/${first.body.data.id}/anular`).send({motivo:'Factura duplicada'}).expect(200);
    assert.equal(db.compras[0].estado,'ANULADA');assert.equal(db.compras[0].motivo_anulacion,'Factura duplicada');
    assert.equal(db.products.get(ids.soda).stock_actual,'10.000');
    assert.equal(db.products.get(ids.soda).costo_promedio,'5.0000','el promedio vuelve al valor previo');
    const reversal=db.movements[1];
    assert.equal(reversal.cantidad_cambio,'-10.000');assert.equal(reversal.referencia_tipo,'ANULACION_COMPRA');
    assert.match(reversal.observacion,/Factura duplicada/);
    assert.equal(db.movements.length,2,'el movimiento original se conserva');
    await request(app).post(`/compras/${first.body.data.id}/anular`).send({motivo:'Factura duplicada'}).expect(409);

    const second=await request(app).post('/compras').send({estado:'CONFIRMADA',items:[line(ids.soda,6,5)]}).expect(201);
    db.lotAvailable.set(second.body.data.items[0].id,'4.000'); // ya se vendieron 2
    const blocked=await request(app).post(`/compras/${second.body.data.id}/anular`).send({motivo:'Error de carga'}).expect(409);
    assert.equal(blocked.body.error.code,'COMPRA_CON_SALIDAS');
    assert.equal(db.products.get(ids.soda).stock_actual,'16.000');

    const draft=await request(app).post('/compras').send({estado:'BORRADOR',items:[line(ids.soda,3,5)]}).expect(201);
    await request(app).post(`/compras/${draft.body.data.id}/anular`).send({motivo:'Pedido cancelado'}).expect(200);
    assert.equal(db.products.get(ids.soda).stock_actual,'16.000','anular un borrador no mueve stock');
  }finally{restore();}
});
