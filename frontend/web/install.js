/* Installation is offered only after the browser supplies a real prompt. */
(() => {
  let pendingPrompt = null;
  let installed = window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  let dialog;
  let returnFocus;
  let androidRelease = null;
  let downloadChecked = false;
  const localOnly = ['localhost', '127.0.0.1', '[::1]'].includes(location.hostname);
  const ios = /iPad|iPhone|iPod/.test(navigator.userAgent) ||
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  const android = /Android/.test(navigator.userAgent);
  const availabilityListeners = new Set();
  const canInstall = () => !installed && (ios || (!!pendingPrompt && window.isSecureContext));
  window.miniMarketSubscribeInstall = callback => {
    availabilityListeners.add(callback);
    callback(canInstall());
    return () => availabilityListeners.delete(callback);
  };

  window.addEventListener('beforeinstallprompt', event => {
    event.preventDefault();
    pendingPrompt = event;
    update();
  });
  window.addEventListener('appinstalled', () => {
    installed = true;
    pendingPrompt = null;
    update();
  });

  function update() {
    for (const callback of availabilityListeners) callback(canInstall());
    if (!dialog) return;
    const status = dialog.querySelector('[data-status]');
    const action = dialog.querySelector('[data-install]');
    const instructions = dialog.querySelector('[data-instructions]');
    action.hidden = installed || !pendingPrompt || !window.isSecureContext;
    instructions.hidden = installed;
    const apk = dialog.querySelector('[data-apk]');
    apk.hidden = installed || ios || !androidRelease;
    if (androidRelease) {
      apk.setAttribute('href', androidRelease.url);
      dialog.querySelector('[data-apk-note]').textContent =
        `Android 7 o superior · ${(androidRelease.bytes / 1048576).toFixed(1)} MB · Servidor: ${androidRelease.serverUrl}. La PC debe estar encendida y conectada a tu red.`;
    }
    if (installed) {
      status.textContent = 'MiniMarket ya está instalada en este dispositivo.';
    } else if (!window.isSecureContext) {
      status.textContent = androidRelease && !ios
        ? 'Puedes descargar la aplicación Android para esta red local. También puedes crear un acceso en la pantalla de inicio.'
        : 'Estás en la red local por HTTP. Puedes usar MiniMarket y agregar un acceso directo al inicio. La instalación automática de la app web requiere HTTPS.';
    } else if (pendingPrompt) {
      status.textContent = 'Añade MiniMarket a tu dispositivo y ábrela desde su propio icono.';
    } else if (ios) {
      status.textContent = 'En Safari, toca Compartir y luego “Agregar a inicio”. Activa “Abrir como app web” si aparece.';
    } else {
      status.textContent = 'Abre el menú de Chrome o Edge y elige “Instalar MiniMarket” o “Instalar esta página como aplicación”, si está disponible.';
    }
    dialog.querySelector('[data-steps]').textContent = ios
      ? 'Safari: toca Compartir → Agregar a inicio. Si aparece “Abrir como app web”, puedes activarlo.'
      : android
        ? 'Chrome: abre el menú ⋮ → Añadir a pantalla de inicio → Crear acceso directo, si aparece. Para instalar la app web con su propio icono necesitas la dirección HTTPS.'
        : 'Android: abre el menú de Chrome y busca Añadir a pantalla de inicio. iPhone: Safari → Compartir → Agregar a inicio.';
    dialog.querySelector('[data-apk-note]').hidden = installed || ios || !androidRelease;
    dialog.querySelector('[data-download-pending]').hidden = installed || ios || !!androidRelease;
    dialog.querySelector('[data-mobile]').textContent = localOnly
      ? 'Esta dirección solo funciona en esta computadora. Para abrirla en tu teléfono necesitas la dirección HTTPS del negocio; localhost no es un enlace para compartir.'
      : 'En tu teléfono, abre esta dirección del negocio. Necesitas conexión con el servidor para consultar datos y registrar ventas.';
    dialog.querySelector('[data-url]').hidden = localOnly;
    dialog.querySelector('[data-address]').textContent = location.origin + '/';
  }

  window.miniMarketShowInstall = () => {
    if (!dialog) {
      dialog = document.createElement('dialog');
      dialog.className = 'install-dialog';
      dialog.setAttribute('aria-labelledby', 'install-title');
      dialog.innerHTML = `
        <div class="install-heading"><span class="install-mark" aria-hidden="true">M</span>
          <button type="button" class="install-close" aria-label="Cerrar" data-close>×</button></div>
        <p class="install-eyebrow">TU NEGOCIO, CONTIGO</p>
        <h1 id="install-title">MiniMarket en tu teléfono</h1>
        <p data-status role="status"></p>
        <button type="button" class="install-primary" data-install hidden>Instalar MiniMarket</button>
        <a class="install-primary install-download" data-apk href="/downloads/minimarket.apk" download="MiniMarket-Pro.apk" hidden>Descargar Android (APK)</a>
        <p class="install-footnote" data-apk-note hidden></p>
        <div data-instructions><h2>Agregar a la pantalla de inicio</h2><p data-steps></p></div>
        <p class="install-footnote" data-download-pending>La descarga Android todavía no está disponible. Puedes usar el acceso directo mientras se publica la app.</p>
        <div class="install-note"><h2>Accede desde otro dispositivo</h2><p data-mobile></p>
          <div data-url><p class="install-address" data-address></p>
            <button type="button" class="install-secondary" data-copy>Copiar dirección</button></div></div>
        <p class="install-footnote">Tus permisos y tu cuenta son los mismos. La app necesita conexión; no registra ventas sin conexión.</p>`;
      document.body.appendChild(dialog);
      dialog.querySelector('[data-close]').addEventListener('click', () => dialog.close());
      dialog.addEventListener('close', () => returnFocus?.focus());
      dialog.querySelector('[data-copy]').addEventListener('click', async event => {
        try {
          await navigator.clipboard.writeText(location.origin + '/');
          event.target.textContent = 'Dirección copiada';
        } catch (_) {
          event.target.textContent = 'Selecciona y copia la dirección de arriba';
        }
      });
      dialog.querySelector('[data-install]').addEventListener('click', async () => {
        const prompt = pendingPrompt;
        if (!prompt) return;
        pendingPrompt = null;
        try {
          await prompt.prompt();
          await prompt.userChoice;
        } catch (_) {
          // Another browser surface may already have consumed this prompt.
        }
        update();
      });
    }
    returnFocus = document.activeElement;
    update();
    if (!dialog.open) dialog.showModal();
    if (!downloadChecked && typeof fetch === 'function') {
      downloadChecked = true;
      fetch('/downloads/android', {cache:'no-store'}).then(response => response.ok ? response.json() : null).then(data => {
        const release = data?.android;
        if (release?.url === '/downloads/minimarket.apk' && /^[a-f0-9]{64}$/.test(release.sha256) && release.bytes > 0) {
          androidRelease = release;
          update();
        }
      }).catch(() => {});
    }
  };

  if ('serviceWorker' in navigator && window.isSecureContext) {
    window.addEventListener('load', () => {
      navigator.serviceWorker.register('/app-sw.js').catch(() => {});
    });
  }
})();
