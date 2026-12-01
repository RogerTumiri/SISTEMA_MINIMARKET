const { test } = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname, '../web/install.js'), 'utf8');

function browser({ secure = true, installed = false, host = 'minimarket.example', ios = false, android = false, release = null, fetcher } = {}) {
  const events = {}, elements = {}, mediaEvents = {};
  const dialog = { open: false, dataset:{}, setAttribute() {}, addEventListener() {},
    showModal() { this.open = true; }, close() { this.open = false; },
    querySelector(selector) {
      return elements[selector] ??= { hidden: false, textContent: '', setAttribute(key,value){this[key]=value;}, addEventListener(type, callback) { this[type] = callback; } };
    },
  };
  const window = { isSecureContext: secure, matchMedia: query => ({ matches: query.includes('standalone') && installed,
    addEventListener: (type, callback) => mediaEvents[type] = callback }),
    addEventListener: (type, callback) => events[type] = callback };
  vm.runInNewContext(source, { window, navigator: { userAgent: ios ? 'iPhone' : android ? 'Android Chrome' : 'Chrome', platform: '' },
    location: { hostname: host, origin: `https://${host}` },
    document: { createElement: () => dialog, body: { appendChild() {} } },
    fetch: fetcher || (async () => ({ok:true,json:async()=>({android:release})})),
    AbortController, setTimeout, clearTimeout,
  });
  window.miniMarketShowInstall();
  return { events, elements, dialog,window, mediaEvents };
}

test('install button is offered only with a browser prompt and is consumed once', async () => {
  const b = browser();
  assert.equal(b.elements['[data-install]'].hidden, true);
  let prompts = 0;
  b.events.beforeinstallprompt({ preventDefault() {}, prompt: async () => prompts++, userChoice: Promise.resolve({ outcome: 'dismissed' }) });
  assert.equal(b.elements['[data-install]'].hidden, false);
  await b.elements['[data-install]'].click();
  await b.elements['[data-install]'].click();
  assert.equal(prompts, 1);
  assert.equal(b.elements['[data-install]'].hidden, true);
});

test('HTTP Android offers truthful shortcut guidance without a fake install prompt', () => {
  const b=browser({secure:false,android:true});
  assert.equal(b.elements['[data-install]'].hidden,true);
  assert.equal(b.elements['[data-instructions]'].hidden,false);
  assert.match(b.elements['[data-steps]'].textContent,/Crear acceso directo/);
  assert.equal(b.elements['[data-apk]'].hidden,true);
});

test('APK download is enabled only for a published release and is hidden on iPhone', async () => {
  const release={url:'/downloads/minimarket.apk',bytes:1048576,sha256:'a'.repeat(64),serverUrl:'http://192.168.9.154:8080'};
  const b=browser({secure:false,android:true,release});
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(b.elements['[data-apk]'].hidden,false);
  assert.equal(b.elements['[data-apk]'].href,'/downloads/minimarket.apk');
  assert.match(b.elements['[data-apk-note]'].textContent,/1.0 MB/);
  const ios=browser({ios:true,release});
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(ios.elements['[data-apk]'].hidden,true);
  const malicious=browser({release:{...release,url:'https://unrelated.invalid/file.apk'}});
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(malicious.elements['[data-apk]'].hidden,true);
});
test('installed event prevents offering another installation', () => {
  const b = browser();
  b.events.appinstalled();
  assert.match(b.elements['[data-status]'].textContent, /ya está instalada/);
  assert.equal(b.elements['[data-install]'].hidden, true);
});

test('Flutter keeps installation help visible before a prompt, including local HTTP',()=>{
  const b=browser();const values=[];
  const stop=b.window.miniMarketSubscribeInstall(value=>values.push(value));
  assert.deepEqual(values,[true]);
  b.events.beforeinstallprompt({preventDefault(){}});assert.equal(values.at(-1),true);
  b.events.appinstalled();assert.equal(values.at(-1),false);
  stop();
  const ios=[];browser({ios:true}).window.miniMarketSubscribeInstall(value=>ios.push(value));assert.deepEqual(ios,[true]);
  const installed=[];browser({ios:true,installed:true}).window.miniMarketSubscribeInstall(value=>installed.push(value));assert.deepEqual(installed,[false]);
  const local=[];browser({secure:false,android:true}).window.miniMarketSubscribeInstall(value=>local.push(value));assert.deepEqual(local,[true]);
});
test('iPhone instructions, insecure context and localhost sharing are explicit', () => {
  assert.match(browser({ ios: true }).elements['[data-status]'].textContent, /Compartir/);
  assert.match(browser({ secure: false }).elements['[data-status]'].textContent, /HTTPS/);
  assert.equal(browser({ host: 'localhost' }).elements['[data-url]'].hidden, true);
});

test('download errors can be retried without losing the installation entry point', async () => {
  let attempts = 0;
  const release={url:'/downloads/minimarket.apk',bytes:1048576,sha256:'a'.repeat(64)};
  const b=browser({fetcher:async()=> {
    if (++attempts===1) throw new Error('offline');
    return {ok:true,json:async()=>({android:release})};
  }});
  await new Promise(resolve=>setImmediate(resolve));
  assert.match(b.elements['[data-download-pending]'].textContent,/No pudimos comprobar/);
  assert.equal(b.elements['[data-retry]'].hidden,false);
  await b.elements['[data-retry]'].click();
  assert.equal(attempts,2);
  assert.equal(b.elements['[data-apk]'].hidden,false);
  assert.equal(b.elements['[data-retry]'].hidden,true);
});

test('reopening checks a newly published release and follows the selected app theme', async () => {
  let release=null;
  const b=browser({fetcher:async()=>({ok:true,json:async()=>({android:release})})});
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(b.elements['[data-apk]'].hidden,true);
  assert.match(b.elements['[data-download-pending]'].textContent,/no hay una descarga/);
  release={url:'/downloads/minimarket.apk',bytes:2048,sha256:'a'.repeat(64)};
  b.window.miniMarketShowInstall('dark');
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(b.elements['[data-apk]'].hidden,false);
  assert.equal(b.dialog.dataset.theme,'dark');
  b.window.miniMarketShowInstall('light');
  assert.equal(b.dialog.dataset.theme,'light');
});

test('display-mode changes hide the entry point and download in the installed app', async () => {
  const b=browser();
  const values=[];
  b.window.miniMarketSubscribeInstall(value=>values.push(value));
  b.mediaEvents.change({matches:true});
  assert.equal(values.at(-1),false);
  assert.equal(b.elements['[data-android]'].hidden,true);
  assert.equal(b.elements['[data-install]'].hidden,true);
});

test('a dismissed prompt keeps help available and a non-OK download is retryable',async()=>{
  const b=browser({fetcher:async()=>({ok:false})});
  const values=[];
  b.window.miniMarketSubscribeInstall(value=>values.push(value));
  b.events.beforeinstallprompt({preventDefault(){},prompt:async()=>{},userChoice:Promise.resolve({outcome:'dismissed'})});
  await b.elements['[data-install]'].click();
  assert.equal(values.at(-1),true);
  assert.equal(b.elements['[data-install]'].hidden,true);
  assert.match(b.elements['[data-download-pending]'].textContent,/No pudimos comprobar/);
});
