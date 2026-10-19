# MiniMarket Pro en este equipo

La instalación local usa PostgreSQL 16 y Redis en Docker, y ejecuta la API,
el trabajador de auditoría, Python y Flutter Web en Windows. Los volúmenes
`minimarket-local_core_data`, `minimarket-local_audit_data` y
`minimarket-local_redis_data` conservan los datos entre reinicios.

## Iniciar

Abra `iniciar-sistema.bat` en la raíz del proyecto. También puede ejecutar:

```powershell
.\iniciar-local.ps1
```

Abra http://localhost:8080. La API está en http://localhost:3001/health y
la IA en http://localhost:8001/health. Los servicios sólo escuchan en el
equipo local. Los registros y los identificadores de procesos están en
`.runtime/`, excluido de Git. El inicio no ejecuta migraciones ni cambia claves.
Si modifica código, vuelva a compilar antes de reiniciar los procesos que cambió.

La web incluye **Instalar app**. Para instalarla en Android o iPhone y acceder
desde fuera del negocio se necesita una dirección HTTPS accesible desde esos
dispositivos. Consulte [APP_MOVIL.md](APP_MOVIL.md).

## Acceso

Las credenciales iniciales están en `backend/.env`:

- Administrador: `ADMIN_INITIAL_USERNAME` y `ADMIN_INITIAL_PASSWORD`.
- Auditor: `AUDITOR_USERNAME` y `AUDITOR_PASSWORD`.

En el primer ingreso, escanee el QR con Google Authenticator o Microsoft
Authenticator, introduzca el código de seis dígitos y guarde los códigos
de recuperación. Las claves iniciales no se restablecen al iniciar el sistema;
si cambia una contraseña desde la aplicación, la nueva es la que debe usar.

## Primera instalación en otro equipo

Requiere Docker Desktop, Node >=24.7, Flutter y Python 3.12.
Este procedimiento crea una instalación nueva. Para una base existente,
siga `MEJORAS_SEGURIDAD.md` y prepare antes un respaldo restaurable.

```powershell
cd backend
npm ci
cd ..
node backend/scripts/configure-local.js
docker compose -f docker-compose.local.yml --env-file backend/.env up -d --wait
cd backend
npm run db:setup
npm run audit:provision
cd ../ia_service
.\instalar-deps.bat
cd ../frontend
flutter pub get
cd ..
.\iniciar-local.ps1 -Rebuild
```

`configure-local.js` conserva una copia de la configuración anterior en
`.runtime/` y genera credenciales aleatorias una sola vez. No publique
ese directorio ni archivos `.env`. No borre los volúmenes Docker para reiniciar.

La recuperación por correo requiere una cuenta SMTP real configurada. El
aprovisionamiento local no configura correo externo ni un despliegue HTTPS.
