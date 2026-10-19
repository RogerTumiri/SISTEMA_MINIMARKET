import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import sharp from 'sharp';
import express from 'express';
import request from 'supertest';
import {optimizeProductImage} from '../src/modules/productos/product-images';
import * as identity from '../src/shared/middleware/authenticate.middleware';
import {errorHandler} from '../src/shared/middleware/errorHandler.middleware';

test('product photos are bounded WebP with a 300px thumbnail and stripped metadata',async()=>{
  for(const [width,height] of [[2400,1600],[1200,2400],[400,400]]){
    const input=await sharp({create:{width,height,channels:3,background:'#3b6ff0'}}).jpeg({quality:95}).withMetadata().toBuffer();
    const result=await optimizeProductImage(input);
    const full=await sharp(result.full).metadata();const thumb=await sharp(result.thumbnail).metadata();
    assert.equal(full.format,'webp');assert.ok(Math.max(full.width!,full.height!)<=800);
    assert.ok(result.full.length<=150*1024);assert.ok(Math.max(thumb.width!,thumb.height!)<=300);assert.equal(full.exif,undefined);
    console.log(`IMAGE_FIXTURE ${width}x${height}: ${input.length} -> ${result.full.length} bytes; thumb ${result.thumbnail.length}`);
  }
});
test('invalid, oversized and vector uploads are rejected',async()=>{
  for(const input of [Buffer.from('not a photo'),Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"/>')]){
    await assert.rejects(()=>optimizeProductImage(input),(e:any)=>e.statusCode===400);
  }
  await assert.rejects(()=>optimizeProductImage(Buffer.alloc(5*1024*1024+1)),(e:any)=>e.statusCode===413);
});
test('seller cannot upload or delete a product photo; admin upload has a size limit',async()=>{
  let role='VENDEDOR';
  const auth=mock.method(identity,'authenticate',(req:any,_res:any,next:any)=>{req.user={id:'seller',rol:role};next();});
  try{
    const app=express();app.use('/productos',require('../src/modules/productos/productos.routes').default);app.use(errorHandler);
    await request(app).post('/productos/id/imagen').attach('imagen',Buffer.from('fake'),'x.jpg').expect(403);
    await request(app).delete('/productos/id/imagen').expect(403);
    role='ADMINISTRADOR';
    await request(app).post('/productos/id/imagen').attach('imagen',Buffer.alloc(5*1024*1024+1),'x.jpg').expect(413);
  }finally{auth.mock.restore();}
});
