import {AppDataSource} from '@database/data-source';
import {Venta} from '@database/entities/venta.entity';

export const money = (value: any) => Math.round(Number(value || 0) * 100) / 100;
export const localDay = (date: string | Date) => new Date(new Date(date).getTime()-4*3600000).toISOString().slice(0,10);
export const reportDate = (date: string | Date) => new Date(date).toLocaleDateString('es-BO',{timeZone:'America/La_Paz',day:'2-digit',month:'2-digit',year:'numeric'});

export function summarizeSales(ventas: any[], desde: string, hasta: string) {
  const completed=ventas.filter(v=>v.estado==='COMPLETADA');
  const amount=money(completed.reduce((s,v)=>s+Number(v.total),0));
  const subtotal=money(completed.reduce((s,v)=>s+Number(v.subtotal),0));
  const discounts=money(completed.reduce((s,v)=>s+Number(v.descuento_monto || 0),0));
  const taxes=money(completed.reduce((s,v)=>s+Number(v.impuesto_monto || 0),0));
  const cost=money(completed.reduce((s,v)=>s+(v.items||[]).reduce((n:number,i:any)=>n+Number(i.precio_costo||0)*Number(i.cantidad),0),0));
  const products=new Map<string,{nombre:string;cantidad:number;monto:number}>();
  const payments:Record<string,number>={};
  const monthly=(new Date(hasta).getTime()-new Date(desde).getTime())/86400000>31;
  const buckets=new Map<string,number>();
  const start=localDay(desde),end=localDay(hasta);
  const cursor=new Date((monthly?start.slice(0,7)+'-01':start)+'T12:00:00Z');
  while(cursor.toISOString().slice(0,10)<=end && buckets.size<400) {
    buckets.set(cursor.toISOString().slice(0,monthly?7:10),0);
    if(monthly)cursor.setUTCMonth(cursor.getUTCMonth()+1);else cursor.setUTCDate(cursor.getUTCDate()+1);
  }
  for(const sale of completed) {
    const key=localDay(sale.created_at).slice(0,monthly?7:10);
    buckets.set(key,money((buckets.get(key)||0)+Number(sale.total)));
    for(const p of sale.pagos||[])payments[p.metodo_pago]=money((payments[p.metodo_pago]||0)+Number(p.monto));
    for(const i of sale.items||[]) {
      const product=products.get(i.producto_id)||{nombre:i.nombre_producto,cantidad:0,monto:0};
      product.cantidad+=Number(i.cantidad);product.monto=money(product.monto+Number(i.subtotal));products.set(i.producto_id,product);
    }
  }
  const net=money(subtotal-discounts),profit=money(net-cost);
  return {desde,hasta,ventas,
    resumen:{total_ventas:completed.length,total_anuladas:ventas.filter(v=>v.estado==='ANULADA').length,monto_total:amount,
      ticket_promedio:completed.length?money(amount/completed.length):0,subtotal,descuentos:discounts,total_impuestos:taxes,por_metodo_pago:payments},
    ganancias:{ventas_total:net,costo_total:cost,ganancia_bruta:profit,margen_porcentaje:net?money(profit/net*100):0},
    top_productos:[...products.entries()].map(([producto_id,p])=>({producto_id,...p})).sort((a,b)=>b.monto-a.monto),
    agrupacion:monthly?'mes':'día',
    serie:[...buckets].sort(([a],[b])=>a.localeCompare(b)).map(([periodo,monto])=>({periodo,monto,
      etiqueta:new Date((monthly?periodo+'-01':periodo)+'T12:00:00Z').toLocaleDateString('es-BO',monthly?{month:'short',year:'2-digit',timeZone:'UTC'}:{day:'2-digit',month:'short',timeZone:'UTC'})})),
  };
}

export async function loadSalesReport(desde:string,hasta:string) {
  const ventas=await AppDataSource.getRepository(Venta).createQueryBuilder('v')
    .leftJoinAndSelect('v.items','i').leftJoinAndSelect('v.pagos','p').leftJoinAndSelect('v.usuario','u')
    .where('v.created_at BETWEEN :desde AND :hasta',{desde,hasta}).orderBy('v.created_at','DESC').getMany();
  return summarizeSales(ventas,desde,hasta);
}
export type SalesReport=ReturnType<typeof summarizeSales>;
