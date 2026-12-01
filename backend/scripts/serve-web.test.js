const { test } = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const { createWebApp, attachRealtime } = require('./serve-web');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {createHash} = require('node:crypto');

test('same-origin API preserves body and authentication; foreign origins are rejected', async t => {
  const backend = http.createServer((req, res) => {
    let body = '';
    req.on('data', chunk => body += chunk);
    req.on('end', () => {
      if(req.url.startsWith('/uploads/img/productos/'))res.setHeader('Cache-Control','public, max-age=31536000, immutable');
      res.setHeader('Content-Type', 'application/json');
      res.end(JSON.stringify({ url: req.url, body, auth: req.headers.authorization, origin: req.headers.origin }));
    });
  });
  await new Promise(resolve => backend.listen(0, '127.0.0.1', resolve));
  const web = createWebApp({ backendPort: backend.address().port }).listen(0, '127.0.0.1');
  await new Promise(resolve => web.once('listening', resolve));
  t.after(() => { web.closeAllConnections(); web.close(); backend.closeAllConnections(); backend.close(); });
  const base = `http://127.0.0.1:${web.address().port}`;
  const response = await fetch(base + '/api/v1/example?q=1', {
    method: 'POST', headers: { Origin: base, Authorization: 'Bearer test-only', 'Content-Type': 'application/json' }, body: '{"cantidad":2}',
  });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.match((await fetch(base+'/uploads/img/productos/test.webp')).headers.get('cache-control'),/immutable/);
  assert.deepEqual(await response.json(), { url: '/api/v1/example?q=1', body: '{"cantidad":2}', auth: 'Bearer test-only' });
  assert.equal((await fetch(base + '/api/v1/example', { headers: { Origin: 'https://unrelated.example' } })).status, 403);
  for(const hostname of ['localhost.attacker.invalid','127.0.0.1.attacker.invalid']) {
    assert.equal((await fetch(base+'/api/v1/example',{headers:{Origin:`http://${hostname}:${web.address().port}`}})).status,403);
  }
  assert.equal((await fetch(base + '/missing.js')).status, 404);
  assert.equal((await fetch(base + '/dashboard')).status, 200);
  const health = await (await fetch(base + '/health-local')).json();
  assert.equal(health.service, 'minimarket-web');
});

test('same-origin websocket forwards Socket.IO business events',async t=>{
  const {Server}=require('socket.io');const WS=require('ws');
  const backend=http.createServer();const io=new Server(backend);
  io.on('connection',socket=>socket.emit('venta.nueva',{id:'isolated-sale'}));
  await new Promise(resolve=>backend.listen(0,'127.0.0.1',resolve));
  const web=attachRealtime(http.createServer(createWebApp({backendPort:backend.address().port})),backend.address().port);
  await new Promise(resolve=>web.listen(0,'127.0.0.1',resolve));
  const origin=`http://127.0.0.1:${web.address().port}`;
  const ws=new WS(origin.replace('http:','ws:')+'/socket.io/?EIO=4&transport=websocket',{origin});
  t.after(()=>{ws.terminate();io.close();web.closeAllConnections();web.close();backend.close();});
  await new Promise((resolve,reject)=>{
    const timeout=setTimeout(()=>reject(new Error('No se recibió venta.nueva')),4000);
    ws.on('error',reject);
    ws.on('message',raw=>{const data=raw.toString();if(data.startsWith('0'))ws.send('40');if(data.startsWith('42')){clearTimeout(timeout);assert.deepEqual(JSON.parse(data.slice(2)),['venta.nueva',{id:'isolated-sale'}]);resolve();}});
  });
});

test('Android download remains unavailable until its artifact and checksum match',async t=>{
  const folder=fs.mkdtempSync(path.join(os.tmpdir(),'minimarket-apk-test-'));
  const apk=path.join(folder,'MiniMarket-Pro.apk');
  const metadata=path.join(folder,'release.json');
  const web=createWebApp({downloadRoot:folder}).listen(0,'127.0.0.1');
  await new Promise(resolve=>web.once('listening',resolve));
  t.after(()=>{web.closeAllConnections();web.close();for(const file of [apk,metadata])if(fs.existsSync(file))fs.unlinkSync(file);fs.rmdirSync(folder);});
  const base=`http://127.0.0.1:${web.address().port}`;
  assert.equal((await(await fetch(base+'/downloads/android')).json()).android,null);
  assert.equal((await fetch(base+'/downloads/minimarket.apk')).status,404);
  const bytes=Buffer.from('PK-isolated-test-data');
  fs.writeFileSync(apk,bytes);
  fs.writeFileSync(metadata,JSON.stringify({bytes:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex'),serverUrl:'http://192.168.9.154:8080'}));
  assert.equal((await(await fetch(base+'/downloads/android')).json()).android.url,'/downloads/minimarket.apk');
  const response=await fetch(base+'/downloads/minimarket.apk');
  assert.equal(response.status,200);
  assert.match(response.headers.get('content-disposition'),/attachment.*PredictStock.apk/);
  assert.deepEqual(Buffer.from(await response.arrayBuffer()),bytes);
  fs.writeFileSync(apk,'modified-test-data-with-different-size');
  assert.equal((await(await fetch(base+'/downloads/android')).json()).android,null);
  assert.equal((await fetch(base+'/downloads/minimarket.apk')).status,404);
});
