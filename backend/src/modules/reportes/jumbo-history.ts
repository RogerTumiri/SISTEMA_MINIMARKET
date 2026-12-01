import Joi from 'joi';
import { AppError } from '@shared/utils/AppError';
import { AppDataSource } from '@database/data-source';
import { paymentShares, METODO_SISTEMA_ANTERIOR, REGLA_SISTEMA_ANTERIOR } from './payment-shares';

export async function historicalLines(params: any) {
  const checked=Joi.object({page:Joi.number().integer().min(1),limit:Joi.number().integer().min(1).max(100),search:Joi.string().max(200).allow(''),estado:Joi.string().valid('VALIDA','PENDIENTE','RECHAZADA'),desde:Joi.string().isoDate(),hasta:Joi.string().isoDate()}).validate(params);
  if(checked.error)throw new AppError('VALIDACION','Filtros históricos inválidos',400);
  params=checked.value;
  const page = Math.max(1, Number(params.page) || 1), limit = Math.min(100, Math.max(1, Number(params.limit) || 50));
  const args: any[] = [params.desde || '1900-01-01', params.hasta || '2999-12-31', String(params.search || ''), params.estado || 'VALIDA'];
  const range = `fecha BETWEEN ($1::timestamptz AT TIME ZONE 'America/La_Paz')::date AND ($2::timestamptz AT TIME ZONE 'America/La_Paz')::date
    AND ($3='' OR codigo ILIKE '%'||$3||'%' OR descripcion ILIKE '%'||$3||'%') AND estado=$4`;
  const [count] = await AppDataSource.query('SELECT count(*)::int total FROM ventas_historicas WHERE '+range,args);
  const data = await AppDataSource.query(`SELECT id,lote_id,fila,fecha::text,codigo,descripcion,cantidad,precio_unitario,importe,costo_unitario,costo_total,
    CASE WHEN costo_total IS NOT NULL THEN importe-costo_total END ganancia_bruta,estado,validacion,
    'Historial importado de Jumbo' origen FROM ventas_historicas WHERE ${range} ORDER BY fecha DESC,fila DESC LIMIT $5 OFFSET $6`,[...args,limit,(page-1)*limit]);
  return {data,meta:{total:count.total,page,limit,totalPages:Math.ceil(count.total/limit)}};
}

export async function includeJumbo(report: any, desde: string, hasta: string, monthly: boolean) {
  const args=[desde,hasta];
  const range=`estado='VALIDA' AND fecha BETWEEN ($1::timestamptz AT TIME ZONE 'America/La_Paz')::date AND ($2::timestamptz AT TIME ZONE 'America/La_Paz')::date`;
  const products=await AppDataSource.query(`SELECT producto_id,max(codigo) codigo,max(descripcion) nombre,sum(cantidad) unidades,sum(importe) ingresos,
    sum(costo_total) costo,count(*)::int lineas,count(*) FILTER(WHERE costo_total IS NULL)::int sin_costo,
    coalesce(sum(importe) FILTER(WHERE costo_total IS NULL),0) ingresos_sin_costo FROM ventas_historicas WHERE ${range} GROUP BY producto_id`,args);
  const series=await AppDataSource.query(`SELECT to_char(fecha,$3) periodo,sum(importe) monto,count(*)::int lineas FROM ventas_historicas WHERE ${range} GROUP BY 1`,[...args,monthly?'YYYY-MM':'YYYY-MM-DD']);
  const round=(v:number)=>Math.round(v*100)/100;
  const total=round(products.reduce((s:any,p:any)=>s+Number(p.ingresos),0));
  const lines=products.reduce((s:any,p:any)=>s+p.lineas,0);
  report.historial_importado={origen:'Historial importado de Jumbo',lineas:lines,importe:total,transacciones:null,ticket_promedio:null,pagos:null,
    metodo_pago:METODO_SISTEMA_ANTERIOR,regla_metodo_pago:REGLA_SISTEMA_ANTERIOR};
  report.resumen.distribucion_pagos=paymentShares([...report.resumen.distribucion_pagos,
    {metodo:METODO_SISTEMA_ANTERIOR,origen:'SISTEMA_ANTERIOR',monto:total}]);
  report.resumen.cobrado_pos=report.resumen.monto_total;
  report.resumen.importe_historico=total;report.resumen.lineas_historicas=lines;
  report.resumen.monto_total=round(report.resumen.monto_total+total);
  report.conciliacion.alcance='Solo recibos y pagos del POS. Historial JUMBO excluido de conciliación de cobros.';
  report.conciliacion.importe_historico_sin_pago=total;
  // Pantalla, PDF y Excel reparten el mismo total: POS cobrado + sistema anterior.
  report.conciliacion.suma_distribucion_pagos=round(report.resumen.distribucion_pagos.reduce((s:number,p:any)=>s+p.monto,0));
  report.conciliacion.diferencia_distribucion=round(report.resumen.monto_total-report.conciliacion.suma_distribucion_pagos);
  const merged=new Map<string,any>(report.ventas_por_producto.map((p:any)=>[p.producto_id,{...p,costo_conocido:p.costo||0,origen:'POS'}]));
  for(const p of products){const old=merged.get(p.producto_id);const cost=Number(p.costo||0);
    const value=old||{producto_id:p.producto_id,codigo:p.codigo,nombre:p.nombre,unidad:'und',unidades:0,ingresos:0,costo_conocido:0,sin_costo:false,ingresos_sin_costo:0};
    value.unidades+=Number(p.unidades);value.ingresos=round(value.ingresos+Number(p.ingresos));value.costo_conocido=round(value.costo_conocido+cost);
    value.sin_costo=value.sin_costo||p.sin_costo>0;value.ingresos_sin_costo=round(value.ingresos_sin_costo+Number(p.ingresos_sin_costo));value.origen=old?'POS + JUMBO':'JUMBO';
    value.costo=value.sin_costo?null:value.costo_conocido;value.ganancia_bruta=value.sin_costo?null:round(value.ingresos-value.costo_conocido);
    value.margen=value.sin_costo?null:value.ingresos?round(value.ganancia_bruta/value.ingresos*100):0;merged.set(p.producto_id,value);
  }
  report.ventas_por_producto=[...merged.values()].sort((a,b)=>b.ingresos-a.ingresos);
  report.top_productos=report.ventas_por_producto.slice(0,20).map((p:any)=>({producto_id:p.producto_id,nombre:p.nombre,cantidad:p.unidades,monto:p.ingresos}));
  const g=report.ganancias;g.ingresos_productos=round(g.ingresos_productos+total);g.ventas_total=round(g.ventas_total+total);
  g.costo_conocido=round(report.ventas_por_producto.reduce((s:number,p:any)=>s+Number(p.costo_conocido||0),0));
  g.lineas_sin_costo+=products.reduce((s:number,p:any)=>s+p.sin_costo,0);g.ingresos_sin_costo=round(g.ingresos_sin_costo+products.reduce((s:number,p:any)=>s+Number(p.ingresos_sin_costo),0));
  g.costo_total=g.lineas_sin_costo?null:g.costo_conocido;g.ganancia_bruta=g.lineas_sin_costo?null:round(g.ventas_total-g.costo_conocido);g.margen_porcentaje=g.lineas_sin_costo?null:g.ventas_total?round(g.ganancia_bruta/g.ventas_total*100):0;
  const byPeriod=new Map(series.map((r:any)=>[r.periodo,r]));
  for(const bucket of report.serie){const h:any=byPeriod.get(bucket.periodo);bucket.importe_pos=bucket.monto;bucket.lineas_historicas=h?.lineas||0;bucket.importe_historico=Number(h?.monto||0);bucket.monto=round(bucket.monto+bucket.importe_historico);bucket.sin_observacion=!h&&!bucket.ventas;}
  if(g.lineas_sin_costo)report.advertencias.push('Hay ventas sin costo registrado: la ganancia de esos productos no se puede calcular.');
  return report;
}
