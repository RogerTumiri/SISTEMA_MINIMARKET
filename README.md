# PredictStock

Sistema de gestión para un minimarket independiente: ventas, caja, compras,
inventario, reportes y predicción de demanda. Funciona en la red local de la
tienda (y por Tailscale desde el celular).

## Uso diario (Windows)

| Archivo | Para qué |
|---|---|
| `iniciar-sistema.bat` | Inicia todo: bases de datos (Docker), API, web y servicio de predicción. Aplica migraciones pendientes con respaldo previo. |
| `configurar-correo.bat` | Configura la cuenta de correo que envía los códigos de recuperación de contraseña. |
| `crear-app-android.bat` | Compila la app Android para la red local. |

La app se abre en `http://localhost:8080` (o la IP del equipo en la red).

## Estructura

```
minimarket-system/
├── backend/          API Node.js + Express + TypeScript (PostgreSQL, Redis, Socket.IO)
│   ├── src/          Código de la API (módulos por dominio) y migraciones SQL
│   ├── scripts/      Mantenimiento: migraciones, respaldos, servidor web, catálogo y fotos
│   └── tests/        Pruebas (node:test)
├── frontend/         App Flutter (web y Android)
├── ia_service/       Servicio de predicción de demanda (Python + FastAPI)
├── scripts/windows/  Scripts de PowerShell que usan los .bat y el inicio automático
├── deploy/           Configuración de despliegue con Docker (nginx)
├── docs/             Documentación y evidencias
├── backups/          Respaldos de las bases de datos (no se versiona)
├── .runtime/         Estado y registros del sistema en ejecución (no se versiona)
├── tmp/              Archivos de trabajo descartables (no se versiona)
├── docker-compose.local.yml    Bases de datos y Redis para la instalación local
├── docker-compose.yml          Despliegue completo con Docker
└── .env.example      Plantilla de configuración (copiar a backend/.env)
```

## Desarrollo

```bash
cd backend && npm test          # pruebas de la API
cd frontend && flutter test     # pruebas de la app
cd ia_service && .venv/Scripts/python -m pytest -q
```

Respaldo manual y prueba de restauración:

```bash
cd backend && node scripts/backup-before-changes.cjs && node scripts/restore-test.cjs
```

## Documentación

| Documento | Contenido |
|---|---|
| [docs/EJECUCION_LOCAL.md](docs/EJECUCION_LOCAL.md) | Instalación y puesta en marcha local, primer acceso |
| [docs/MEJORAS_SEGURIDAD.md](docs/MEJORAS_SEGURIDAD.md) | Cuentas con privilegios mínimos, auditoría, acceso con QR/TOTP |
| [docs/APP_MOVIL.md](docs/APP_MOVIL.md) · [docs/ANDROID_LOCAL.md](docs/ANDROID_LOCAL.md) | App Android y uso desde el celular |
| [docs/NORMALIZACION.md](docs/NORMALIZACION.md) | Análisis de normalización de la base de datos |
| [docs/IMPORTACION_JUMBO.md](docs/IMPORTACION_JUMBO.md) | Importación del historial de la tienda |
| [docs/diagramas/](docs/diagramas/README.md) | Diagramas UML y entidad-relación |
| [docs/evidencias/](docs/evidencias/) | Evidencias, incluido el origen y licencia de las fotos de productos |

Documentación de la API (Swagger): `http://localhost:3001/api/docs`.

## Autor

Proyecto académico de Roger Tumiri Quispe.
