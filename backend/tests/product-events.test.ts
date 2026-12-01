import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import request from 'supertest';
import {ProductosController} from '../src/modules/productos/productos.controller';
import {ProductosService} from '../src/modules/productos/productos.service';
import * as socket from '../src/shared/websocket/socket.server';
import {AppError} from '../src/shared/utils/AppError';
import {errorHandler} from '../src/shared/middleware/errorHandler.middleware';

test('successful product edits notify only the authenticated branch after response; failures do not',async()=>{
  const events:any[]=[];
  let fail=false;
  const emit=mock.method(socket,'emitToBranch',async(...args:any[])=>{events.push(args);});
  const update=mock.method(ProductosService.prototype,'actualizar',async()=>{
    assert.equal(events.length,0);
    if(fail)throw new AppError('VALIDACION','No guardar',400);
    return {id:'product',imagen_url:'/uploads/img/photo.webp'} as any;
  });
  try {
    const app=express();app.use(express.json());app.set('io',{});
    app.use((req:any,_res,next)=>{req.user={id:'admin',empresaId:'company',sucursalId:'branch'};next();});
    app.put('/productos/:id',new ProductosController().actualizar);app.use(errorHandler);
    await request(app).put('/productos/product').send({nombre:'Pepsi'}).expect(200);
    assert.equal(events.length,1);
    assert.deepEqual(events[0].slice(1),['company:branch','producto.actualizado',{producto_id:'product'}]);
    events.length=0;fail=true;
    await request(app).put('/productos/product').send({nombre:'Pepsi'}).expect(400);
    assert.equal(events.length,0);
  } finally {emit.mock.restore();update.mock.restore();}
});
