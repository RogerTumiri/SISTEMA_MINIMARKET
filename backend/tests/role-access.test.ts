import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import request from 'supertest';
import * as identity from '../src/shared/middleware/authenticate.middleware';

test('seller receives 403 on real administrative routers before any business query',async()=>{
  // Isolate role checks from authentication/session storage. No database is used.
  const auth=mock.method(identity,'authenticate',(req:any,_res:any,next:any)=>{
    req.user={id:'isolated-seller',rol:'VENDEDOR'};next();
  });
  try{
    const app=express();
    for(const [prefix,module] of [
      ['/inventario','../src/modules/inventario/inventario.routes'],
      ['/usuarios','../src/modules/usuarios/usuarios.routes'],
      ['/compras','../src/modules/compras/compras.routes'],
      ['/reportes','../src/modules/reportes/reportes.routes'],
      ['/ia','../src/modules/ia/ia.routes'],
    ])app.use(prefix,require(module).default);
    app.use((error:any,_req:any,res:any,_next:any)=>res.status(error.statusCode||500).json({code:error.code}));
    for(const path of ['/inventario/ajustes','/usuarios','/compras','/reportes/ventas','/reportes/ganancias','/ia/sugerencias']){
      const response=await request(app).get(path);
      assert.equal(response.status,403,path);
      assert.equal(response.body.code,'SIN_PERMISOS',path);
    }
  }finally{auth.mock.restore();}
});
