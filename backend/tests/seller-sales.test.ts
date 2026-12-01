import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import request from 'supertest';
import * as identity from '../src/shared/middleware/authenticate.middleware';
import {VentasService} from '../src/modules/ventas/ventas.service';

test('normal cancellation cannot turn synthetic sales into physical stock',async()=>{
  const svc=new VentasService();
  const get=mock.method(svc,'obtener',async()=>({es_simulada:true,estado:'COMPLETADA'} as any));
  try { await assert.rejects(()=>svc.anular('demo','test','admin'),(error:any)=>error.code==='VENTA_SIMULADA'); }
  finally {get.mock.restore();}
});

test('seller can list only own sales even when another seller is requested',async()=>{
  const auth=mock.method(identity,'authenticate',(req:any,_res:any,next:any)=>{
    req.user={id:'seller-one',rol:'VENDEDOR'};next();
  });
  const list=mock.method(VentasService.prototype,'listar',async(params:any)=>{
    assert.equal(params.vendedorId,'seller-one');
    return {data:[{id:'own-sale'}],meta:{total:1}} as any;
  });
  try{
    const app=express(); app.use('/ventas',require('../src/modules/ventas/ventas.routes').default);
    app.use((e:any,_req:any,res:any,_next:any)=>res.status(e.statusCode||500).json({code:e.code}));
    const result=await request(app).get('/ventas?vendedor_id=another-seller').expect(200);
    assert.equal(result.body.data[0].id,'own-sale');assert.equal(list.mock.callCount(),1);
    await request(app).post('/ventas/own-sale/anular').expect(403);
  }finally{auth.mock.restore();list.mock.restore();}
});
