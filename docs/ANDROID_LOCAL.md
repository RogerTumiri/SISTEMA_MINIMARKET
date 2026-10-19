# Android descargable en la red local

La instalación de una PWA desde Chrome requiere HTTPS. En la dirección HTTP
local se puede usar el navegador o crear un acceso directo si Chrome lo ofrece.
El APK es una aplicación Android nativa y permite una instalación independiente.
No se debe anunciar un APK como disponible antes de compilarlo.

## Preparación del equipo

1. Instalar [Android Studio y su SDK oficial](https://developer.android.com/studio).
2. Leer y aceptar personalmente las licencias del SDK. Esta preparación no
   acepta licencias ni descarga herramientas automáticamente.
3. Comprobar `flutter doctor -v`. Debe reconocer Android toolchain y Java.

## Generar y publicar la compilación local

Desde la carpeta del proyecto:

```powershell
powershell -NoProfile -File .\crear-app-android.ps1 -ServerUrl http://192.168.9.154:8080
```

Si el SDK está en otra ubicación, agregar `-AndroidSdk D:\Android\sdk`.
El script compila el flavor `lan` con el servidor real. La configuración
Android permite HTTP exclusivamente al host configurado; el resto usa HTTPS.
Se requiere Android 7 o superior. Esta compilación local usa la firma de
desarrollo de Flutter/Gradle; para distribución pública hace falta una clave
de publicación privada y configurar su firma antes de distribuir.

Los archivos se publican en `.runtime/android`, fuera de Git. El servidor web
solo ofrece la descarga cuando el APK y sus metadatos coinciden en tamaño y
SHA-256. Desde el teléfono: Instalar app → Descargar Android (APK) → abrir el
archivo y completar la instalación del sistema operativo. No compartir
códigos del autenticador ni permisos de instalación con terceros.

La app usa las mismas cuentas, roles y segundo factor. La PC sigue siendo el
servidor y debe estar encendida en esa red. Si su IP cambia, generar el APK
de nuevo con la dirección nueva. Esto no publica el sistema en Internet.

En iPhone, usar Safari → Compartir → Agregar a inicio. Un APK no se instala
en iOS. La distribución nativa iOS necesita compilación y firma de Apple.

Referencias: [requisitos PWA](https://developer.mozilla.org/en-US/docs/Web/Progressive_web_apps/Guides/Making_PWAs_installable),
[añadir al inicio en iPhone](https://support.apple.com/en-lamr/guide/iphone/iphea86e5236/ios).
