# Mejoras implementadas y puesta en marcha

Fecha: 12 de octubre de 2026. Proyecto: MiniMarket Pro.

**Puesta en marcha local completada:** consulte [EJECUCION_LOCAL.md](docs/EJECUCION_LOCAL.md).
Se crearon bases nuevas y separadas en Docker para este proyecto, se aplicaron las migraciones
y se provisionaron administrador, auditor y cinco cuentas técnicas. La configuración anterior
se conservó en `.runtime/`; los volúmenes de otros proyectos no se modificaron.
API, Flutter Web, Redis, trabajador de auditoría y servicio IA están configurados y se inician
con `iniciar-sistema.bat`. Se comprobó el login real hasta el QR, dejando el enrolamiento al usuario.

Verificación posterior a esta puesta en marcha: 9 pruebas Node, 9 pruebas Flutter y 3 pruebas
de predicción aprobadas; integración y aprovisionamiento aprobados en un PostgreSQL desechable.
La auditoría npm de dependencias de producción reportó cero vulnerabilidades después de actualizar
dependencias; esto no incluye las dependencias de desarrollo ni equivale a una auditoría total.
Se actualizó Prophet a 1.2.2 para resolver el fallo de inicialización de CmdStan y se probaron
Prophet, ARIMA y media móvil con datos sintéticos. Las notas de límites originales de las
secciones siguientes describen la verificación previa; SMTP real, Android y despliegue HTTPS
continúan fuera de esta puesta en marcha local.

Se conservaron Flutter/Riverpod/GoRouter, Express/TypeORM/PostgreSQL y el servicio Python de IA. Se revisaron `frontend/lib/main.dart`, el login, las rutas, los servicios y el esquema antes de integrar los cambios. La ampliación del backend para seguridad y 2FA fue autorizada expresamente. Los cambios previos del proyecto se conservaron.

## 1. Qué cambió y por qué

| Área | Implementación | Motivo y referencia |
|---|---|---|
| Login | Curvas Bézier y degradados celeste `#20BCEB`, azul `#078FD1` y marino `#102779`, siguiendo la imagen suministrada. Ciclo de 28 segundos, ondas de mouse y toque. | Requisito visual. `CustomPainter` y `AnimationController`; sin video, GIF, imagen de fondo ni servicio externo. El formulario no se reconstruye por fotograma. |
| Accesibilidad | Fondo sin interceptar gestos, formularios desplazables, autofill y etiquetas; pausa al reducir movimiento, ocultar la aplicación o desactivar el ticker. | Legibilidad, uso por teclado y menor consumo. No se declara una certificación completa de accesibilidad. |
| Contraseñas | Argon2id: 19 MiB, 2 iteraciones, paralelismo 1, sal aleatoria. Las contraseñas bcrypt existentes se migran al validarlas. | Parámetros mínimos de [OWASP Password Storage](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html). Se requiere Node >=24.7 por su implementación nativa. |
| Sesiones | Vencimiento absoluto de 15 minutos; refresh rotatorio que no amplía ese plazo; revocación comprobada en PostgreSQL en cada petición y en WebSocket. | Requisito del documento. Logout, cambio de contraseña, cambio de rol y desactivación invalidan el acceso. Funciona aunque Redis no esté disponible. |
| Intentos | Bloqueo temporal de 15 minutos después de cinco fallos y límites de peticiones en rutas sensibles. | Reduce intentos automatizados. Las respuestas de login no revelan si la cuenta existe. |
| 2FA | Obligatorio para administrador y auditor. Contraseña → QR sólo en el primer enrolamiento → código TOTP → sesión. Se rechazan códigos ya utilizados. | [RFC 6238](https://www.rfc-editor.org/rfc/rfc6238). No se abre una sesión antes de validar ambos factores. |
| Secretos | TOTP cifrado con AES-256-GCM e IV aleatorio; claves fuera de la BD. Diez códigos de recuperación de un solo uso, almacenados sólo como hashes. | Cifrado autenticado y separación de claves: [OWASP Cryptographic Storage](https://cheatsheetseries.owasp.org/cheatsheets/Cryptographic_Storage_Cheat_Sheet.html). |
| Recuperación | El botón de recuperación ahora funciona; enlace de 30 minutos, token almacenado como hash y uso único. Cambiar contraseña conserva el requisito de 2FA. | Completa el flujo que anteriormente mostraba “próximamente disponible”. Requiere SMTP configurado. |
| Roles | Administrador, vendedor y auditor general único. El auditor sólo entra a auditoría; el administrador comercial no puede modificar esa cuenta desde el CRUD. | Separación de responsabilidades. Índice único y aprovisionamiento mediante script administrativo. |
| Aislamiento | Empresa/sucursal obtenidas de la sesión, transacción por petición, `SET LOCAL`, `FORCE RLS`, claves foráneas compuestas y cuentas técnicas distintas. | Evita referencias y consultas entre sucursales. [PostgreSQL RLS](https://www.postgresql.org/docs/current/ddl-rowsecurity.html): un superusuario puede eludir RLS; por eso la API rechaza cuentas `SUPERUSER`/`BYPASSRLS`. |
| Auditoría | Base independiente, outbox transaccional, trabajador con reintentos e idempotencia, secuencia encadenada y firma HMAC-SHA256. | La caída temporal de auditoría no pierde eventos comerciales. Los metadatos y la operación se confirman juntos. |
| Evidencia | Escritura por procedimiento; bloqueo de UPDATE/DELETE/TRUNCATE; lector separado; nuevo TOTP para abrir auditoría durante cinco minutos. | Evita cambios ordinarios y registra acceso, consulta y verificación. El procedimiento verifica secuencia/hash; el verificador externo a la BD comprueba HMAC. |
| Crecimiento | Payload aprobado de hasta 64 KiB, sin credenciales ni copias completas; consulta de tamaño y pendientes; anclas y exportación JSONL por períodos con manifiesto firmado. | Permite medir y conservar evidencia. La exportación no borra registros activos. |
| Inventario | Stock derivado de saldo inicial y movimientos, actualización serializada, prohibición de editar directamente el saldo o movimientos históricos. | Evita sobreventa concurrente y permite conciliar. La anulación genera movimientos compensatorios y no puede repetirse. |
| Compras | Pantalla de compras, borrador → aprobación → recepción, lotes y fecha de vencimiento opcional en API. Recepción única con actualización atómica de stock. | Se distingue pedir mercadería de recibirla. Se conserva el POST previo de compra confirmada por compatibilidad. |
| Precios y pagos | Historial de precios protegido; métodos de pago en tabla propia; validación de pagos y devolución sólo contra efectivo. | Evita listas en una celda, modificación de historia y caja inflada por registrar el efectivo antes del vuelto. |
| IA y arranque | IA accedida mediante la API autorizada; clave entre servicios y contexto de sucursal. Docker con cuentas limitadas. El arranque ya no restablece la contraseña del administrador. | Cierra el acceso directo sin control y evita invalidar los bloqueos/credenciales cada vez que se inicia el sistema. |

Estas medidas contribuyen a gestionar confidencialidad, integridad y disponibilidad, objetivos de [ISO/IEC 27001:2022](https://www.iso.org/standard/27001). **No equivalen a certificación ISO ni prueban cumplimiento integral**: esa norma exige un sistema de gestión, evaluación de riesgos, responsables y evidencia operativa. Los plazos de 15 minutos y cinco intentos provienen del documento del proyecto; no se atribuyen como valores obligatorios de ISO.

## 2. Archivos principales

Las rutas siguientes son relativas a la raíz del repositorio.

| Grupo | Archivos |
|---|---|
| Fondo y acceso Flutter | `frontend/lib/core/widgets/animated_blue_background.dart`; `features/auth/presentation/screens/login_screen.dart`, `password_recovery_screen.dart`; `features/auth/presentation/widgets/mfa_panel.dart`; modelo y proveedor de autenticación. Las rutas `features/` pertenecen a `frontend/lib/`. |
| Navegación y módulos | `frontend/lib/core/router/app_router.dart`, `core/network/dio_client.dart`, `core/layout/main_layout.dart`, `features/audit/presentation/screens/audit_screen.dart`, `features/purchases/presentation/screens/purchases_screen.dart`, pantalla IA y constantes API. |
| Seguridad Node | `backend/src/shared/security/{password,totp}.ts`, `config/jwt.ts`, `config/mailer.ts`, módulo `auth`, middleware de autenticación/contexto/error, WebSocket y `main.ts`. |
| Datos y negocio | `backend/src/database/{data-source,request-scope}.ts`, entidades de usuario/movimiento, migraciones `002` a `009`, `audit-migrations/001_audit.sql`; módulos usuarios, productos, compras, ventas, cajas, inventario y configuración. |
| Auditoría | `backend/src/modules/auditoria/`: captura, cadena, lector, trabajador, rutas y archivo firmado. |
| Operación | `backend/scripts/`: migración, aprovisionamiento de cuentas/auditor, claves, arranque, anclas, archivo y pruebas de integración; `backend/setup-database.js`, `Dockerfile`, `docker-compose.yml`, `nginx/nginx.conf`, `.env.example`, `iniciar-sistema.bat`. |
| IA | `ia_service/app/main.py`, `database/connection.py`, `api/sugerencias.py`, `scheduler/retrain_job.py`. |
| Verificación y documentos | `backend/tests/security.test.ts`, scripts `check-integration.ts` y `check-provisioning.js`; `frontend/test/widget_test.dart`, fuentes de prueba y capturas; `docs/NORMALIZACION.md`, este informe y README. |

El esquema inicial dejó de sembrar una contraseña conocida. Las migraciones posteriores son versionadas y se ejecutan explícitamente; no se ejecutan al atender peticiones. El fondo no añade dependencias; para dibujar el QR se declaró directamente `qr`, que ya estaba presente como dependencia transitiva.

## 3. Preparar el entorno existente

**No se migró una base real del usuario ni se sustituyeron sus claves.** Las pruebas utilizaron bases desechables. Antes de migrar datos existentes, haga un respaldo y pruebe su restauración.

1. Use Node >=24.7, PostgreSQL >=15 y el Flutter compatible con el `pubspec.lock` actual; se comprobó con Flutter 3.47.6/Dart 3.13.5.
2. Copie `.env.example` a `backend/.env` sólo si todavía no existe. Integre manualmente las variables faltantes cuando ya tenga configuración.
3. Desde `backend`, ejecute:

```powershell
npm ci
npm run security:keys
```

El generador agrega únicamente claves vacías o ausentes; no imprime secretos ni reemplaza valores existentes. **No regenere `MFA_ENCRYPTION_KEY` ni `AUDIT_HMAC_KEY` después de usarlas**: perdería acceso a secretos o la capacidad de verificar historia. Guárdelas en un gestor de secretos y respáldelas separadamente.

4. Cree la base comercial y otra base de auditoría. Complete `DATABASE_ADMIN_URL` y `AUDIT_ADMIN_DATABASE_URL` con las cuentas propietarias de migración. Para una primera instalación, complete `ADMIN_INITIAL_EMAIL` y `ADMIN_INITIAL_PASSWORD` (12+ caracteres). Si ya hay administrador, se conserva.
5. Ejecute desde `backend`:

```powershell
npm run db:setup
```

Este comando aplica esquema/migraciones y provisiona cinco cuentas técnicas. Las contraseñas son las variables generadas: `DB_RUNTIME_PASSWORD`, `DB_IDENTITY_PASSWORD`, `OUTBOX_PASSWORD`, `AUDIT_WRITER_PASSWORD`, `AUDIT_READER_PASSWORD`. Un segundo aprovisionamiento no cambia contraseñas; una rotación deliberada usa `node scripts/provision-db-logins.js --rotate` y exige actualizar las conexiones de los servicios.

6. Para ejecución local, configure `DB_USER=minimarket_app` y `DB_PASSWORD` igual a `DB_RUNTIME_PASSWORD`, además de `DB_HOST`, `DB_PORT` y `DB_NAME`. Complete las URL con sus cuentas correspondientes:

| Variable | Cuenta |
|---|---|
| `IDENTITY_DATABASE_URL` | `minimarket_auth`, base comercial |
| `OUTBOX_DATABASE_URL` | `minimarket_outbox`, base comercial |
| `AUDIT_WRITER_DATABASE_URL` | `minimarket_audit_append`, base de auditoría |
| `AUDIT_READER_DATABASE_URL` | `minimarket_audit_read`, base de auditoría |

Use contraseñas codificadas para URL cuando contengan caracteres reservados; los valores hexadecimales generados no requieren esa conversión. Mantenga las credenciales administrativas fuera del proceso de API en producción.

7. Configure `FRONTEND_URL` con el origen real del frontend, SMTP para recuperación, y la misma `IA_SERVICE_KEY` en Node y Python. El trabajo automático de IA requiere además `IA_EMPRESA_ID`, `IA_SUCURSAL_ID` e `IA_USUARIO_ID`; sin estos valores permanece desactivado. La sesión SQL del servicio IA aplica el contexto en cada transacción.
8. Inicie API y trabajador en terminales distintas, desde `backend`:

```powershell
npm run build
npm start
# Otra terminal:
npm run audit:worker
```

9. Para crear el único auditor, establezca por un canal protegido `AUDITOR_USERNAME`, `AUDITOR_EMAIL`, `AUDITOR_PASSWORD`, `AUDITOR_EMPRESA_ID`, `AUDITOR_SUCURSAL_ID` y `DATABASE_ADMIN_URL`, y ejecute `npm run audit:provision`. La migración inicial crea empresa `00000000-0000-4000-8000-000000000001` y sucursal `00000000-0000-4000-8000-000000000002`. No se inventaron otras sucursales ni se redistribuyeron datos existentes.

### Alternativa Docker

El `docker-compose.yml` conserva PostgreSQL 15 y el volumen comercial, añade el almacenamiento separado de auditoría y limita los puertos de BD al equipo local. **Para un volumen existente, `DB_ADMIN_PASSWORD` debe coincidir con su contraseña actual**; cambiar una variable no cambia la contraseña ya almacenada en PostgreSQL.

Desde la raíz, con `backend/.env` completado:

```powershell
docker compose --env-file backend/.env run --rm --build setup
docker compose --env-file backend/.env up -d --build
```

Compile primero `frontend/build/web` con `API_BASE_URL` apuntando al origen público `/api/v1`; Nginx sirve ese directorio. El Compose de desarrollo sirve HTTP: configure TLS antes de exponerlo fuera del entorno local. Se validó su sintaxis, no se desplegó la pila completa sobre datos reales.

## 4. Probar el acceso y las funciones

Desde `frontend`, para desarrollo local:

```powershell
flutter run -d chrome --web-port 8080 --dart-define=API_BASE_URL=http://localhost:3001/api/v1
```

- Mueva el mouse por las curvas, pulse y arrastre en una pantalla táctil; redimensione a escritorio, 390×844 y 320×568. Los controles deben seguir siendo utilizables y el formulario puede desplazarse.
- Active “reducir animaciones” en el sistema/navegador: el fondo debe permanecer estático.
- Ingrese como administrador. Tras validar la contraseña, escanee el QR con Authenticator, introduzca el código y guarde los diez códigos de recuperación. El QR vincula el segundo factor; no reemplaza la contraseña. En el mismo teléfono puede copiar la clave de configuración manual.
- Cierre sesión e ingrese de nuevo: ahora se solicita el código sin volver a mostrar el secreto. Un código ya aceptado o de recuperación usado debe rechazarse. Espere al siguiente código para entrar a auditoría después del login.
- En compras, cree un borrador, apruébelo y recíbalo. Sólo la recepción aumenta stock. La segunda recepción debe rechazarse. La API admite `lotes` con `compra_item_id`, `codigo` y `fecha_vencimiento`; la interfaz genera el lote automáticamente.
- Con el auditor, valide un nuevo TOTP, consulte eventos, verifique integridad y revise crecimiento/pendientes. Administrador y vendedor no pueden consultar ese módulo.
- Pruebe “¿Olvidaste tu contraseña?” con SMTP configurado. El enlace usa la navegación hash actual de Flutter y conserva el 2FA después de cambiar contraseña.

## 5. Anclas, archivo y conservación

Ejecute con la cuenta lectora y `AUDIT_HMAC_KEY`, desde `backend`:

```powershell
npm run audit:anchor -- RUTA_EXTERNA\ancla-2026-10-12.json
npm run audit:anchor -- --verify RUTA_EXTERNA\ancla-2026-10-12.json
npm run audit:archive -- 2026-10-01T00:00:00Z 2026-11-01T00:00:00Z RUTA_EXTERNA\octubre.jsonl
npm run audit:archive -- --verify RUTA_EXTERNA\octubre.jsonl
```

Reemplace `RUTA_EXTERNA` por almacenamiento confiable administrado independientemente. Programe el ancla diariamente y el archivo al cerrar cada período; el inicio es inclusivo y el fin exclusivo. El archivo necesita su `.manifest.json` para verificarse. Si una exportación falla y no genera manifiesto, no se considera un archivo completo. Antes de cerrar un período compruebe los pendientes de outbox: los eventos atrasados pueden incorporarse después.

No se configuró un proveedor externo ni un calendario de conservación porque no fueron proporcionados. No se borran eventos ni se purga automáticamente la outbox. Defina responsables, retención y restauración antes de retirar evidencia del almacenamiento activo. Una cadena local válida no detecta por sí sola que se eliminó su final completo: el contraste con un ancla externa anterior es necesario. Un superusuario puede deshabilitar triggers; la separación de cuentas y las anclas son parte esencial del control.

## 6. Verificaciones y límites

| Comprobación | Resultado |
|---|---|
| `npm run build` y `npm test` | Compilación correcta; 7 pruebas criptográficas/aplicación aprobadas. |
| Integración PostgreSQL 16 | Migraciones comercial/auditoría, 2FA obligatorio, OTP/recovery sin reuso, bloqueo, revocación, RLS, FK compuestas, historial protegido, auditor único y protegido, stock concurrente, rollback, compras/lotes, outbox ante caída, idempotencia, HMAC, inmutabilidad y archivo firmado comprobados. Un ancla externa detectó el borrado simulado del final de la cadena. |
| Recuperación | Token almacenado como hash, uso único y revocación comprobados con envío de correo simulado; no se enviaron correos reales. |
| Aprovisionamiento/arranque | Instalación repetible sin restablecer contraseñas; API compilada inicia con cuentas limitadas y protege rutas aun sin Redis. |
| Flutter | `flutter analyze` sin errores; 9 pruebas aprobadas: formulario, tamaños móviles/escritorio, MFA, recuperación, interacción, ausencia de reconstrucciones por fotograma y movimiento reducido. Capturas de referencia de escritorio y móvil. |
| Flutter Web | Compilación de aplicación completa; no se declara ensayo de carga ni cobertura total de todos los módulos. |
| Android | No se pudo compilar APK: el SDK Android no está instalado en la ruta configurada. No se probó un teléfono físico. |
| Python IA | Sintaxis comprobada. El entorno virtual existente apunta a un Python inexistente; debe recrearse antes de validar entrenamiento/inferencia completos. |
| Dependencias npm | `npm audit --omit=dev --audit-level=high` no pudo obtener avisos: falló la conexión TLS con registry.npmjs.org. Queda pendiente repetir esta comprobación; no se declara ausencia de vulnerabilidades de dependencias. |
| Operación real | Quedan dependencias del entorno: credenciales/conexiones reales, migración con respaldo, SMTP, HTTPS, almacenamiento externo de anclas y política de conservación. |

Las pruebas de integración requieren `TEST_POSTGRES_URL` apuntando exclusivamente a un servidor desechable; crean y eliminan sus propias bases de prueba. No prueban exhaustivamente cada funcionalidad histórica del proyecto. El análisis de normalización, sus excepciones y la revisión necesaria de datos antiguos están en [docs/NORMALIZACION.md](docs/NORMALIZACION.md).
