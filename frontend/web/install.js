/* Help stays discoverable; native installation still requires a browser prompt. */
(() => {
  let pendingPrompt = null;
  const displayMode = window.matchMedia('(display-mode: standalone)');
  let installed = displayMode.matches || navigator.standalone === true;
  let dialog;
  let returnFocus;
  let androidRelease = null;
  let checkingDownload = false;
  let downloadFailed = false;
  let prompting = false;
  const localOnly = ['localhost', '127.0.0.1', '[::1]'].includes(location.hostname);
  const ios = /iPad|iPhone|iPod/.test(navigator.userAgent) ||
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  const android = /Android/.test(navigator.userAgent);
  const availabilityListeners = new Set();
  // LAN HTTP and a dismissed browser prompt must not hide download/help.
  const canOpenInstallHelp = () => !installed;
  window.miniMarketSubscribeInstall = callback => {
    availabilityListeners.add(callback);
    callback(canOpenInstallHelp());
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
  displayMode.addEventListener?.('change', event => {
    installed = event.matches || navigator.standalone === true;
    update();
  });

  function update() {
    for (const callback of availabilityListeners) callback(canOpenInstallHelp());
    if (!dialog) return;
    const status = dialog.querySelector('[data-status]');
    const action = dialog.querySelector('[data-install]');
    const instructions = dialog.querySelector('[data-instructions]');
    action.hidden = installed || !pendingPrompt || !window.isSecureContext;
    action.disabled = prompting;
    instructions.hidden = installed;
    const apk = dialog.querySelector('[data-apk]');
    apk.hidden = installed || ios || !androidRelease;
    if (androidRelease) {
      apk.setAttribute('href', androidRelease.url);
      dialog.querySelector('[data-apk-note]').textContent =
        `Android 7 o superior · ${(androidRelease.bytes / 1048576).toFixed(1)} MB. Necesitas conexión con el servidor del negocio.`;
    }
    if (installed) {
      status.textContent = 'PredictStock ya está instalada en este dispositivo.';
    } else if (!window.isSecureContext) {
      status.textContent = androidRelease && !ios
        ? 'Puedes descargar la aplicación Android para esta red local. También puedes crear un acceso en la pantalla de inicio.'
        : 'Estás en la red local por HTTP. Puedes usar PredictStock y agregar un acceso directo al inicio. La instalación automática de la app web requiere HTTPS.';
    } else if (pendingPrompt) {
      status.textContent = 'Crea un acceso directo a PredictStock: un ícono que abre el sistema en su propia ventana.';
    } else if (ios) {
      status.textContent = 'En Safari, toca Compartir y luego “Agregar a inicio”. Activa “Abrir como app web” si aparece.';
    } else {
      status.textContent = 'Puedes agregar PredictStock desde el menú de tu navegador. Las opciones disponibles dependen del dispositivo.';
    }
    dialog.querySelector('[data-steps]').textContent = ios
      ? 'Safari: toca Compartir → Agregar a inicio. Si aparece “Abrir como app web”, puedes activarlo.'
      : android
        ? (window.isSecureContext
          ? 'Chrome: abre el menú ⋮ → Añadir a pantalla de inicio → Instalar, si aparece. Si sólo ofrece Crear acceso directo, puedes usar esa opción.'
          : 'Chrome: abre el menú ⋮ → Añadir a pantalla de inicio → Crear acceso directo, si aparece. La instalación automática requiere HTTPS.')
        : 'En Chrome o Edge, abre el menú y busca Instalar PredictStock o Instalar esta página como aplicación. Si no aparece, prueba con uno de esos navegadores actualizado.';
    dialog.querySelector('[data-apk-note]').hidden = installed || ios || !androidRelease;
    const pending = dialog.querySelector('[data-download-pending]');
    pending.hidden = installed || ios || !!androidRelease;
    pending.textContent = checkingDownload ? 'Comprobando la descarga Android…'
      : downloadFailed ? 'No pudimos comprobar la descarga Android. Revisa la conexión y vuelve a intentar.'
      : 'Todavía no hay una descarga Android publicada. Puedes agregar PredictStock desde tu navegador con los pasos de arriba.';
    dialog.querySelector('[data-retry]').hidden = installed || ios || !!androidRelease || checkingDownload;
    dialog.querySelector('[data-android]').hidden = installed || ios;
    dialog.querySelector('[data-mobile]').textContent = localOnly
      ? 'Esta dirección sólo funciona en esta computadora. En tu teléfono abre la dirección de red del negocio. Para la instalación automática, esa dirección debe usar HTTPS.'
      : 'En tu teléfono, abre esta dirección del negocio. Necesitas conexión con el servidor para consultar datos y registrar ventas.';
    dialog.querySelector('[data-url]').hidden = localOnly;
    dialog.querySelector('[data-address]').textContent = location.origin + '/';
  }

  async function checkDownload() {
    if (checkingDownload || installed || ios || typeof fetch !== 'function') return;
    checkingDownload = true;
    downloadFailed = false;
    update();
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 8000);
    try {
      const response = await fetch('/downloads/android', {cache:'no-store', signal:controller.signal});
      if (!response.ok) throw new Error('Download unavailable');
      const data = await response.json();
      const release = data?.android;
      androidRelease = release?.url === '/downloads/minimarket.apk' &&
        /^[a-f0-9]{64}$/.test(release.sha256) && Number.isSafeInteger(release.bytes) && release.bytes > 0 ? release : null;
    } catch (_) {
      androidRelease = null;
      downloadFailed = true;
    } finally {
      clearTimeout(timeout);
      checkingDownload = false;
      update();
    }
  }

  window.miniMarketShowInstall = theme => {
    if (!dialog) {
      dialog = document.createElement('dialog');
      dialog.className = 'install-dialog';
      dialog.setAttribute('aria-labelledby', 'install-title');
      dialog.innerHTML = `
        <div class="install-heading"><img src="/icons/Icon-192.png?v=20261106" width="56" height="56" style="border-radius:12px" alt="Logo de PredictStock">
          <button type="button" class="install-close" aria-label="Cerrar" data-close>×</button></div>
        <p class="install-eyebrow">PredictStock</p>
        <h1 id="install-title">Tu negocio, a un toque</h1>
        <p data-status role="status"></p>
        <button type="button" class="install-primary" data-install hidden>Instalar acceso directo</button>
        <div class="install-option" data-instructions><h2>Desde tu navegador</h2><p data-steps></p></div>
        <div class="install-option" data-android><h2>Aplicación para Android</h2>
          <a class="install-primary install-download" data-apk href="/downloads/minimarket.apk" download="PredictStock.apk" hidden>Descargar Android (APK)</a>
          <p class="install-footnote" data-apk-note hidden></p>
          <p data-download-pending role="status"></p>
          <button type="button" class="install-secondary" data-retry hidden>Volver a comprobar</button></div>
        <details class="install-note"><summary>Usar en otro dispositivo</summary><p data-mobile></p>
          <div data-url><p class="install-address" data-address></p>
            <button type="button" class="install-secondary" data-copy>Copiar dirección</button></div></details>
        <p class="install-footnote">Es un acceso directo al sistema del negocio, no una app de tienda: usa tu misma cuenta y permisos, y necesita conexión con el servidor; no registra ventas sin conexión.</p>`;
      document.body.appendChild(dialog);
      dialog.querySelector('[data-close]').addEventListener('click', () => dialog.close());
      dialog.addEventListener('close', () => returnFocus?.focus());
      dialog.querySelector('[data-retry]').addEventListener('click', checkDownload);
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
        if (!prompt || prompting) return;
        prompting = true;
        pendingPrompt = null;
        update();
        try {
          await prompt.prompt();
          await prompt.userChoice;
        } catch (_) {
          // Another browser surface may already have consumed this prompt.
        } finally {
          prompting = false;
        }
        update();
      });
    }
    dialog.dataset.theme = theme === 'dark' || theme === 'light' ? theme
      : window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
    returnFocus = document.activeElement;
    update();
    if (!dialog.open) dialog.showModal();
    checkDownload();
  };

  if ('serviceWorker' in navigator && window.isSecureContext) {
    window.addEventListener('load', () => {
      navigator.serviceWorker.register('/app-sw.js').catch(() => {});
    });
  }
})();
