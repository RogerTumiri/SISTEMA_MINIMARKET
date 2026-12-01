import PDFDocument from 'pdfkit';
import ExcelJS from 'exceljs';
import {SalesReport, SalesDetail, ORIGIN_LABEL, money} from './sales-report';

const ink='#172B4D',blue='#3565DB',muted='#62738B',line='#E3E9F2',pale='#F3F6FB',red='#B42318';
const cash=(n:any)=>n==null?'Desconocido':'Bs. '+Number(n||0).toLocaleString('en-US',{minimumFractionDigits:2,maximumFractionDigits:2});
const qty=(n:any)=>Number(n||0).toLocaleString('en-US',{maximumFractionDigits:3});
const pct=(n:any)=>n==null?'Desconocido':Number(n||0).toFixed(2)+' %';
// Misma distribución que la pantalla: cobros del POS + ventas del sistema anterior.
const payments=(r:SalesReport)=>(r.resumen.distribucion_pagos||[]) as {etiqueta:string;monto:number;porcentaje:number;origen:string}[];
const totalLabel=(r:SalesReport)=>r.origen==='simulado'?'Importe de demostración':'Ventas registradas';
const historic=(r:SalesReport)=>Number((r.resumen as any).importe_historico||0);
const originNote=(r:SalesReport)=>r.origen==='real'?'Ventas reales. Importes en bolivianos, hora de Bolivia.'
  :r.origen==='simulado'?`DEMOSTRACIÓN: ${ORIGIN_LABEL[r.origen]}. ${r.resumen.ventas_simuladas} ventas simuladas, sin cobro real.`
  :r.resumen.ventas_simuladas?`${ORIGIN_LABEL[r.origen]}. Incluye ${r.resumen.ventas_simuladas} ventas de demostración sin cobro real.`
  :`${ORIGIN_LABEL[r.origen]}. No hay ventas de demostración completadas en el período.`;
const title=(r:SalesReport)=>r.periodo.anual?`Resumen anual ${r.periodo.anio}`+(r.periodo.acumulado?' (acumulado)':''):'Resumen de ventas';

/**
 * PDF de resumen: período exacto, indicadores, evolución, métodos de pago,
 * productos destacados y ventas por producto. No lista recibos uno por uno
 * (ese detalle, con sus artículos, está en el Excel).
 */
export function salesReportPdf(r:SalesReport) {
  const doc=new PDFDocument({size:'A4',margin:40,bufferPages:true});
  const w=doc.page.width-80,bottom=doc.page.height-60;
  const text=(value:string,x:number,y:number,size=10,bold=false,color=ink,width=w,align:any='left')=>{
    doc.font(bold?'Helvetica-Bold':'Helvetica').fontSize(size).fillColor(color).text(value,x,y,{width,align,lineGap:2});
  };
  let y=40;
  const ensure=(height:number)=>{if(y+height>bottom){doc.addPage();y=40;}};
  const section=(name:string,note?:string)=>{ensure(60);text(name,40,y,12,true);y+=18;if(note){text(note,40,y,8,false,muted);y+=14;}y+=4;};
  const table=(columns:{label:string;width:number;align?:'left'|'right'}[],rows:string[][],emphasis?:(row:string[],i:number)=>string|undefined)=>{
    const head=()=>{
      doc.rect(40,y,w,18).fill(pale);let x=40;
      for(const c of columns){text(c.label,x+4,y+5,7.5,true,muted,c.width-8,c.align||'left');x+=c.width;}
      y+=20;
    };
    head();
    rows.forEach((row,i)=>{
      const height=Math.max(16,...row.map((cell,c)=>doc.font('Helvetica').fontSize(8).heightOfString(cell,{width:columns[c].width-8})+6));
      if(y+height>bottom){doc.addPage();y=40;head();}
      let x=40;const color=emphasis?.(row,i);
      row.forEach((cell,c)=>{text(cell,x+4,y+3,8,false,color||ink,columns[c].width-8,columns[c].align||'left');x+=columns[c].width;});
      y+=height;doc.moveTo(40,y-1).lineTo(40+w,y-1).strokeColor(line).lineWidth(.5).stroke();
    });
    y+=10;
  };

  // ── Encabezado e indicadores ──
  text('PredictStock',40,y,10,true,blue);
  text('BOB · Hora de Bolivia',doc.page.width-205,y,8,false,muted,165,'right');y+=22;
  text(title(r),40,y,23,true);y+=32;
  text('Período: '+r.periodo.etiqueta,40,y,10,false,muted);y+=15;
  text(r.origen==='real'?ORIGIN_LABEL.real:originNote(r),40,y,9,true,r.origen==='real'?muted:blue);y+=20;

  const g=r.ganancias,s=r.resumen;
  const cards:[string,string,string?][]=[
    [totalLabel(r),cash(s.monto_total)],['Tickets POS',String(s.total_ventas)],['Ticket promedio POS',cash(s.ticket_promedio)],
    ['Ventas anuladas',`${s.total_anuladas} · ${cash(s.monto_anulado)}`],
    ['Ingresos netos',cash(g.ventas_total)],['Costo de lo vendido',cash(g.costo_total)],
    ['Ganancia bruta',cash(g.ganancia_bruta),g.ganancia_bruta<0?red:undefined],['Margen bruto',pct(g.margen_porcentaje),g.margen_porcentaje<0?red:undefined],
  ];
  const cardW=(w-24)/4;
  cards.forEach(([label,value,color],i)=>{
    const x=40+(i%4)*(cardW+8),cy=y+Math.floor(i/4)*62;
    doc.roundedRect(x,cy,cardW,54,7).fill(pale);
    text(label,x+10,cy+9,8,false,muted,cardW-20);text(value,x+10,cy+26,value.length>16?10:13,true,color||ink,cardW-20);
  });
  y+=130;
  text('Ganancia bruta = ingresos netos - costo de lo vendido (antes de gastos del negocio).',40,y,8,false,muted);
  y+=14;
  if(historic(r))text(`${totalLabel(r)}: ${cash((s as any).cobrado_pos)} cobrados en el POS + ${cash(historic(r))} del sistema anterior (historial importado).`,40,y,8,false,muted),y+=12;
  y+=12;
  if(s.total_impuestos)text(`El total cobrado incluye ${cash(s.total_impuestos)} de impuestos de ventas anteriores; los ingresos netos no los incluyen.`,40,y-4,8,false,muted),y+=12;

  // ── Evolución ──
  section(`Evolución por ${r.agrupacion}`,'Importe vendido.');
  const maximum=Math.max(0,...r.serie.map(p=>p.monto)),max=maximum||1,barW=w/Math.max(1,r.serie.length);
  ensure(110);
  doc.moveTo(40,y+72).lineTo(40+w,y+72).strokeColor(line).lineWidth(1).stroke();
  r.serie.forEach((p,i)=>{
    const h=p.monto/max*66;
    if(h>0)doc.roundedRect(40+i*barW+barW*.2,y+72-h,Math.max(2,barW*.6),h,Math.min(3,h/2)).fill(blue);
    if(i%Math.max(1,Math.ceil(r.serie.length/12))===0||i===r.serie.length-1)text(p.etiqueta,Math.max(40,Math.min(505,40+(i+.5)*barW-25)),y+77,7,false,muted,50,'center');
  });
  y+=98;
  if(r.agrupacion==='mes')table([{label:'Mes',width:170},{label:'Ventas',width:110,align:'right'},{label:'Importe',width:w-280,align:'right'}],
    r.serie.map(p=>[p.etiqueta,String(p.ventas),cash(p.monto)]));

  // ── Métodos de pago ──
  const shares=payments(r);
  section('Métodos de pago',historic(r)?'Sistema anterior: '+((r as any).historial_importado?.regla_metodo_pago||''):undefined);
  if(shares.length)table([{label:'Método',width:200},{label:'Importe',width:160,align:'right'},{label:'Participación',width:w-360,align:'right'}],
    shares.map(p=>[p.etiqueta,cash(p.monto),pct(p.porcentaje)]));
  else{text('Sin pagos en el período.',40,y,9,false,muted);y+=20;}

  // ── Productos ──
  section('Productos destacados','Los 10 con mayores ingresos del período.');
  if(r.ventas_por_producto.length)table([{label:'Producto',width:w-250},{label:'Unidades',width:80,align:'right'},{label:'Ingresos',width:90,align:'right'},{label:'% del total',width:80,align:'right'}],
    r.ventas_por_producto.slice(0,10).map(p=>[p.nombre,qty(p.unidades),cash(p.ingresos),g.ingresos_productos?pct(p.ingresos/g.ingresos_productos*100):'—']));
  else{text('Sin ventas completadas en el período.',40,y,9,false,muted);y+=20;}

  if(r.ventas_por_producto.length){
    section('Ventas por producto','Una fila por producto y tamaño. Unidades en la unidad base de inventario.');
    const cols=[{label:'Código',width:72},{label:'Producto',width:w-72-58-78-78-78-52},{label:'Unidades',width:58,align:'right' as const},{label:'Ingresos',width:78,align:'right' as const},
      {label:'Costo vendido',width:78,align:'right' as const},{label:'Ganancia bruta',width:78,align:'right' as const},{label:'Margen',width:52,align:'right' as const}];
    table(cols,[...r.ventas_por_producto.map(p=>[p.codigo||'—',p.nombre+(p.sin_costo?' *':''),qty(p.unidades)+(p.unidad?' '+p.unidad:''),cash(p.ingresos),cash(p.costo),cash(p.ganancia_bruta),pct(p.margen)]),
      ['','Total',' ',cash(g.ingresos_productos),cash(g.costo_total),cash(g.lineas_sin_costo?null:money(g.ingresos_productos-g.costo_total)),g.lineas_sin_costo?'Desconocido':g.ingresos_productos?pct((g.ingresos_productos-g.costo_total)/g.ingresos_productos*100):'—']],
      (row)=>row[5].includes('-')?red:undefined);
    if(g.lineas_sin_costo){text('* Tiene ventas sin costo registrado: su ganancia es desconocida.',40,y-4,8,false,muted);y+=12;}
  }

  // ── Notas y conciliación ──
  const c=r.conciliacion;
  section('Notas y conciliación');
  const notes=[...r.advertencias,
    c.cuadra?'Los recibos y pagos cuadran.'
      :`Conciliación con diferencias: líneas vs. recibos ${cash(c.diferencia_lineas_recibos)}, cobrado vs. pagos ${cash(c.diferencia_pagos)}, recibos descuadrados ${c.recibos_descuadrados}.`,
    'El detalle de cada recibo con sus artículos está en la exportación a Excel.'];
  for(const note of notes){
    const h=doc.font('Helvetica').fontSize(8.5).heightOfString('• '+note,{width:w})+5;ensure(h);
    text('• '+note,40,y,8.5,false,note.startsWith('Conciliación con diferencias')?red:ink);y+=h;
  }

  const pages=doc.bufferedPageRange().count;
  for(let i=0;i<pages;i++){
    doc.switchToPage(i);
    // El pie va dentro del margen inferior: sin esto pdfkit agrega una hoja en blanco.
    doc.page.margins.bottom=0;
    doc.font('Helvetica').fontSize(8).fillColor(muted).text(`${title(r)} · ${r.periodo.desde} al ${r.periodo.hasta} · Página ${i+1} de ${pages}`,40,doc.page.height-38,{width:w,align:'center',lineBreak:false});
  }
  return doc;
}

const header=(sheet:ExcelJS.Worksheet,row:number,labels:string[])=>{
  const r=sheet.getRow(row);labels.forEach((label,i)=>{const cell=r.getCell(i+1);cell.value=label;cell.font={bold:true,color:{argb:'FFFFFFFF'}};
    cell.fill={type:'pattern',pattern:'solid',fgColor:{argb:'FF3565DB'}};cell.alignment={vertical:'middle',wrapText:true};});
  r.height=22;
};
const MONEY='#,##0.00',QTY='#,##0.###',COST='#,##0.0000';
const local=(date:any)=>new Date(new Date(date).getTime()-4*3600000);

/** Excel: Resumen, Ventas por producto, Detalle de artículos y Recibos. */
export function salesReportExcel(r:SalesReport,detail:SalesDetail) {
  const book=new ExcelJS.Workbook();book.creator='PredictStock';book.created=new Date();
  const history=book.addWorksheet('Historial Jumbo');
  history.columns=[{header:'Lote',key:'lote_id',width:38},{header:'Fila Excel',key:'fila',width:12},{header:'Fecha local',key:'fecha',width:14},{header:'Código',key:'codigo',width:22},{header:'Descripción',key:'descripcion',width:40},{header:'Cantidad',key:'cantidad',width:12},{header:'Precio venta histórico',key:'precio_unitario',width:22},{header:'Importe',key:'importe',width:14},{header:'Costo unitario conocido',key:'costo_unitario',width:24},{header:'Costo total conocido',key:'costo_total',width:24},{header:'Ganancia bruta conocida',key:'ganancia_bruta',width:24},{header:'Validación',key:'estado',width:16},{header:'Motivos',key:'validacion',width:40}];
  for(const row of (detail as any).historicas||[]) history.addRow({...row,validacion:JSON.stringify(row.validacion)});
  history.views=[{state:'frozen',ySplit:1}];history.autoFilter='A1:M1';
  const g=r.ganancias,s=r.resumen,c=r.conciliacion;

  // ── Resumen ──
  const summary=book.addWorksheet('Resumen');
  summary.columns=[{width:38},{width:20},{width:20},{width:20}];
  summary.getCell('A1').value=title(r);summary.getCell('A1').font={size:18,bold:true,color:{argb:'FF172B4D'}};
  summary.getCell('A2').value='Período: '+r.periodo.etiqueta;
  summary.getCell('A3').value=originNote(r);
  summary.getCell('A3').font={bold:r.origen!=='real',color:{argb:r.origen==='real'?'FF62738B':'FF3565DB'}};
  let row=5;
  const block=(name:string,rows:[string,number|string,string?][])=>{
    summary.getCell(`A${row}`).value=name;summary.getCell(`A${row}`).font={bold:true,size:12};row++;
    for(const [label,value,format] of rows){summary.getCell(`A${row}`).value=label;const cell=summary.getCell(`B${row}`);cell.value=value;if(format)cell.numFmt=format;row++;}
    row++;
  };
  block('Indicadores',[[totalLabel(r),s.monto_total,MONEY],['Cobrado en el POS',(s as any).cobrado_pos??s.monto_total,MONEY],
    ['Sistema anterior (historial importado)',historic(r),MONEY],['Tickets POS',s.total_ventas],['Ticket promedio POS',s.ticket_promedio,MONEY],
    ['Ventas anuladas (excluidas)',s.total_anuladas],['Importe anulado',s.monto_anulado,MONEY]]);
  block('Resultado bruto',[['Ingresos por productos',g.ingresos_productos,MONEY],['Descuentos globales',g.descuentos_globales,MONEY],
    ['Ingresos netos',g.ventas_total,MONEY],['Costo de los productos vendidos',g.costo_total,MONEY],['Ganancia bruta',g.ganancia_bruta,MONEY],
    ['Margen bruto (%)',g.margen_porcentaje,'0.00'],['Ventas sin costo registrado',g.ingresos_sin_costo,MONEY],['Impuestos de ventas anteriores',s.total_impuestos,MONEY]]);
  summary.getCell(`A${row-1}`).value='La ganancia bruta no descuenta gastos del negocio: no es la ganancia neta.';summary.getCell(`A${row-1}`).font={italic:true,color:{argb:'FF62738B'}};row++;
  block('Métodos de pago',payments(r).map(p=>[`${p.etiqueta} (${p.porcentaje.toFixed(2)} %)`,p.monto,MONEY] as [string,number,string]));
  if(historic(r)){summary.getCell(`A${row-1}`).value=(r as any).historial_importado?.regla_metodo_pago||'';summary.getCell(`A${row-1}`).font={italic:true,color:{argb:'FF62738B'}};row++;}
  summary.getCell(`A${row}`).value=`Evolución por ${r.agrupacion}`;summary.getCell(`A${row}`).font={bold:true,size:12};row++;
  header(summary,row,['Período','Ventas','Importe']);row++;
  for(const p of r.serie){summary.getCell(`A${row}`).value=p.etiqueta;summary.getCell(`B${row}`).value=p.ventas;const cell=summary.getCell(`C${row}`);cell.value=p.monto;cell.numFmt=MONEY;row++;}
  row++;
  block('Conciliación',[['Ingresos por productos (líneas)',c.ingresos_por_productos,MONEY],['Suma de subtotales de recibos',c.suma_subtotales_recibos,MONEY],
    ['Diferencia líneas − recibos',c.diferencia_lineas_recibos,MONEY],['Total cobrado en el POS',c.total_cobrado,MONEY],['Suma de pagos',c.suma_pagos,MONEY],
    ['Diferencia cobrado − pagos',c.diferencia_pagos,MONEY],['Recibos descuadrados',c.recibos_descuadrados],['Resultado',c.cuadra?'Todo concilia':'Hay diferencias: revisar']]);
  if(r.advertencias.length)block('Advertencias',r.advertencias.map(a=>[a,''] as [string,string]));

  // ── Ventas por producto ──
  const products=book.addWorksheet('Ventas por producto');
  products.columns=[{width:18},{width:42},{width:10},{width:13},{width:15},{width:17},{width:16},{width:11},{width:34}];
  header(products,1,['Código','Producto y tamaño','Unidad','Unidades','Ingresos','Costo de lo vendido','Ganancia bruta','Margen %','Nota']);
  for(const p of r.ventas_por_producto)products.addRow([p.codigo,p.nombre,p.unidad,p.unidades,p.ingresos,p.costo,p.ganancia_bruta,p.margen,
    p.sin_costo?'Tiene ventas sin costo registrado':p.ganancia_bruta<0?'Vendido por debajo del costo registrado':'']);
  const total=products.addRow(['','Total','', '',g.ingresos_productos,g.costo_total,g.lineas_sin_costo?null:money(g.ingresos_productos-g.costo_total),
    g.lineas_sin_costo?null:g.ingresos_productos?money((g.ingresos_productos-g.costo_total)/g.ingresos_productos*100):0,'']);
  total.font={bold:true};
  products.getColumn(4).numFmt=QTY;for(const col of [5,6,7])products.getColumn(col).numFmt=MONEY;products.getColumn(8).numFmt='0.00';
  products.views=[{state:'frozen',ySplit:1}];products.autoFilter={from:'A1',to:`I${Math.max(1,r.ventas_por_producto.length+1)}`};

  // ── Detalle de artículos: cada línea con su recibo ──
  const lines=book.addWorksheet('Detalle de artículos');
  lines.columns=[{width:17},{width:18},{width:24},{width:13},{width:11},{width:16},{width:38},{width:18},{width:11},{width:8},{width:14},{width:14},{width:14},{width:13},{width:13}];
  header(lines,1,['Recibo','Fecha','Vendedor','Estado','Origen','Código','Producto','Presentación vendida','Cantidad','Unidad','Precio unitario','Descuento unitario','Costo unitario','Subtotal','Costo']);
  for(const l of detail.lineas)lines.addRow([l.numero_recibo,local(l.created_at),l.vendedor||'Sin nombre',l.estado,l.es_simulada?'Simulada':'Real',l.codigo||'',l.producto,
    l.presentacion_venta||'',Number(l.cantidad),l.unidad||'',Number(l.precio_unitario),Number(l.descuento_item),l.costo_unitario==null?null:Number(l.costo_unitario),
    Number(l.subtotal),l.costo==null?null:Number(l.costo)]);
  lines.getColumn(2).numFmt='dd/mm/yyyy hh:mm';lines.getColumn(9).numFmt=QTY;for(const col of [11,12,14,15])lines.getColumn(col).numFmt=MONEY;lines.getColumn(13).numFmt=COST;
  lines.views=[{state:'frozen',ySplit:1}];lines.autoFilter={from:'A1',to:`O${Math.max(1,detail.lineas.length+1)}`};

  // ── Recibos ──
  const receipts=book.addWorksheet('Recibos');
  receipts.columns=[{width:17},{width:18},{width:24},{width:13},{width:11},{width:10},{width:13},{width:13},{width:12},{width:13},{width:30},{width:36}];
  header(receipts,1,['Recibo','Fecha','Vendedor','Estado','Origen','Artículos','Subtotal','Descuento','Impuesto','Total','Pagos','Motivo de anulación']);
  for(const v of detail.recibos)receipts.addRow([v.numero_recibo,local(v.created_at),v.vendedor||'Sin nombre',v.estado,v.es_simulada?'Simulada':'Real',v.articulos,
    Number(v.subtotal),Number(v.descuento_monto||0),Number(v.impuesto_monto||0),Number(v.total),v.pagos||'',v.motivo_anulacion||'']);
  receipts.getColumn(2).numFmt='dd/mm/yyyy hh:mm';for(const col of [7,8,9,10])receipts.getColumn(col).numFmt=MONEY;
  receipts.views=[{state:'frozen',ySplit:1}];receipts.autoFilter={from:'A1',to:`L${Math.max(1,detail.recibos.length+1)}`};
  return book;
}
