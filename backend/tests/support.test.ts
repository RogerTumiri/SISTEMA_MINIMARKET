import {test} from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import request from 'supertest';
import nodemailer from 'nodemailer';
import axios from 'axios';
import {DatabaseConnection} from '../src/database/data-source';
import {requestContext} from '../src/modules/auditoria/audit';
import * as identity from '../src/shared/middleware/authenticate.middleware';
import {errorHandler} from '../src/shared/middleware/errorHandler.middleware';
import {supportSchema,supportTicket} from '../src/modules/soporte/soporte.routes';
import {supportContact} from '../src/config/support';

const valid={categoria:'PROBLEMA_TECNICO',prioridad:'ALTA',asunto:'No carga productos',
  descripcion:'Al abrir Productos desde el celular aparece un error de tiempo de espera.',telefono:'71936088',
  tecnico:{modulo:'Productos',navegador:'Chrome Android',pantalla:'390 x 844'},extra:'ignorado'};

function env(t:any,values:Record<string,string|undefined>){
  const previous={...process.env};
  for(const [k,v] of Object.entries(values)){if(v===undefined)delete process.env[k];else process.env[k]=v;}
  t.after(()=>{for(const k of Object.keys(values)){if(previous[k]===undefined)delete process.env[k];else process.env[k]=previous[k];}});
}
function app(user:any={id:'00000000-0000-4000-8000-000000000001',rol:'VENDEDOR',sucursalId:'00000000-0000-4000-8000-000000000002'}){
  const a=express();a.use(express.json());
  a.use((req:any,_res,next)=>{req.user=user;requestContext.run({requestId:'00000000-0000-4000-8000-0000000000aa'} as any,next);});
  a.use('/soporte',require('../src/modules/soporte/soporte.routes').default);a.use(errorHandler);return a;
}

test('la solicitud de soporte valida categoría, asunto y descripción y descarta campos desconocidos',()=>{
  const ok=supportSchema.validate(valid);
  assert.equal(ok.error,undefined);
  assert.equal((ok.value as any).extra,undefined);
  assert.ok(supportSchema.validate({...valid,categoria:'OTRA'}).error);
  assert.ok(supportSchema.validate({...valid,asunto:'abc'}).error);
  assert.ok(supportSchema.validate({...valid,descripcion:'corta'}).error);
  assert.ok(supportSchema.validate({...valid,telefono:'<script>'}).error);
  assert.match(supportTicket(new Date('2026-11-27T23:30:00Z')),/^SOP-20261127-[0-9A-F]{6}$/);
});

test('el contacto usa los datos del responsable y admite configuración por entorno',t=>{
  env(t,{SOPORTE_CORREO:undefined,SOPORTE_TELEFONO:undefined,SOPORTE_RESPONSABLE:undefined});
  assert.deepEqual(supportContact(),{responsable:'Roger Tumiri Quispe',correo:'rogertumiri8@gmail.com',telefono:'71936088',whatsapp:'59171936088'});
  process.env.SOPORTE_TELEFONO='+591 700-00000';process.env.SOPORTE_CORREO='soporte@example.com';
  assert.equal(supportContact().correo,'soporte@example.com');
  assert.equal(supportContact().whatsapp,'59170000000');
});

test('sin cuenta remitente la solicitud responde 503 sin consultar la base',async t=>{
  env(t,{SMTP_HOST:'smtp.example.invalid',SMTP_USER:'tu_email@gmail.com',SMTP_PASS:'x'});
  const query=t.mock.method(DatabaseConnection,'query',async()=>{throw new Error('no debe consultar');});
  const contacto=await request(app()).get('/soporte/contacto').expect(200);
  assert.equal(contacto.body.data.envio_correo_disponible,false);
  assert.equal(contacto.body.data.manual.disponible,true);
  const r=await request(app()).post('/soporte/solicitudes').send(valid).expect(503);
  assert.equal(r.body.error.code,'CORREO_NO_DISPONIBLE');
  assert.equal(query.mock.callCount(),0);
});

test('la solicitud llega al soporte con respuesta al usuario, acuse y auditoría; el HTML se escapa',async t=>{
  env(t,{SMTP_HOST:'smtp.example.invalid',SMTP_USER:'sender@example.com',SMTP_PASS:'test-only',SOPORTE_CORREO:undefined});
  const sent:any[]=[],audits:any[]=[];
  t.mock.method(nodemailer,'createTransport',()=>({close:()=>{},sendMail:async(m:any)=>{sent.push(m);return {accepted:[m.to],rejected:[]};}}) as any);
  t.mock.method(DatabaseConnection,'query',async()=>[{nombre_completo:'Ana <b>Pérez</b>',username:'ana',email:'ana@example.com',rol:'VENDEDOR',sucursal:'Central',empresa:'JUMBO'}]);
  t.mock.method(DatabaseConnection.manager,'query',async(sql:string,args:any[])=>{if(sql.includes('audit_outbox'))audits.push(args);return [];});
  const r=await request(app()).post('/soporte/solicitudes').send({...valid,asunto:'Error <script>alert(1)</script>'}).expect(201);
  assert.match(r.body.data.ticket,/^SOP-\d{8}-[0-9A-F]{6}$/);
  assert.equal(r.body.data.acuse,true);
  assert.equal(sent.length,2);
  assert.equal(sent[0].to,'rogertumiri8@gmail.com');
  assert.equal(sent[0].replyTo,'ana@example.com');
  assert.ok(sent[0].subject.includes(r.body.data.ticket));
  assert.ok(!sent[0].html.includes('<script>'));
  assert.ok(sent[0].html.includes('&lt;script&gt;'));
  assert.ok(sent[0].html.includes('Ana &lt;b&gt;Pérez&lt;/b&gt;'));
  assert.ok(sent[0].html.includes('Chrome Android'));
  assert.equal(sent[1].to,'ana@example.com');
  assert.equal(audits.length,1);
  assert.equal(audits[0][4],'SOPORTE_SOLICITUD');
});

test('el manual se descarga como PDF',async()=>{
  const r=await request(app()).get('/soporte/manual').buffer(true).parse((res,cb)=>{const c:any[]=[];res.on('data',d=>c.push(d));res.on('end',()=>cb(null,Buffer.concat(c)));}).expect(200);
  assert.match(String(r.headers['content-type']),/application\/pdf/);
  assert.match(String(r.headers['content-disposition']),/Manual_de_Usuario_PredictStock\.pdf/);
  assert.equal((r.body as Buffer).subarray(0,5).toString(),'%PDF-');
});

test('la ruta de IA no abre transacción mientras espera al servicio y audita después',async t=>{
  env(t,{IA_SERVICE_KEY:'k'.repeat(40)});
  const order:string[]=[];
  t.mock.method(identity,'authenticate',(req:any,_res:any,next:any)=>{
    req.user={id:'00000000-0000-4000-8000-000000000001',rol:'ADMINISTRADOR',empresaId:'00000000-0000-4000-8000-000000000003',sucursalId:'00000000-0000-4000-8000-000000000002'};next();});
  t.mock.method(axios,'request',async()=>{order.push('ia');await new Promise(r=>setTimeout(r,30));order.push('ia-fin');return {status:200,data:{success:true,data:[]}};});
  t.mock.method(DatabaseConnection,'transaction',async(cb:any)=>{order.push('transaccion');
    return cb({query:async(sql:string)=>sql.includes('lock_active_branch')?[{activa:true}]:(order.push(sql.includes('audit_outbox')?'auditoria':'contexto'),[])});});
  delete require.cache[require.resolve('../src/modules/ia/ia.routes')];
  const a=express();a.use((req:any,_res,next)=>requestContext.run({requestId:'00000000-0000-4000-8000-0000000000bb'} as any,next));
  a.use('/ia',require('../src/modules/ia/ia.routes').default);a.use(errorHandler);
  await request(a).get('/ia/predicciones/').expect(200);
  assert.deepEqual(order,['ia','ia-fin','transaccion','contexto','auditoria']);
});
