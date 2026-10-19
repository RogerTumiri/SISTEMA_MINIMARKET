# MiniMarket en Android y iPhone

La web es una aplicación instalable (PWA). El botón **Instalar app** aparece en
el acceso y en la cabecera del sistema. Usa la misma cuenta, permisos y datos.
En Android, Chrome ofrece la instalación cuando el navegador la habilita.
En iPhone se muestran los pasos de Safari: Compartir → Agregar a inicio.
La instalación no elimina la necesidad de conexión con el servidor.
Para compilar una aplicación Android descargable por la red local, ver
[ANDROID_LOCAL.md](ANDROID_LOCAL.md). El botón de descarga aparece únicamente
cuando hay un APK generado y validado en esta PC.

## Navegación

- Escritorio, desde 900 px: módulos en el lateral; cuenta e instalación arriba.
- Celular y ventanas estrechas: Inicio, Vender, Productos, Ventas e Inventario
  abajo; Compras, Predicción de demanda, Usuarios y Configuración en Más módulos.
- Las opciones administrativas solo aparecen para el administrador. El vendedor
  tiene cuatro destinos permitidos; la interfaz no concede permisos nuevos.
- Las vistas de productos, cobro, ventas y configuración se adaptan a pantalla
  estrecha. El resumen no muestra porcentajes de crecimiento inventados.
- La barra curva adapta `Navigaion-flutter-main`: la bolita baja detrás de la
  barra, cambia el icono mientras está oculta y vuelve a subir en 420 ms.
  El módulo cambia al tocar, sin esperar la animación. Los toques rápidos
  redirigen el movimiento desde su posición actual y se respeta movimiento reducido.
- Cada módulo se carga al abrirlo por primera vez y conserva carrito, filtros
  y posición al cambiar de pestaña. Al cerrar sesión se descartan esos estados.
- Las operaciones comerciales correctas actualizan las vistas ya cargadas;
  las consultas no se repiten solo por cambiar de pestaña.
- Las rutas administrativas y los formularios de edición de productos también
  están protegidos por rol. El vendedor no carga los reportes administrativos.

## Autenticador, apariencia y códigos de barras

- Todas las cuentas, incluidos los vendedores, requieren autenticador. Al entrar
  por primera vez con usuario y contraseña, aparece el QR para vincular la cuenta.
  Escanéalo con tu autenticador, confirma con el código vigente y guarda los códigos
  de recuperación. En los siguientes accesos se solicita el código, sin volver a
  vincular la cuenta. No compartas el QR ni los códigos de recuperación.
- Las sesiones antiguas de vendedores sin autenticador dejan de tener acceso.
  David debe cerrar sesión y entrar de nuevo para completar la vinculación.
- El interruptor de sol y luna, dentro del sistema, alterna entre Claro y Oscuro
  con una transición suave; la elección se conserva en ese navegador. No aparece
  en el acceso. Respeta la preferencia de movimiento reducido del dispositivo.
- En **Vender**, un lector USB o Bluetooth configurado como teclado introduce el
  código en el campo de barras y confirma con Enter. Los ceros iniciales se
  conservan; escanear dos veces agrega dos unidades del mismo producto.
- El botón de cámara del campo de barras permite escanear en Vender y en el
  formulario de productos. Autoriza el permiso de cámara cuando se solicite.
  En un teléfono, la cámara web requiere HTTPS; una dirección HTTP de la red local
  permite usar un lector como teclado o escribir el código, pero no habilita cámara.
- Las pruebas automáticas verifican roles, vinculación del autenticador, tema,
  lectura por teclado, capturas duplicadas y cierre de la cámara con un simulador.
  La cámara y el lector físicos deben comprobarse en el teléfono o equipo real.

## Acceso desde fuera del negocio

El proyecto queda preparado para publicar, pero todavía no tiene servidor,
dominio ni dirección pública configurados. El botón de instalación no crea
ese alojamiento. Primero hay que habilitar un servidor y su dirección HTTPS;
después se debe comprobar la instalación en los teléfonos reales.

Hace falta un dominio HTTPS y un servidor accesible por los teléfonos. El
servidor puede alojarse en Internet o usar una red privada con acceso remoto.
`http://localhost:8080` solo funciona en la computadora que ejecuta MiniMarket.
Compartir esa dirección o abrir un puerto HTTP no permite instalar la PWA
de forma segura en otro dispositivo.

### Prueba temporal por la misma Wi-Fi

Para probar la aplicación dentro de la red del negocio, crea `.runtime/web.env`
con `WEB_HTTP_HOST=0.0.0.0`, permite el puerto 8080 en el firewall privado de
Windows y reinicia `iniciar-sistema.bat`. Desde el teléfono abre la IPv4 de la
computadora, por ejemplo `http://192.168.9.154:8080`. El teléfono y la PC deben
estar en la misma Wi-Fi. Esta dirección es solo para pruebas en esa red y no
habilita acceso desde Internet ni instalación segura de la PWA.

En HTTP local, la sesión se conserva únicamente en memoria de esa pestaña:
recargarla o cerrarla requiere iniciar sesión de nuevo. No se guardan tokens
sin cifrar en el navegador. En HTTPS se mantiene el almacenamiento seguro.
El segundo factor sigue siendo obligatorio: un código aceptado no se puede
volver a utilizar; hay que esperar al siguiente. Abrir el acceso en otro
dispositivo no cancela los desafíos pendientes, pero completar el segundo
factor consume los desafíos anteriores de la cuenta.

La compilación web usa `/api/v1` en su mismo origen. Un proxy debe dirigir esa
ruta y `/uploads/` al backend. `nginx/nginx.conf` ya incluye esas rutas para el
despliegue Docker; el servidor local `backend/scripts/serve-web.js` también.
El servidor HTTPS externo debe tener un certificado válido y de confianza.
La PC/servidor y las bases de datos deben permanecer encendidos.

Compilación:

```powershell
cd frontend
flutter build web --no-pub --no-web-resources-cdn --pwa-strategy=none
```

El nombre, iconos y manifest están en `frontend/web`. `install.js` mantiene el
evento real de instalación del navegador y muestra instrucciones cuando no está
disponible. No simula una descarga de APK. `app-sw.js` muestra una página de
desconexión sin almacenar ventas, sesiones ni respuestas de API en caché.

## HTTPS con el servidor local

Si ya dispone de un nombre de servidor y un certificado válido, puede crear
`.runtime/web.env` con estas variables (rutas de ejemplo; deben existir):

```dotenv
WEB_TLS_CERT=D:/certificados/fullchain.pem
WEB_TLS_KEY=D:/certificados/privkey.pem
WEB_HTTPS_HOST=0.0.0.0
WEB_HTTPS_PORT=8443
```

Reinicie el proceso web después de configurar el archivo. El servidor conservará
el acceso local en 8080 y escuchará HTTPS en el puerto configurado. El certificado
debe coincidir con el nombre que usan los teléfonos y la red debe permitir la
conexión. Esta configuración por sí sola no configura DNS, router ni hosting.
No se debe publicar PostgreSQL, Redis ni el servicio de IA en Internet.

## Comprobaciones

```powershell
cd frontend
flutter analyze --no-pub
flutter test --no-pub
node --test test/install.test.cjs
cd ../backend
node --test scripts/serve-web.test.js
```

Las pruebas cubren navegación única, selección de rutas, permisos, pantallas
de 320 px, texto ampliado, instalación disponible/cancelada/ya instalada y
conexión de la web con la API. Las capturas de prueba usan datos ficticios.
Para validar la instalación final es necesario probar la dirección HTTPS real
en Android y en iPhone.

Referencias de diseño y plataforma (son pautas; no una certificación):

- [Material Design: navegación](https://m2.material.io/design/navigation/).
- [WCAG 2.2: tamaño mínimo de objetivos](https://www.w3.org/WAI/WCAG22/Understanding/target-size-minimum.html).
- [MDN: requisitos de instalación de una PWA](https://developer.mozilla.org/en-US/docs/Web/Progressive_web_apps/Guides/Making_PWAs_installable).
