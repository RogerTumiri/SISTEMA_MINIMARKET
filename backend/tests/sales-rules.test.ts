import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'crypto';
import {databaseScope} from '../src/database/request-scope';
import {Producto} from '../src/database/entities/producto.entity';
import {Caja} from '../src/database/entities/caja.entity';
import {Venta} from '../src/database/entities/venta.entity';
import {MovimientoInventario} from '../src/database/entities/movimiento-inventario.entity';
import {VentasService} from '../src/modules/ventas/ventas.service';
import {
  toCents,toMilli,toE4,e4ToDecimal,centsToDecimal,unitCostE4,weightedAverageE4,reverseAverageE4,costAmountCents,lineAmountCents,productLabel,
} from '../src/shared/utils/costing';

const ids={soda:randomUUID(),rice:randomUUID(),nocost:randomUUID(),pack:randomUUID()};

// Sustituto en memoria de la transacción de la petición. Guardar un movimiento
// imita el trigger de PostgreSQL que escribe productos.stock_actual; si la
// transacción falla se restaura el estado, igual que un ROLLBACK.
class FakeSales {
  products=new Map<string,any>([
    [ids.soda,{id:ids.soda,nombre:'Gaseosa',presentacion:'2 L',codigo_barras:'7790001',activo:true,stock_actual:'10.000',precio_venta:'9.00',precio_compra:'4.17',costo_promedio:'4.1667'}],
    [ids.rice,{id:ids.rice,nombre:'Arroz a granel',presentacion:null,activo:true,stock_actual:'5.000',precio_venta:'12.00',precio_compra:'8.00',costo_promedio:'8.0000'}],
    [ids.nocost,{id:ids.nocost,nombre:'Producto nuevo',presentacion:null,activo:true,stock_actual:'3.000',precio_venta:'5.00',precio_compra:'0.00',costo_promedio:null}],
  ]);
  packs=new Map<string,any>([[ids.pack,{id:ids.pack,producto_id:ids.soda,nombre:'Paquete x6',unidades:'6.000',precio_venta:'50.00'}]]);
  sales:any[]=[];movements:any[]=[];sequence=0;
  getRepository(entity:any){
    if(entity===Caja)return {findOne:async()=>({id:'caja-1',estado:'ABIERTA'})};
    if(entity===Venta)return {findOne:async({where}:any)=>this.sales.find(s=>s.clave_idempotencia===where.clave_idempotencia)||null};
    return {};
  }
  async transaction(cb:(m:any)=>Promise<any>){
    const before=JSON.stringify({p:[...this.products],s:this.sales,m:this.movements,q:this.sequence});
    try{return await cb(this);}catch(e){const v=JSON.parse(before);this.products=new Map(v.p);this.sales=v.s;this.movements=v.m;this.sequence=v.q;throw e;}
  }
  async query(sql:string,params:any[]=[]){
    if(/pg_advisory_xact_lock/.test(sql))return [];
    if(/metodos_pago_habilitados/.test(sql))return [{metodo:'EFECTIVO'},{metodo:'QR'}];
    if(/producto_presentaciones/.test(sql)){const pack=this.packs.get(params[0]);return pack&&pack.producto_id===params[1]?[pack]:[];}
    if(/nextval/.test(sql))return [{value:++this.sequence}];
    throw new Error('query no simulada: '+sql.slice(0,50));
  }
  async findOne(entity:any,opts:any){
    if(entity===Caja)return {id:'caja-1'};
    if(entity===Producto){const row=this.products.get(opts.where.id);return row&&row.activo?{...row}:null;}
    throw new Error('findOne no simulado');
  }
  create(_entity:any,obj:any){return {...obj};}
  async save(entity:any,obj:any){
    if(entity===MovimientoInventario){
      const product=this.products.get(obj.producto_id)!;
      assert.equal(product.stock_actual,obj.stock_anterior,'el movimiento parte del stock vigente');
      product.stock_actual=obj.stock_resultante;this.movements.push(obj);return obj;
    }
    if(entity===Venta){const saved={...obj,created_at:new Date()};this.sales.push(saved);return saved;}
    throw new Error('save no simulado');
  }
}
const sell=(db:FakeSales,items:any[],pagos:any[],key?:string)=>
  databaseScope.run(db as any,()=>new VentasService().crearVenta(items,pagos,'seller-1',0,undefined,key));
const cash=(monto:number)=>[{metodo_pago:'EFECTIVO',monto}];

test('costos exactos: paquete a unidad, promedio ponderado y reversión',()=>{
  // 2 paquetes de 12 a Bs. 60 → 24 unidades a Bs. 5,0000.
  assert.equal(e4ToDecimal(unitCostE4(toCents(120),toMilli(24))),'5.0000');
  assert.equal(e4ToDecimal(unitCostE4(toCents(50),toMilli(12))),'4.1667');
  // 10 a 5,00 + 10 a 6,50 → 5,75; sin existencias previas manda el costo recibido.
  assert.equal(e4ToDecimal(weightedAverageE4(toMilli(10),toE4(5),toMilli(10),toE4(6.5))),'5.7500');
  assert.equal(e4ToDecimal(weightedAverageE4(0n,toE4(9),toMilli(4),toE4(3))),'3.0000');
  assert.equal(e4ToDecimal(weightedAverageE4(toMilli(7),null,toMilli(4),toE4(3))),'3.0000');
  assert.equal(e4ToDecimal(reverseAverageE4(toMilli(20),toE4(5.75),toMilli(10),toE4(6.5))!),'5.0000');
  assert.equal(reverseAverageE4(toMilli(10),toE4(5),toMilli(10),toE4(5)),toE4(5),'sin existencias conserva el promedio');
  assert.equal(centsToDecimal(costAmountCents(toMilli(12),toE4(4.1667))),'50.00');
  assert.equal(centsToDecimal(lineAmountCents(toMilli(2.5),toCents(12.35))),'30.88');
  assert.equal(productLabel({nombre:'Coca-Cola',presentacion:'2 L'}),'Coca-Cola 2 L');
  assert.equal(productLabel({nombre:'Galleta',presentacion:null}),'Galleta');
});

test('venta por unidad guarda precio cobrado y costo promedio aplicado; el efectivo da cambio',async()=>{
  const db=new FakeSales();
  const sale:any=await sell(db,[{producto_id:ids.soda,cantidad:3}],cash(50));
  assert.equal(sale.total,'27.00');assert.equal(sale.vuelto,23);
  assert.deepEqual(sale.pagos,[{metodo_pago:'EFECTIVO',monto:'27.00',referencia:undefined}]);
  const item=sale.items[0];
  assert.equal(item.nombre_producto,'Gaseosa 2 L','el recibo distingue el tamaño');
  assert.equal(item.cantidad,'3.000');assert.equal(item.precio_unitario,'9.00');assert.equal(item.subtotal,'27.00');
  assert.equal(item.costo_unitario,'4.1667');assert.equal(item.precio_costo,'4.17');
  assert.equal(db.products.get(ids.soda).stock_actual,'7.000');
  // Un cambio posterior de precio o costo no altera la venta ya registrada.
  Object.assign(db.products.get(ids.soda),{precio_venta:'15.00',costo_promedio:'9.9999'});
  assert.equal(db.sales[0].items[0].precio_unitario,'9.00');assert.equal(db.sales[0].items[0].costo_unitario,'4.1667');
});

test('paquete completo descuenta su equivalencia en unidades base',async()=>{
  const db=new FakeSales();
  const sale:any=await sell(db,[{producto_id:ids.soda,presentacion_id:ids.pack,cantidad:1},{producto_id:ids.soda,cantidad:2}],cash(68));
  assert.equal(sale.total,'68.00','1 paquete a 50 + 2 unidades a 9');
  const pack=sale.items.find((i:any)=>i.presentacion_id),unit=sale.items.find((i:any)=>!i.presentacion_id);
  assert.equal(pack.cantidad,'6.000');assert.equal(pack.presentacion_cantidad,'1.000');assert.equal(pack.unidades_por_presentacion,'6.000');
  assert.equal(pack.precio_presentacion,'50.00');assert.equal(pack.subtotal,'50.00');assert.equal(pack.precio_unitario,'8.33');
  assert.equal(unit.cantidad,'2.000');
  assert.equal(db.products.get(ids.soda).stock_actual,'2.000','10 − 6 − 2');
  assert.deepEqual(db.movements.map(m=>m.cantidad_cambio).sort(),['-2.000','-6.000']);
  await assert.rejects(()=>sell(db,[{producto_id:ids.rice,presentacion_id:ids.pack,cantidad:1}],cash(50)),(e:any)=>e.code==='PRESENTACION_NO_ENCONTRADA');
});

test('el stock se comprueba de nuevo al cobrar y una venta rechazada no escribe nada',async()=>{
  const db=new FakeSales();
  // 2 paquetes (12 unidades) con 10 en existencia.
  await assert.rejects(()=>sell(db,[{producto_id:ids.soda,presentacion_id:ids.pack,cantidad:2}],cash(100)),(e:any)=>e.code==='STOCK_INSUFICIENTE'&&e.details.disponible===10);
  // La segunda línea falla: la primera (ya descontada) se revierte con la transacción.
  await assert.rejects(()=>sell(db,[{producto_id:ids.rice,cantidad:2},{producto_id:ids.soda,cantidad:11}],cash(500)),(e:any)=>e.code==='STOCK_INSUFICIENTE');
  assert.equal(db.products.get(ids.rice).stock_actual,'5.000');assert.equal(db.products.get(ids.soda).stock_actual,'10.000');
  assert.equal(db.sales.length,0);assert.equal(db.movements.length,0);assert.equal(db.sequence,0);
  await assert.rejects(()=>sell(db,[{producto_id:ids.soda,cantidad:1}],cash(5)),(e:any)=>e.code==='PAGO_INVALIDO');
  await assert.rejects(()=>sell(db,[{producto_id:ids.soda,cantidad:1}],[{metodo_pago:'QR',monto:20}]),(e:any)=>e.code==='PAGO_INVALIDO','el QR no admite excedente');
  await assert.rejects(()=>sell(db,[{producto_id:ids.soda,cantidad:1}],[{metodo_pago:'TARJETA_DEBITO',monto:9}]),(e:any)=>e.code==='PAGO_INVALIDO');
  assert.equal(db.sales.length,0);
});

test('doble clic o reintento con la misma clave registra una sola venta',async()=>{
  const db=new FakeSales(),key=randomUUID();
  const first:any=await sell(db,[{producto_id:ids.soda,cantidad:2}],cash(18),key);
  const second:any=await sell(db,[{producto_id:ids.soda,cantidad:2}],cash(18),key);
  assert.equal(first.duplicada,false);assert.equal(second.duplicada,true);
  assert.equal(second.numero_recibo,first.numero_recibo);
  assert.equal(db.sales.length,1);assert.equal(db.movements.length,1);
  assert.equal(db.products.get(ids.soda).stock_actual,'8.000','el stock sale una sola vez');
  // Otra clave es otra venta.
  await sell(db,[{producto_id:ids.soda,cantidad:1}],cash(9),randomUUID());
  assert.equal(db.sales.length,2);
});

test('producto sin costo registrado: la venta no inventa un costo',async()=>{
  const db=new FakeSales();
  const sale:any=await sell(db,[{producto_id:ids.nocost,cantidad:1}],[{metodo_pago:'QR',monto:5}]);
  assert.equal(sale.items[0].costo_unitario,null);assert.equal(sale.items[0].precio_costo,'0.00');
  assert.equal(db.movements[0].precio_costo,undefined);
  assert.deepEqual(sale.pagos,[{metodo_pago:'QR',monto:'5.00',referencia:undefined}]);
});
