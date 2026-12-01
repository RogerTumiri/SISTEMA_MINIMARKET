const clean=v=>String(v??'').normalize('NFC').trim().replace(/\s+/g,' ');
const nameKey=v=>clean(v).normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
function decimal(v){
 if(v===null||v===undefined||clean(v)==='')return null;
 if(typeof v==='number')return Number.isFinite(v)?v:null;
 const s=clean(v);if(!/^[+-]?\d+(?:[.,]\d+)?$/.test(s))return null;
 const n=Number(s.replace(',','.'));return Number.isFinite(n)?n:null;
}
function day(v){
 if(v instanceof Date)return Number.isFinite(v.getTime())?v.toISOString().slice(0,10):null;
 const s=clean(v);let iso=s;
 if(/^\d{2}\/\d{2}\/\d{4}$/.test(s))iso=s.slice(6)+'-'+s.slice(3,5)+'-'+s.slice(0,2);
 if(!/^\d{4}-\d{2}-\d{2}$/.test(iso))return null;
 const d=new Date(iso+'T00:00:00Z');return Number.isFinite(d.getTime())&&d.toISOString().slice(0,10)===iso?iso:null;
}
function parseRows(input,products=[]){
 const rows=input.map(({fila,values:v})=>{
  const codigo=clean(v[0]),descripcion=clean(v[1]);const cantidad=decimal(v[2]),precio_unitario=decimal(v[3]),importe=decimal(v[4]);
  const costo_unitario=decimal(v[5]),sourceCost=decimal(v[6]),fecha=day(v[7]);const reasons=[];
  if(!codigo||codigo.length>200)reasons.push('CODIGO_INVALIDO');
  if(!fecha)reasons.push('FECHA_INVALIDA');
  if(cantidad===null||cantidad<=0)reasons.push('CANTIDAD_INVALIDA');
  if(precio_unitario===null||precio_unitario<0)reasons.push('PRECIO_INVALIDO');
  if(importe===null||importe<0)reasons.push('TOTAL_INVALIDO');
  const rejected=reasons.length>0;
  if(!rejected&&Math.abs(Math.round(cantidad*precio_unitario*100)-Math.round(importe*100))>0)reasons.push('TOTAL_NO_CONCILIA');
  let costo_total=null;
  if(costo_unitario!==null&&costo_unitario>=0){
   if(sourceCost!==null&&sourceCost>=0&&Math.abs(Math.round(cantidad*costo_unitario*100)-Math.round(sourceCost*100))===0)costo_total=sourceCost;
   else if(sourceCost===null)costo_total=Math.round(cantidad*costo_unitario*100)/100;
   else reasons.push('COSTO_NO_CONCILIA');
  }else if(v[5]!=null&&clean(v[5])!=='')reasons.push('COSTO_INVALIDO');
  return {fila,original:v,estado:rejected?'RECHAZADA':'VALIDA',validacion:reasons,codigo,descripcion,cantidad,precio_unitario,importe,costo_unitario:costo_unitario!==null&&costo_unitario>=0?costo_unitario:null,costo_total,fecha};
 });
 const codes=new Map(),names=new Map();
 for(const r of rows){if(!codes.has(r.codigo))codes.set(r.codigo,new Map());if(r.descripcion){codes.get(r.codigo).set(nameKey(r.descripcion),r.descripcion);if(!names.has(nameKey(r.descripcion)))names.set(nameKey(r.descripcion),new Set());names.get(nameKey(r.descripcion)).add(r.codigo);}}
 const catalog=[],conflicts=[];
 for(const [code,labels] of codes){
  const reasons=[];const label=[...labels.values()][0];
  if(labels.size!==1)reasons.push(labels.size?'NOMBRES_DISTINTOS_POR_CODIGO':'SIN_DESCRIPCION_VERIFICABLE');
  if([...labels.keys()].some(k=>names.get(k).size>1))reasons.push('NOMBRE_CON_VARIOS_CODIGOS');
  const existing=products.filter(p=>p.codigo_barras===code);
  if(existing.length>1||existing.some(p=>p.deleted_at||!p.activo||!labels.has(nameKey(p.nombre))))reasons.push('CONFLICTO_CATALOGO_CODIGO');
  if(!existing.length&&products.some(p=>labels.has(nameKey(p.nombre))))reasons.push('CONFLICTO_CATALOGO_NOMBRE');
  const group=rows.filter(r=>r.codigo===code);
  if(reasons.length)conflicts.push({codigo:code,nombres:[...labels.values()],motivos:reasons,filas:group.length});
  for(const r of group){r.validacion.push(...reasons);if(r.estado!=='RECHAZADA'&&r.validacion.length)r.estado='PENDIENTE';if(!r.descripcion&&labels.size===1){r.descripcion=label;r.descripcion_recuperada=true;}r.producto_id=existing.length===1&&!reasons.length?existing[0].id:null;}
  const valid=group.filter(r=>r.estado==='VALIDA').sort((a,b)=>a.fecha.localeCompare(b.fecha)||a.fila-b.fila);
  if(valid.length)catalog.push({codigo:code,nombre:label,existente:existing[0]?.id||null,ultima:valid.at(-1)});
 }
 return {rows,catalog,conflicts};
}
module.exports={clean,nameKey,decimal,day,parseRows};
