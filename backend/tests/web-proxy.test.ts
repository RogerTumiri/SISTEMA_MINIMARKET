import {test,mock} from 'node:test';
import assert from 'node:assert/strict';
import express from 'express';
import request from 'supertest';
import http from 'http';
import {AddressInfo} from 'net';
import {applyHttpSecurity,maskIp} from '../src/config/http-security';
import {AuthService} from '../src/modules/auth/auth.service';
const {createWebApp,clientAddress}=require('../scripts/serve-web.js');

const fakeReq=(remoteAddress:string,xff?:string)=>({socket:{remoteAddress},headers:xff?{'x-forwarded-for':xff}:{}});

test('IP del cliente: Tailscale (loopback) se respeta y un equipo de la LAN no puede suplantar otra IP',()=>{
  assert.equal(clientAddress(fakeReq('::ffff:192.168.1.37')),'192.168.1.37');
  assert.equal(clientAddress(fakeReq('192.168.1.37','10.0.0.1')),'192.168.1.37','LAN con cabecera falsa');
  assert.equal(clientAddress(fakeReq('127.0.0.1','100.101.102.103')),'100.101.102.103','tailscale serve');
  assert.equal(clientAddress(fakeReq('127.0.0.1','1.2.3.4, 100.101.102.103')),'100.101.102.103','se usa el último salto');
  assert.equal(clientAddress(fakeReq('127.0.0.1','<script>')),'127.0.0.1','valor que no es IP');
  assert.equal(maskIp('192.168.1.37'),'192.168.1.x');
  assert.equal(maskIp('::ffff:100.101.102.103'),'100.101.102.x');
  assert.equal(maskIp('fd7a:115c:a1e0:ab12::1'),'fd7a:115c:a1e0:x');
});

test('servidor web: /.env, /.git y respaldos devuelven 404 y la página lleva cabeceras seguras',async()=>{
  const app=createWebApp({backendPort:9});
  for(const p of ['/.env','/.git/config','/backend/.env','/%2e%2e/backend/.env','/.last_build_id','/backup.sql','/tmp/backups/x.dump','/pubspec.yaml'])
    assert.equal((await request(app).get(p)).status,404,p);
  const page=await request(app).get('/').expect(200);
  assert.match(page.text,/flutter_bootstrap\.js/);
  assert.equal(page.headers['x-content-type-options'],'nosniff');
  assert.equal(page.headers['x-frame-options'],'DENY');
  assert.match(page.headers['content-security-policy'],/frame-ancestors 'none'/);
  assert.match(page.headers['permissions-policy'],/camera=\(self\)/);
  assert.equal(page.headers['strict-transport-security'],undefined);
  assert.equal((await request(app).post('/api/v1/auth/login').set('Origin','http://evil.example').send({})).status,403,'otro origen');
});

test('proxy → API: la API ve la IP real y el límite de login es por cliente, no global',async()=>{
  const login=mock.method(AuthService.prototype,'login',async()=>{throw Object.assign(new Error('x'),{statusCode:401,code:'CREDENCIALES_INVALIDAS'});});
  const seen:string[]=[];
  const api=express();
  applyHttpSecurity(api);
  api.use((req,_res,next)=>{seen.push(req.ip!);next();});
  api.use('/api/v1/auth',require('../src/modules/auth/auth.routes').default);
  api.use((e:any,_req:any,res:any,_next:any)=>res.status(e.statusCode||500).json({code:e.code}));
  const server=http.createServer(api).listen(0,'127.0.0.1');
  await new Promise(r=>server.once('listening',r));
  try{
    const web=createWebApp({backendPort:(server.address() as AddressInfo).port});
    // Dos celulares por Tailscale: llegan desde loopback con su IP en X-Forwarded-For.
    const attempt=(ip:string)=>request(web).post('/api/v1/auth/login').set('X-Forwarded-For',ip).send({username:'a',password:'Clave-mala-1'});
    for(let i=0;i<10;i++)assert.equal((await attempt('100.64.0.10')).status,401);
    assert.equal((await attempt('100.64.0.10')).status,429,'el atacante queda limitado');
    assert.equal((await attempt('100.64.0.11')).status,401,'otro dispositivo sigue pudiendo entrar');
    assert.ok(seen.includes('100.64.0.10')&&seen.includes('100.64.0.11'));
  }finally{login.mock.restore();server.close();}
});
