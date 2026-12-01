const express = require('express');
const path = require('path');
const fs = require('fs');
const http = require('http');
const https = require('https');
const { createHash } = require('crypto');
const net = require('net');

// IP real del cliente para los límites por IP y los registros de la API.
// Solo se acepta X-Forwarded-For si la conexión llega desde este mismo equipo
// (p. ej. "tailscale serve", que reenvía al 127.0.0.1:8080). Un equipo de la LAN
// que envíe esa cabecera no puede suplantar otra IP.
function safeDecode(value) { try { return decodeURIComponent(value); } catch (_) { return value; } }
function clientAddress(req) {
  const remote = String(req.socket.remoteAddress || '').replace(/^::ffff:/, '');
  if (remote === '127.0.0.1' || remote === '::1') {
    const forwarded = String(req.headers['x-forwarded-for'] || '').split(',').map(v => v.trim()).filter(Boolean);
    const last = (forwarded[forwarded.length - 1] || '').replace(/^::ffff:/, '');
    if (net.isIP(last)) return last;
  }
  return remote || '127.0.0.1';
}

function createWebApp({ root = path.resolve(__dirname, '../../frontend/build/web'), backendPort = 3001,
  downloadRoot = path.resolve(__dirname, '../../.runtime/android') } = {}) {
  if (!fs.existsSync(path.join(root, 'index.html'))) throw new Error('Compile frontend con flutter build web.');
  const app = express();
  app.disable('x-powered-by');
  app.use((_req, res, next) => {
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Referrer-Policy', 'same-origin');
    res.setHeader('X-Frame-Options', 'DENY');
    // CSP mínima que no interfiere con CanvasKit ni con la impresión de PDF
    // (iframe blob:). Una CSP completa de scripts queda pendiente de probar.
    if (!res.getHeader('Content-Security-Policy'))
      res.setHeader('Content-Security-Policy', "frame-ancestors 'none'; base-uri 'self'; form-action 'self'");
    res.setHeader('Permissions-Policy', 'camera=(self), microphone=(), geolocation=(), payment=()');
    next();
  });
  app.get('/health-local', (_req, res) => res.json({ service: 'minimarket-web', status: 'ok' }));
  const apk = path.join(downloadRoot, 'MiniMarket-Pro.apk');
  const releaseFile = path.join(downloadRoot, 'release.json');
  let cachedRelease;
  let cachedStamp;
  function androidRelease() {
    try {
      const stat = fs.statSync(apk);
      const stamp = `${stat.mtimeMs}:${stat.size}:${fs.statSync(releaseFile).mtimeMs}`;
      if (stamp === cachedStamp) return cachedRelease;
      const release = JSON.parse(fs.readFileSync(releaseFile, 'utf8').replace(/^\uFEFF/, ''));
      const server = new URL(release.serverUrl);
      if (!['http:', 'https:'].includes(server.protocol) || server.username || server.password ||
          release.bytes !== stat.size || !/^[a-f0-9]{64}$/.test(release.sha256) ||
          createHash('sha256').update(fs.readFileSync(apk)).digest('hex') !== release.sha256) return null;
      cachedStamp = stamp;
      cachedRelease = {url:'/downloads/minimarket.apk', bytes:stat.size, sha256:release.sha256, serverUrl:server.origin};
      return cachedRelease;
    } catch (_) { return null; }
  }
  app.get('/downloads/android', (_req, res) => {
    res.setHeader('Cache-Control', 'no-store');
    res.json({android:androidRelease()});
  });
  app.get('/downloads/minimarket.apk', (_req, res) => {
    if (!androidRelease()) return res.sendStatus(404);
    res.setHeader('Cache-Control', 'no-store');
    res.type('application/vnd.android.package-archive');
    res.download(apk, 'PredictStock.apk');
  });

  // El teléfono llama al mismo origen HTTPS; nunca a su propio localhost.
  // Destino fijo y solo rutas de la aplicación: no es un proxy abierto.
  app.use(['/api/v1', '/uploads', '/socket.io'], (req, res) => {
    if (req.headers.origin) {
      try {
        const originHost = new URL(req.headers.origin).host;
        const reqHost = req.headers.host;
        const isLocal = (h) => ['localhost','127.0.0.1','[::1]'].includes(new URL('http://'+h).hostname);
        if (originHost !== reqHost && !(isLocal(originHost) && isLocal(reqHost) && new URL(req.headers.origin).port === new URL("http://"+reqHost).port)) {
          return res.sendStatus(403);
        }
      } catch (_) { return res.sendStatus(403); }
    }
    const headers = { ...req.headers, host: `127.0.0.1:${backendPort}` };
    for (const key of ['origin', 'connection', 'forwarded', 'x-forwarded-for', 'x-forwarded-host', 'x-forwarded-proto']) delete headers[key];
    headers['x-forwarded-for'] = clientAddress(req);
    const upstream = http.request({ hostname: '127.0.0.1', port: backendPort,
      path: req.originalUrl, method: req.method, headers }, response => {
      res.status(response.statusCode);
      for (const [key, value] of Object.entries(response.headers)) {
        if (!['connection', 'transfer-encoding'].includes(key) && value !== undefined) res.setHeader(key, value);
      }
      if (req.originalUrl.startsWith('/uploads/')) {
        res.setHeader('Access-Control-Allow-Origin', '*');
        res.setHeader('Cross-Origin-Resource-Policy', 'cross-origin');
      }
      if(!req.originalUrl.startsWith('/uploads/img/productos/') || response.statusCode!==200)res.setHeader('Cache-Control', 'no-store');
      else res.setHeader('Cache-Control', 'public, max-age=31536000, immutable');
      response.pipe(res);
    });
    upstream.setTimeout(60000, () => upstream.destroy(new Error('API timeout')));
    upstream.on('error', () => {
      if (!res.headersSent) res.status(502).json({ success: false, error: { message: 'La API no está disponible. Revisa el servidor.' } });
      else res.destroy();
    });
    req.on('aborted', () => upstream.destroy());
    req.pipe(upstream);
  });
  // Rutas con archivos o carpetas ocultas (/.env, /.git/config, /backend/.env): 404.
  app.use((req, res, next) => (/(^|\/)\./.test(safeDecode(req.path)) ? res.sendStatus(404) : next()));
  app.use(express.static(root, { etag: true, maxAge: 0, dotfiles: 'deny' }));
  app.get('*', (req, res) => {
    if (path.extname(req.path) || !req.accepts('html')) return res.sendStatus(404);
    res.sendFile(path.join(root, 'index.html'));
  });
  return app;
}

// Socket.IO comparte origen con Flutter. Sólo se permite el destino local fijo.
function attachRealtime(server, backendPort = 3001) {
  server.on('upgrade', (req, socket, head) => {
    if (!/^\/socket\.io\/(?:\?|$)/.test(req.url || '')) { socket.destroy(); return; }
    try {
      if(req.headers.origin){
        const originHost = new URL(req.headers.origin).host;
        const reqHost = req.headers.host;
        const isLocal = (h) => ['localhost','127.0.0.1','[::1]'].includes(new URL('http://'+h).hostname);
        if (originHost !== reqHost && !(isLocal(originHost) && isLocal(reqHost) && new URL(req.headers.origin).port === new URL("http://"+reqHost).port)) {
          socket.end('HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n');
          return;
        }
      }
    }catch{socket.destroy();return;}
    const headers={...req.headers,host:`127.0.0.1:${backendPort}`};
    for(const key of ['origin','forwarded','x-forwarded-for','x-forwarded-host','x-forwarded-proto'])delete headers[key];
    headers['x-forwarded-for']=clientAddress(req);
    const upstream=http.request({hostname:'127.0.0.1',port:backendPort,path:req.url,headers});
    upstream.setTimeout(10000,()=>upstream.destroy());
    upstream.on('upgrade',(response,remote,remoteHead)=>{
      upstream.setTimeout(0);
      let handshake='HTTP/1.1 101 Switching Protocols\r\n';
      for(let i=0;i<response.rawHeaders.length;i+=2)handshake+=response.rawHeaders[i]+': '+response.rawHeaders[i+1]+'\r\n';
      socket.write(handshake+'\r\n');
      if(remoteHead.length)socket.write(remoteHead);
      if(head.length)remote.write(head);
      socket.on('error',()=>remote.destroy());remote.on('error',()=>socket.destroy());
      socket.on('close',()=>remote.destroy());remote.on('close',()=>socket.destroy());
      socket.pipe(remote).pipe(socket);
    });
    upstream.on('response',response=>{socket.end(`HTTP/1.1 ${response.statusCode} Rejected\r\nConnection: close\r\n\r\n`);response.resume();});
    upstream.on('error',()=>socket.destroy());upstream.end();
  });
  return server;
}

if (require.main === module) {
  require('dotenv').config({ path: path.resolve(__dirname, '../../.runtime/web.env') });
  const app = createWebApp();
  const cert = process.env.WEB_TLS_CERT;
  const key = process.env.WEB_TLS_KEY;
  if (Boolean(cert) !== Boolean(key)) throw new Error('Configure WEB_TLS_CERT y WEB_TLS_KEY juntos.');
  if (cert && key) {
    attachRealtime(https.createServer({ cert: fs.readFileSync(cert), key: fs.readFileSync(key), minVersion: 'TLSv1.2' }, app))
      .listen(Number(process.env.WEB_HTTPS_PORT || 8443), process.env.WEB_HTTPS_HOST || '0.0.0.0',
        () => console.log('PredictStock HTTPS disponible para la red configurada.'));
  }
  const httpHost = process.env.WEB_HTTP_HOST || '127.0.0.1';
  attachRealtime(http.createServer(app)).listen(8080, httpHost, () => {
    const displayHost = httpHost === '0.0.0.0' ? '<IP-DE-ESTA-PC>' : 'localhost';
    console.log(`PredictStock: http://${displayHost}:8080`);
  });
}
module.exports = { createWebApp, attachRealtime, clientAddress };
