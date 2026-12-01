// No se almacenan ventas, tokens ni respuestas de la API en caché.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', event => {
  if (event.request.mode !== 'navigate') return;
  event.respondWith(fetch(event.request).catch(() => new Response(`<!doctype html>
    <html lang="es"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>PredictStock · Sin conexión</title><style>body{font:16px/1.6 system-ui;padding:32px;max-width:420px;margin:12vh auto;color:#1a1f36;background:#f5f7fb}button{padding:14px 24px;border:0;border-radius:12px;background:#2a55c4;color:white;font:inherit}</style>
    <h1>No hay conexión con PredictStock</h1><p>Conéctate a la red del negocio y comprueba que el servidor esté encendido. Las ventas necesitan conexión para guardarse.</p>
    <button onclick="location.reload()">Volver a intentar</button></html>`,
    { status: 503, headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' } })));
});
