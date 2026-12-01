import { includeJumbo } from './jumbo-history';
import { paymentShares } from './payment-shares';
import {AppDataSource} from '@database/data-source';

export const money = (value: any) => Math.round(Number(value || 0) * 100) / 100;
export const localDay = (date: string | Date) => new Date(new Date(date).getTime()-4*3600000).toISOString().slice(0,10);
export const reportDate = (date: string | Date) => new Date(date).toLocaleDateString('es-BO',{timeZone:'America/La_Paz',day:'2-digit',month:'2-digit',year:'numeric'});

// Datos reales y de demostración nunca se mezclan salvo que se pida "todos".
export type Origen = 'real' | 'simulado' | 'todos';
export const parseOrigen = (value: unknown): Origen => value === 'simulado' || value === 'todos' ? value : 'real';
const ORIGIN_FILTER: Record<Origen, string> = { real: ' AND NOT v.es_simulada', simulado: ' AND v.es_simulada', todos: '' };
export const ORIGIN_LABEL: Record<Origen, string> = {
  real: 'Ventas reales', simulado: 'Datos de demostración (ventas simuladas, sin cobro real)', todos: 'Todas las ventas (reales y de demostración)',
};

// Costo de una línea: el costo aplicado al vender (4 decimales) o, en ventas
// anteriores, el precio de costo guardado. NULL si la línea no tenía costo.
const LINE_COST = 'round(vi.cantidad*coalesce(vi.costo_unitario,nullif(vi.precio_costo,0)),2)';

export interface SalesAggregates {
  totals: { ventas: number; anuladas: number; monto_anulado: any; total: any; subtotal: any; descuentos: any; impuestos: any; simuladas: number; importe_simulado: any };
  productos: { producto_id: string; codigo: string | null; nombre: string | null; presentacion: string | null; nombre_vendido: string; unidad: string | null;
    unidades: any; ingresos: any; costo: any; lineas: number; lineas_sin_costo: number; ingresos_sin_costo: any }[];
  pagos: { metodo_pago: string; monto: any }[];
  serie: { periodo: string; monto: any; ventas: number }[];
  conciliacion: { recibos_descuadrados: number; pagos_descuadrados: number };
  ventas: any[];
}

const sum = (rows: any[], pick: (r: any) => any) => money(rows.reduce((s, r) => s + Number(pick(r) || 0), 0));

/** Función pura: arma el reporte a partir de agregados de TODO el período filtrado. */
export function buildSalesReport(agg: SalesAggregates, desde: string, hasta: string, origen: Origen = 'real', now: Date = new Date()) {
  const t = agg.totals;
  const monthly = (new Date(hasta).getTime()-new Date(desde).getTime())/86400000 > 31;
  const start = localDay(desde), end = localDay(hasta);

  // Serie con todos los períodos, también los que no tuvieron ventas.
  const buckets = new Map<string, { monto: number; ventas: number }>();
  const cursor = new Date((monthly ? start.slice(0,7)+'-01' : start)+'T12:00:00Z');
  while (cursor.toISOString().slice(0,10) <= end && buckets.size < 400) {
    buckets.set(cursor.toISOString().slice(0, monthly ? 7 : 10), { monto: 0, ventas: 0 });
    if (monthly) cursor.setUTCMonth(cursor.getUTCMonth()+1); else cursor.setUTCDate(cursor.getUTCDate()+1);
  }
  for (const row of agg.serie) buckets.set(row.periodo, { monto: money(row.monto), ventas: Number(row.ventas) });

  const productos = agg.productos.map(p => {
    const ingresos = money(p.ingresos), costo = money(p.costo);
    const sinCosto = Number(p.lineas_sin_costo) > 0;
    const ganancia = money(ingresos - costo);
    return {
      producto_id: p.producto_id, codigo: p.codigo || '',
      nombre: p.nombre ? (p.presentacion ? `${p.nombre} ${p.presentacion}` : p.nombre) : p.nombre_vendido,
      unidad: p.unidad || '', unidades: Math.round(Number(p.unidades) * 1000) / 1000,
      ingresos, costo, ganancia_bruta: sinCosto ? null as any : ganancia, margen: sinCosto ? null as any : ingresos ? money(ganancia / ingresos * 100) : 0,
      // Con líneas sin costo registrado la ganancia de este producto está sobrestimada.
      sin_costo: sinCosto, ingresos_sin_costo: money(p.ingresos_sin_costo),
    };
  }).sort((a, b) => b.ingresos - a.ingresos || a.nombre.localeCompare(b.nombre));

  const ingresosProductos = sum(productos, p => p.ingresos);
  const costoTotal = sum(productos, p => p.costo);
  const descuentos = money(t.descuentos);
  const ingresosNetos = money(ingresosProductos - descuentos);
  const gananciaBruta = money(ingresosNetos - costoTotal);
  const cobrado = money(t.total), sumaPagos = sum(agg.pagos, p => p.monto), sumaRecibos = money(t.subtotal);
  const ingresosSinCosto = sum(productos, p => p.ingresos_sin_costo);

  const advertencias: string[] = [];
  if (origen === 'todos' && t.simuladas) advertencias.push(`Incluye ${t.simuladas} ventas simuladas (Bs. ${money(t.importe_simulado).toFixed(2)}) junto con las reales.`);
  if (origen === 'simulado') advertencias.push('Datos de demostración: no representan cobros reales ni afectan los indicadores reales.');
  if (ingresosSinCosto > 0) advertencias.push(`Bs. ${ingresosSinCosto.toFixed(2)} de ventas no tienen costo registrado: la ganancia bruta no es calculable para esos productos.`);
  const bajoCosto = productos.filter(p => p.ganancia_bruta < 0 && !p.sin_costo);
  if (bajoCosto.length) advertencias.push(`${bajoCosto.length} producto(s) se vendieron por debajo de su costo registrado: ${bajoCosto.slice(0, 5).map(p => p.nombre).join(', ')}${bajoCosto.length > 5 ? '…' : ''}. Revisa el costo de sus compras o el precio de venta.`);

  // Año o período que todavía no terminó: las cifras son un acumulado a la fecha.
  const acumulado = new Date(hasta).getTime() > now.getTime();
  const startYear = start.slice(0,4);
  const anual = start === `${startYear}-01-01` && end === `${startYear}-12-31`;
  const periodoHasta = acumulado ? now.toISOString() : hasta;

  return {
    desde, hasta, origen,
    periodo: {
      desde: reportDate(desde), hasta: reportDate(hasta), acumulado, anual, anio: anual ? Number(startYear) : null,
      etiqueta: `${reportDate(desde)} al ${reportDate(hasta)}` + (acumulado ? ` (acumulado al ${reportDate(periodoHasta)})` : ''),
    },
    resumen: {
      total_ventas: t.ventas, total_anuladas: t.anuladas, monto_anulado: money(t.monto_anulado), monto_total: cobrado,
      ventas_simuladas: t.simuladas, importe_simulado: money(t.importe_simulado),
      ticket_promedio: t.ventas ? money(cobrado / t.ventas) : 0, subtotal: sumaRecibos, descuentos, total_impuestos: money(t.impuestos),
      // Solo cobros registrados en el POS, por método.
      por_metodo_pago: Object.fromEntries(agg.pagos.map(p => [p.metodo_pago, money(p.monto)])) as Record<string, number>,
      // Lo que muestran pantalla, PDF y Excel: cada método con su origen.
      distribucion_pagos: paymentShares(agg.pagos.map(p => ({ metodo: p.metodo_pago, origen: 'POS' as const, monto: p.monto }))),
      cobrado_pos: cobrado, importe_historico: 0, lineas_historicas: 0,
    },
    // Ganancia BRUTA = ingresos netos − costo de los productos vendidos. No
    // descuenta gastos (alquiler, sueldos, servicios): no es ganancia neta.
    ganancias: {
      ingresos_productos: ingresosProductos, descuentos_globales: descuentos, ventas_total: ingresosNetos,
      costo_total: ingresosSinCosto ? null as any : costoTotal, ganancia_bruta: ingresosSinCosto ? null as any : gananciaBruta, margen_porcentaje: ingresosSinCosto ? null as any : ingresosNetos ? money(gananciaBruta / ingresosNetos * 100) : 0,
      ingresos_sin_costo: ingresosSinCosto, lineas_sin_costo: agg.productos.reduce((s, p) => s + Number(p.lineas_sin_costo), 0),
    },
    ventas_por_producto: productos,
    top_productos: productos.slice(0, 20).map(p => ({ producto_id: p.producto_id, nombre: p.nombre, cantidad: p.unidades, monto: p.ingresos })),
    agrupacion: monthly ? 'mes' : 'día',
    serie: [...buckets].sort(([a],[b]) => a.localeCompare(b)).map(([periodo, v]) => ({ periodo, monto: v.monto, ventas: v.ventas,
      etiqueta: new Date((monthly ? periodo+'-01' : periodo)+'T12:00:00Z').toLocaleDateString('es-BO', monthly ? {month:'short',year:'2-digit',timeZone:'UTC'} : {day:'2-digit',month:'short',timeZone:'UTC'})})),
    // Resumen, productos, líneas, recibos y pagos deben dar las mismas cifras.
    conciliacion: {
      ingresos_por_productos: ingresosProductos, suma_subtotales_recibos: sumaRecibos, diferencia_lineas_recibos: money(ingresosProductos - sumaRecibos),
      total_cobrado: cobrado, suma_pagos: sumaPagos, diferencia_pagos: money(cobrado - sumaPagos),
      total_calculado: money(ingresosNetos + money(t.impuestos)), diferencia_total: money(cobrado - ingresosNetos - money(t.impuestos)),
      recibos_descuadrados: agg.conciliacion.recibos_descuadrados, pagos_descuadrados: agg.conciliacion.pagos_descuadrados,
      cuadra: money(ingresosProductos - sumaRecibos) === 0 && money(cobrado - sumaPagos) === 0 && money(cobrado - ingresosNetos - money(t.impuestos)) === 0
        && !agg.conciliacion.recibos_descuadrados && !agg.conciliacion.pagos_descuadrados,
    },
    advertencias,
    ventas: agg.ventas,
  };
}
export type SalesReport = ReturnType<typeof buildSalesReport>;

// Todas las cifras se calculan en PostgreSQL sobre el período completo; la
// lista de recibos que viaja a la pantalla es solo una página.
export async function loadSalesReport(desde: string, hasta: string, origen: Origen = 'real', now: Date = new Date()) {
  const range = 'v.created_at BETWEEN $1 AND $2 AND NOT EXISTS (SELECT 1 FROM datos_demo_retirados d WHERE d.venta_id=v.id)' + ORIGIN_FILTER[origen];
  const completed = "v.estado='COMPLETADA' AND " + range;
  const monthly = (new Date(hasta).getTime()-new Date(desde).getTime())/86400000 > 31;
  const query = (sql: string, extra: any[] = []) => AppDataSource.query(sql, [desde, hasta, ...extra]);

  const totalsSql = "SELECT count(*) FILTER (WHERE v.estado='COMPLETADA')::int AS ventas,count(*) FILTER (WHERE v.estado='ANULADA')::int AS anuladas," +
    "coalesce(sum(v.total) FILTER (WHERE v.estado='ANULADA'),0) AS monto_anulado,coalesce(sum(v.total) FILTER (WHERE v.estado='COMPLETADA'),0) AS total," +
    "coalesce(sum(v.subtotal) FILTER (WHERE v.estado='COMPLETADA'),0) AS subtotal,coalesce(sum(v.descuento_monto) FILTER (WHERE v.estado='COMPLETADA'),0) AS descuentos," +
    "coalesce(sum(v.impuesto_monto) FILTER (WHERE v.estado='COMPLETADA'),0) AS impuestos," +
    "count(*) FILTER (WHERE v.estado='COMPLETADA' AND v.es_simulada)::int AS simuladas," +
    "coalesce(sum(v.total) FILTER (WHERE v.estado='COMPLETADA' AND v.es_simulada),0) AS importe_simulado FROM ventas v WHERE " + range;
  const productsSql = 'SELECT vi.producto_id,max(p.codigo_barras) AS codigo,max(p.nombre) AS nombre,max(p.presentacion) AS presentacion,' +
    'max(vi.nombre_producto) AS nombre_vendido,max(u.simbolo) AS unidad,sum(vi.cantidad) AS unidades,sum(vi.subtotal) AS ingresos,' +
    'coalesce(sum(' + LINE_COST + '),0) AS costo,count(*)::int AS lineas,count(*) FILTER (WHERE ' + LINE_COST + ' IS NULL)::int AS lineas_sin_costo,' +
    'coalesce(sum(vi.subtotal) FILTER (WHERE ' + LINE_COST + ' IS NULL),0) AS ingresos_sin_costo ' +
    'FROM venta_items vi JOIN ventas v ON v.id=vi.venta_id LEFT JOIN productos p ON p.id=vi.producto_id LEFT JOIN unidades_medida u ON u.id=p.unidad_medida_id ' +
    'WHERE ' + completed + ' GROUP BY vi.producto_id';
  const paymentsSql = 'SELECT pg.metodo_pago,sum(pg.monto) AS monto FROM pagos pg JOIN ventas v ON v.id=pg.venta_id WHERE ' + completed + ' GROUP BY 1 ORDER BY 1';
  const seriesSql = "SELECT to_char(date_trunc($3,v.created_at AT TIME ZONE 'America/La_Paz'),$4) AS periodo,sum(v.total) AS monto,count(*)::int AS ventas " +
    'FROM ventas v WHERE ' + completed + ' GROUP BY 1';
  const mismatchSql = 'SELECT (SELECT count(*)::int FROM (SELECT v.id FROM ventas v JOIN venta_items vi ON vi.venta_id=v.id WHERE ' + completed +
    ' GROUP BY v.id,v.subtotal HAVING sum(vi.subtotal)<>v.subtotal) x) AS recibos_descuadrados,' +
    '(SELECT count(*)::int FROM ventas v WHERE ' + completed + ' AND v.total<>coalesce((SELECT sum(pg.monto) FROM pagos pg WHERE pg.venta_id=v.id),0)) AS pagos_descuadrados';
  const listSql = 'SELECT v.id,v.numero_recibo,v.created_at,v.estado,v.subtotal,v.descuento_monto,v.impuesto_monto,v.total,v.es_simulada,' +
    'us.nombre_completo AS vendedor FROM ventas v LEFT JOIN usuarios us ON us.id=v.usuario_id WHERE ' + range + ' ORDER BY v.created_at DESC LIMIT 100';

  const [[totals], productos, pagos, serie, [conciliacion], ventas] = await Promise.all([
    query(totalsSql), query(productsSql), query(paymentsSql),
    query(seriesSql, [monthly ? 'month' : 'day', monthly ? 'YYYY-MM' : 'YYYY-MM-DD']), query(mismatchSql), query(listSql),
  ]);
  const report = buildSalesReport({ totals, productos, pagos, serie, conciliacion,
    ventas: ventas.map((v: any) => ({ ...v, usuario: { nombre_completo: v.vendedor } })) }, desde, hasta, origen, now);
  return origen === 'simulado' ? report : includeJumbo(report,desde,hasta,monthly);
}

export interface SalesDetail {
  lineas: { numero_recibo: string; created_at: Date; vendedor: string | null; estado: string; es_simulada: boolean; codigo: string | null; producto: string;
    presentacion_venta: string | null; cantidad: any; unidad: string | null; precio_unitario: any; descuento_item: any; costo_unitario: any; subtotal: any; costo: any }[];
  recibos: { numero_recibo: string; created_at: Date; vendedor: string | null; estado: string; es_simulada: boolean; articulos: number;
    subtotal: any; descuento_monto: any; impuesto_monto: any; total: any; pagos: string | null; motivo_anulacion: string | null }[];
}

/** Detalle completo del período para Excel: cada línea vendida con su recibo. */
export async function loadSalesDetail(desde: string, hasta: string, origen: Origen = 'real'): Promise<SalesDetail> {
  const range = 'v.created_at BETWEEN $1 AND $2 AND NOT EXISTS (SELECT 1 FROM datos_demo_retirados d WHERE d.venta_id=v.id)' + ORIGIN_FILTER[origen];
  const linesSql = 'SELECT v.numero_recibo,v.created_at,us.nombre_completo AS vendedor,v.estado,v.es_simulada,vi.codigo_barras AS codigo,vi.nombre_producto AS producto,' +
    "CASE WHEN vi.presentacion_nombre IS NOT NULL THEN trim(to_char(vi.presentacion_cantidad,'FM999999990.###'),'.')||' × '||vi.presentacion_nombre END AS presentacion_venta," +
    'vi.cantidad,u.simbolo AS unidad,vi.precio_unitario,vi.descuento_item,coalesce(vi.costo_unitario,nullif(vi.precio_costo,0)) AS costo_unitario,vi.subtotal,' + LINE_COST + ' AS costo ' +
    'FROM venta_items vi JOIN ventas v ON v.id=vi.venta_id LEFT JOIN usuarios us ON us.id=v.usuario_id LEFT JOIN productos p ON p.id=vi.producto_id ' +
    'LEFT JOIN unidades_medida u ON u.id=p.unidad_medida_id WHERE ' + range + ' ORDER BY v.created_at,v.numero_recibo,vi.nombre_producto';
  const receiptsSql = 'SELECT v.numero_recibo,v.created_at,us.nombre_completo AS vendedor,v.estado,v.es_simulada,v.subtotal,v.descuento_monto,v.impuesto_monto,v.total,v.motivo_anulacion,' +
    '(SELECT count(*)::int FROM venta_items vi WHERE vi.venta_id=v.id) AS articulos,' +
    "(SELECT string_agg(pg.metodo_pago||' '||pg.monto,', ' ORDER BY pg.metodo_pago) FROM pagos pg WHERE pg.venta_id=v.id) AS pagos " +
    'FROM ventas v LEFT JOIN usuarios us ON us.id=v.usuario_id WHERE ' + range + ' ORDER BY v.created_at,v.numero_recibo';
  const [lineas, recibos] = await Promise.all([AppDataSource.query(linesSql, [desde, hasta]), AppDataSource.query(receiptsSql, [desde, hasta])]);
  const historicas = origen === 'simulado' ? [] : await AppDataSource.query(`SELECT lote_id,fila,fecha::text,codigo,descripcion,cantidad,precio_unitario,importe,costo_unitario,costo_total,
    CASE WHEN costo_total IS NOT NULL THEN importe-costo_total END ganancia_bruta,estado,validacion FROM ventas_historicas
    WHERE fecha BETWEEN ($1::timestamptz AT TIME ZONE 'America/La_Paz')::date AND ($2::timestamptz AT TIME ZONE 'America/La_Paz')::date ORDER BY fecha,fila`,[desde,hasta]);
  return { lineas, recibos, historicas } as SalesDetail;
}
