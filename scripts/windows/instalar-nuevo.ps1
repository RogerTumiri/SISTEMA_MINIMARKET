$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if ((Test-Path (Join-Path $root '.runtime/local-configured')) -or (Test-Path (Join-Path $root 'backend/.env'))) {
    throw 'Instalacion existente: utilice el procedimiento de actualizacion con respaldo.'
}
foreach ($command in @('node.exe','npm.cmd','docker.exe','python.exe')) { Get-Command $command -ErrorAction Stop | Out-Null }
Push-Location $root
try {
    # No tocar volumenes de otra instalacion en esta computadora.
    $volumes = docker volume ls --filter name=minimarket-local_ --format '{{.Name}}'
    if ($LASTEXITCODE -ne 0) { throw 'Abra Docker Desktop y espere a que este listo.' }
    if ($volumes) { throw 'Ya existen volumenes locales. No se modificaron; revise la instalacion existente.' }
    Push-Location backend
    try {
        npm.cmd ci
        if ($LASTEXITCODE -ne 0) { throw 'No se instalaron las dependencias Node.' }
        node.exe scripts/configure-local.js
        if ($LASTEXITCODE -ne 0) { throw 'No se pudo configurar.' }
    } finally { Pop-Location }
    docker compose -f docker-compose.local.yml --env-file backend/.env up -d --wait
    if ($LASTEXITCODE -ne 0) { throw 'No se iniciaron las bases.' }
    Push-Location backend
    try { npm.cmd run db:setup; if ($LASTEXITCODE -ne 0) { throw 'Fallo la preparacion de las bases.' } } finally { Pop-Location }
    & ./ia_service/instalar-deps.bat
    if ($LASTEXITCODE -ne 0) { throw 'No se instalaron las dependencias Python.' }
    & ./scripts/windows/instalar-inicio.ps1
    Write-Host 'Abra PredictStock y complete el asistente del negocio. Configure LAN con configurar-red.ps1 como administrador.'
} finally { Pop-Location }
