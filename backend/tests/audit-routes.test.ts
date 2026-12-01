import {test} from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import request from 'supertest';
import {IdentityDataSource} from '../src/database/data-source';
import * as reader from '../src/modules/auditoria/audit-reader';
import * as auditing from '../src/modules/auditoria/audit';
import routes from '../src/modules/auditoria/auditoria.routes';
import {errorHandler} from '../src/shared/middleware/errorHandler.middleware';

test('audit options are for one store and pagination reports an actual next page',async t=>{
  t.mock.method(IdentityDataSource,'query',async(sql:string)=>sql.includes('FROM usuarios')?[]:[{id:'session'}]);
  t.mock.method(auditing,'audit',async()=>{});
  let count=101;
  const database:any={query:async()=>Array.from({length:count},(_,index)=>({
    secuencia:String(200-index),hash:'hash',hash_anterior:'previous',
    event_text:JSON.stringify({accion:'VENTAS_INSERT',usuario_id:null,sucursal_id:'historical-id',payload:{resultado:'ACEPTADO'}}),
  }))};
  t.mock.method(reader,'auditReader',async()=>database);
  const app=express();
  app.use(express.json());
  app.use((req:any,_res,next)=>{req.user={id:'auditor',rol:'AUDITOR_GENERAL',sessionId:'session',empresaId:'00000000-0000-4000-8000-000000000001'};next();});
  app.use('/auditoria',routes);app.use(errorHandler);
  const options=await request(app).get('/auditoria/opciones').expect(200);
  assert.deepEqual(options.body.data,{usuarios:[]});
  const first=await request(app).get('/auditoria?resultado=RECHAZADO&accion=PASSWORD').expect(200);
  assert.equal(first.body.data.length,100);
  assert.equal(first.body.meta.hasNextPage,true);
  assert.equal(first.body.data[0].sucursal,undefined);
  assert.equal(first.body.data[0].event.sucursal_id,'historical-id','Signed history is preserved');
  count=100;
  const last=await request(app).get('/auditoria?before=100').expect(200);
  assert.equal(last.body.meta.hasNextPage,false);
  await request(app).get('/auditoria?sucursal=00000000-0000-4000-8000-000000000001').expect(400);
  await request(app).get('/auditoria?desde=2026-11-04&hasta=2026-11-01').expect(400);
});
