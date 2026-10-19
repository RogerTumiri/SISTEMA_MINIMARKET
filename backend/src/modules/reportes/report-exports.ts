import PDFDocument from 'pdfkit';
import ExcelJS from 'exceljs';
import {SalesReport, money, reportDate} from './sales-report';

const ink='#172B4D',blue='#3565DB',muted='#62738B',line='#E3E9F2',pale='#F3F6FB';
const cash=(n:any)=>'Bs. '+Number(n||0).toLocaleString('en-US',{minimumFractionDigits:2,maximumFractionDigits:2});
const period=(r:SalesReport)=>`${reportDate(r.desde)} al ${reportDate(r.hasta)}`;
const paymentName=(name:string)=>name.replace(/_/g,' ').toLowerCase().replace(/^./,c=>c.toUpperCase());

export function salesReportPdf(r:SalesReport) {
  const doc=new PDFDocument({size:'A4',margin:40,bufferPages:true});
  const w=doc.page.width-80;
  const text=(value:string,x:number,y:number,size=10,bold=false,color=ink,width=w,align:any='left')=>{
    doc.font(bold?'Helvetica-Bold':'Helvetica').fontSize(size).fillColor(color).text(value,x,y,{width,align,lineGap:2});
  };
  const section=(title:string,y:number)=>{text(title,40,y,12,true);return y+25;};
  const header=()=>{
    text(process.env.NEGOCIO_NOMBRE||'MINIMARKET',40,36,10,true,blue);
    text('Reporte de ventas',40,60,25,true);
    text(period(r),40,96,10,false,muted);
    text('BOB / Hora de Bolivia',doc.page.width-205,40,8,false,muted,165,'right');
  };
  header();
  const metrics=[['Ventas cobradas',cash(r.resumen.monto_total)],['Operaciones',String(r.resumen.total_ventas)],['Ticket promedio',cash(r.resumen.ticket_promedio)],['Ganancia bruta',cash(r.ganancias.ganancia_bruta)]];
  const card=(w-24)/4;
  metrics.forEach(([label,value],i)=>{
    const x=40+i*(card+8);doc.roundedRect(x,124,card,63,7).fill(pale);
    text(label,x+10,135,8,false,muted,card-20);text(value,x+10,155,value.length>14?11:14,true,ink,card-20);
  });
  let y=section('Evolución de ventas',211);
  text(`Importe cobrado por ${r.agrupacion}. Incluye períodos sin ventas.`,40,y-4,8,false,muted);y+=16;
  const maximum=Math.max(0,...r.serie.map(p=>p.monto)),max=maximum||1,barW=w/Math.max(1,r.serie.length);
  doc.moveTo(40,y+80).lineTo(40+w,y+80).strokeColor(line).stroke();
  r.serie.forEach((p,i)=>{
    const h=p.monto/max*72;
    if(h>0)doc.roundedRect(40+i*barW+barW*.2,y+80-h,Math.max(2,barW*.6),h,Math.min(3,h/2)).fill(blue);
    if(i%Math.max(1,Math.ceil(r.serie.length/6))===0||i===r.serie.length-1)text(p.etiqueta,Math.max(40,Math.min(505,40+(i+.5)*barW-25)),y+86,7,false,muted,50,'center');
  });
  text(`Máximo del período: ${cash(maximum)}`,40,y+109,8,false,muted);
  y+=126;
  const ensureSpace=(height:number)=>{if(y+height>doc.page.height-65){doc.addPage();header();y=128;}};
  y=section('Top 10 productos por importe',y);
  text('Producto',40,y,8,true,muted,320);text('Unidades',360,y,8,true,muted,65,'right');text('Importe',435,y,8,true,muted,120,'right');y+=19;
  if(!r.top_productos.length){text('Sin ventas completadas en este período.',40,y,10,false,muted);y+=24;}
  for(const p of r.top_productos.slice(0,10)){
    doc.font('Helvetica').fontSize(9);
    const height=Math.max(23,doc.heightOfString(p.nombre,{width:300})+10);
    ensureSpace(height);
    text(p.nombre,40,y,9,false,ink,300);text(String(money(p.cantidad)),360,y,9,false,ink,65,'right');text(cash(p.monto),435,y,9,true,ink,120,'right');
    y+=height;doc.moveTo(40,y-5).lineTo(555,y-5).strokeColor(line).stroke();
  }
  if(r.resumen.total_impuestos||r.resumen.descuentos){
    ensureSpace(40);
    text(`Importes de productos antes de ajustes globales. Descuentos: ${cash(r.resumen.descuentos)}. Impuestos históricos: ${cash(r.resumen.total_impuestos)}.`,40,y,8,false,muted);y+=32;
  }
  y+=10;
  ensureSpace(65);text('Métodos de pago',40,y,10,true);y+=19;
  for(const [method,amount] of Object.entries(r.resumen.por_metodo_pago)){
    ensureSpace(22);text(paymentName(method),40,y,9,false,muted,350);text(cash(amount),400,y,9,true,ink,155,'right');y+=18;
  }
  ensureSpace(38);text(`${r.resumen.total_anuladas} ventas anuladas excluidas de los indicadores. Ganancia bruta antes de gastos operativos.`,40,y+4,8,false,muted);y+=30;

  const ledgerHeader=()=>{
    if(y>doc.page.height-125){doc.addPage();header();y=128;}
    y=section('Detalle de ventas',y);
    doc.rect(40,y,w,24).fill(pale);
    [['Recibo / fecha',40,170],['Vendedor',218,180],['Estado',406,70],['Total',480,75]].forEach(([s,x,width])=>text(String(s),Number(x)+5,y+7,8,true,muted,Number(width)-10));
    y+=31;
  };
  ledgerHeader();
  if(!r.ventas.length){text('No hay registros en el período seleccionado.',40,y,9,false,muted);}
  for(const v of r.ventas){
    const seller=v.usuario?.nombre_completo||'Sin nombre';
    doc.font('Helvetica').fontSize(8);
    const h=Math.max(30,doc.heightOfString(seller,{width:176})+12);
    if(y+h>doc.page.height-65){doc.addPage();header();y=128;ledgerHeader();}
    text(v.numero_recibo,45,y,8,true,ink,165);
    text(new Date(v.created_at).toLocaleString('es-BO',{timeZone:'America/La_Paz',day:'2-digit',month:'2-digit',year:'numeric',hour:'2-digit',minute:'2-digit',hour12:false}),45,y+13,7,false,muted,165);
    text(seller,223,y,8,false,ink,176);text(v.estado==='COMPLETADA'?'Completada':'Anulada',411,y,7,false,muted,64);
    text(cash(v.total),480,y,8,true,ink,75,'right');y+=h;
    doc.moveTo(40,y-5).lineTo(555,y-5).strokeColor(line).stroke();
  }
  const pages=doc.bufferedPageRange();
  for(let i=0;i<pages.count;i++){
    doc.switchToPage(i);doc.page.margins.bottom=0;
    text('MiniMarket / Reporte del período seleccionado',40,doc.page.height-38,8,false,muted,400);
    text(`${i+1} / ${pages.count}`,475,doc.page.height-38,8,false,muted,80,'right');
  }
  return doc;
}

export function salesReportExcel(r:SalesReport) {
  const book=new ExcelJS.Workbook();book.creator='MiniMarket';book.calcProperties.fullCalcOnLoad=true;
  const summary=book.addWorksheet('Resumen'),detail=book.addWorksheet('Ventas');
  const currency='"Bs. "#,##0.00;[Red]("Bs. "#,##0.00);"Bs. "0.00';
  const fill=(hex:string):ExcelJS.Fill=>({type:'pattern',pattern:'solid',fgColor:{argb:hex.replace('#','')}});
  for(const sheet of [summary,detail]){
    sheet.views=[{showGridLines:false}];sheet.properties.defaultRowHeight=23;
    sheet.pageSetup={paperSize:9,orientation:sheet===detail?'landscape':'portrait',fitToPage:true,fitToWidth:1,fitToHeight:0,margins:{left:.3,right:.3,top:.4,bottom:.4,header:.2,footer:.2}};
    sheet.headerFooter.oddFooter='&LMiniMarket&R Página &P de &N';
  }
  summary.columns=Array.from({length:6},()=>({width:18}));
  detail.columns=[{width:23},{width:23},{width:33},...Array.from({length:5},()=>({width:17})),{width:19}];
  const title=(sheet:ExcelJS.Worksheet,last:string,label:string)=>{
    sheet.mergeCells(`A1:${last}1`);sheet.getCell('A1').value=label;sheet.getRow(1).height=38;
    sheet.getCell('A1').font={name:'Calibri',size:23,bold:true,color:{argb:'172B4D'}};
    sheet.mergeCells(`A2:${last}2`);sheet.getCell('A2').value=period(r);sheet.getCell('A2').font={size:11,color:{argb:'62738B'}};
    sheet.mergeCells(`A3:${last}3`);sheet.getCell('A3').value='MiniMarket · Importes en bolivianos · Hora de Bolivia';sheet.getCell('A3').font={size:10,color:{argb:'62738B'}};
  };
  title(summary,'F','Resumen de ventas');title(detail,'I','Detalle de ventas');
  const headers=['Recibo','Fecha y hora','Vendedor','Subtotal','Descuento','Impuesto\nhistórico','Total','Costo de\nproductos','Estado'];
  detail.getRow(6).values=headers;
  detail.views=[{state:'frozen',ySplit:6,xSplit:0,showGridLines:false}];
  r.ventas.forEach(v=>detail.addRow([v.numero_recibo,new Date(new Date(v.created_at).getTime()-4*3600000),v.usuario?.nombre_completo||'Sin nombre',Number(v.subtotal),Number(v.descuento_monto||0),Number(v.impuesto_monto||0),Number(v.total),money((v.items||[]).reduce((s:number,i:any)=>s+Number(i.precio_costo||0)*Number(i.cantidad),0)),v.estado]));
  const last=Math.max(7,detail.rowCount);
  detail.autoFilter=`A6:I${last}`;detail.pageSetup.printTitlesRow='1:6';
  detail.eachRow((row,index)=>{
    if(index<6)return;
    row.height=index===6?34:32;
    row.eachCell({includeEmpty:true},(cell,col)=>{
      cell.font={name:'Calibri',size:11,color:{argb:index===6?'FFFFFF':'172B4D'},bold:index===6};
      cell.fill=fill(index===6?blue:index%2===0?pale:'#FFFFFF');
      cell.alignment={vertical:'middle',wrapText:true,horizontal:index===6||col===9?'center':col>=4&&col<=8?'right':'left',indent:col===9?1:0};
      if(index>6&&col===2)cell.numFmt='dd/mm/yyyy hh:mm';
      if(index>6&&col>=4&&col<=8)cell.numFmt=currency;
    });
  });
  const range=(col:string)=>`'Ventas'!${col}7:${col}${last}`;
  const count=`COUNTIFS(${range('I')},"COMPLETADA")`,sum=`SUMIFS(${range('G')},${range('I')},"COMPLETADA")`;
  const kpis=[['A','B','Ventas cobradas',sum,r.resumen.monto_total,currency],['C','D','Operaciones',count,r.resumen.total_ventas,'0'],['E','F','Ticket promedio','IF(C6=0,0,A6/C6)',r.resumen.ticket_promedio,currency]];
  for(const [start,end,label,formula,result,format] of kpis){
    summary.mergeCells(`${start}5:${end}5`);summary.mergeCells(`${start}6:${end}6`);
    summary.getCell(`${start}5`).value=String(label);summary.getCell(`${start}5`).font={size:11,color:{argb:'62738B'}};
    const value=summary.getCell(`${start}6`);value.value={formula:String(formula),result:Number(result)};value.numFmt=String(format);value.font={size:21,bold:true,color:{argb:'3565DB'}};
    for(const row of [5,6])for(let col=Number(summary.getCell(`${start}${row}`).col);col<=Number(summary.getCell(`${end}${row}`).col);col++)summary.getCell(row,col).fill=fill(pale);
  }
  summary.getRow(6).height=38;
  summary.mergeCells('A8:F8');summary.getCell('A8').value=`Indicadores de ventas completadas. ${r.resumen.total_anuladas} anuladas excluidas.`;
  summary.mergeCells('A9:F9');summary.getCell('A9').value='Los impuestos históricos se conservan en el detalle de cada venta.';
  for(const row of [8,9])summary.getCell(`A${row}`).font={size:10,color:{argb:'62738B'}};
  summary.mergeCells('A11:F11');summary.getCell('A11').value='Productos con mayores ventas';summary.getCell('A11').font={size:14,bold:true,color:{argb:'172B4D'}};
  summary.mergeCells('A12:C12');summary.getCell('A12').value='Producto';summary.getCell('D12').value='Unidades';summary.mergeCells('E12:F12');summary.getCell('E12').value='Importe de productos';
  let row=13;
  for(const p of r.top_productos.slice(0,10)){
    summary.mergeCells(`A${row}:C${row}`);summary.getCell(`A${row}`).value=p.nombre;summary.getCell(`A${row}`).alignment={wrapText:true,vertical:'middle'};
    summary.getRow(row).height=Math.max(32,Math.ceil(p.nombre.length/48)*16+8);summary.getCell(`D${row}`).value=p.cantidad;summary.getCell(`D${row}`).numFmt=Number.isInteger(p.cantidad)?'#,##0':'#,##0.00';
    summary.mergeCells(`E${row}:F${row}`);summary.getCell(`E${row}`).value=p.monto;summary.getCell(`E${row}`).numFmt=currency;
    row++;
  }
  if(!r.top_productos.length){summary.mergeCells(`A${row}:F${row}`);summary.getCell(`A${row++}`).value='Sin ventas completadas en este período.';}
  row+=2;summary.mergeCells(`A${row}:F${row}`);summary.getCell(`A${row}`).value='Métodos de pago';summary.getCell(`A${row++}`).font={size:14,bold:true,color:{argb:'172B4D'}};
  for(const [method,amount] of Object.entries(r.resumen.por_metodo_pago)){
    summary.mergeCells(`A${row}:D${row}`);summary.getCell(`A${row}`).value=paymentName(method);
    summary.mergeCells(`E${row}:F${row}`);summary.getCell(`E${row}`).value=amount;summary.getCell(`E${row++}`).numFmt=currency;
  }
  summary.getRow(12).eachCell(c=>{c.fill=fill(blue);c.font={bold:true,color:{argb:'FFFFFF'},size:11};c.alignment={vertical:'middle'};});summary.getRow(12).height=28;
  summary.eachRow((sheetRow,index)=>sheetRow.eachCell(c=>{
    c.font={name:'Calibri',size:11,color:{argb:'172B4D'},...c.font};
    c.alignment={vertical:'middle',...c.alignment};
    if(index>=13&&index<13+Math.min(10,r.top_productos.length))c.fill=fill(index%2===1?pale:'#FFFFFF');
  }));
  summary.views=[{showGridLines:false,state:'frozen',ySplit:3}];
  return book;
}
