param([switch]$Rebuild)
$ErrorActionPreference = 'Stop'
$projectRoot = $PSScriptRoot
$runtimeDir = Join-Path $projectRoot '.runtime'
$backendDir = Join-Path $projectRoot 'backend'
$frontendDir = Join-Path $projectRoot 'frontend'
$iaDir = Join-Path $projectRoot 'ia_service'
New-Item -ItemType Directory -Path $runtimeDir -Force | Out-Null
$env:MPLCONFIGDIR = Join-Path $runtimeDir 'matplotlib'
Set-Location $projectRoot
if (!(Test-Path (Join-Path $runtimeDir 'local-configured'))) {
    throw 'Prepare el entorno siguiendo docs/EJECUCION_LOCAL.md antes del primer inicio.'
}
if (!(Get-Command docker.exe -ErrorAction SilentlyContinue)) {
    throw 'No se encontró Docker. Instale o repare Docker Desktop y vuelva a intentar.'
}
function Test-DockerReady {
    # En Windows PowerShell, la salida de error de docker puede convertirse en
    # una excepción cuando ErrorActionPreference es Stop.
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & docker.exe info --format '{{.ServerVersion}}' *> $null
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    } finally {
        $ErrorActionPreference = $previousPreference
    }
}
if (!(Test-DockerReady)) {
    Write-Host 'Iniciando Docker Desktop...'
    $dockerCommand = (Get-Command docker.exe).Source
    $dockerRoot = Split-Path (Split-Path (Split-Path $dockerCommand -Parent) -Parent) -Parent
    $desktopExe = Join-Path $dockerRoot 'Docker Desktop.exe'
    if (!(Test-Path $desktopExe)) {
        $desktopExe = Join-Path ${env:ProgramFiles} 'Docker/Docker/Docker Desktop.exe'
    }
    if (!(Test-Path $desktopExe)) {
        throw 'No se encontró Docker Desktop. Repare su instalación para iniciar PostgreSQL y Redis.'
    }
    Start-Process -FilePath $desktopExe -WindowStyle Hidden | Out-Null
    for ($attempt = 0; $attempt -lt 60 -and !(Test-DockerReady); $attempt++) {
        Start-Sleep -Seconds 2
    }
    if (!(Test-DockerReady)) {
        throw 'Docker Desktop no pudo iniciar su motor Linux. Abra Docker Desktop y revise WSL 2; después vuelva a ejecutar iniciar-sistema.bat.'
    }
}
docker compose -f docker-compose.local.yml --env-file backend/.env up -d --wait
if ($LASTEXITCODE -ne 0) { throw 'No se pudieron iniciar las bases locales.' }
if ($Rebuild -or !(Test-Path (Join-Path $backendDir 'dist/main.js'))) {
    Push-Location $backendDir
    try { npm.cmd run build; if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación de la API.' } }
    finally { Pop-Location }
}
if ($Rebuild -or !(Test-Path (Join-Path $frontendDir 'build/web/index.html')) -or
    !(Test-Path (Join-Path $frontendDir 'build/web/main.dart.js'))) {
    Push-Location $frontendDir
    try {
        flutter.bat build web --no-pub --no-web-resources-cdn --pwa-strategy=none
        if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación de Flutter.' }
    } finally { Pop-Location }
}
$nodeExe = (Get-Command node.exe).Source
$pythonExe = Join-Path $iaDir '.venv/Scripts/python.exe'
if (!(Test-Path $pythonExe)) { throw 'Prepare Python con ia_service/instalar-deps.bat.' }
function Start-LocalService($name, $exe, $arguments, $directory, $healthUrl, $expectedService) {
    $stateFile = Join-Path $runtimeDir "$name.json"
    if ($healthUrl) {
        $health = $null
        try { $health = Invoke-RestMethod $healthUrl -TimeoutSec 5 } catch {}
        if ($health) {
            if ($health.service -ne $expectedService) { throw "El puerto de $name está ocupado por otro servicio." }
            Write-Host "$name ya está disponible."
            return
        }
    } elseif (Test-Path $stateFile) {
        $state = Get-Content $stateFile -Raw | ConvertFrom-Json
        $existing = Get-Process -Id $state.pid -ErrorAction SilentlyContinue
        if ($existing -and $existing.StartTime.ToUniversalTime() -eq ([DateTime]$state.started).ToUniversalTime()) {
            Write-Host "$name ya está iniciado."
            return
        }
    }
    $process = Start-Process -FilePath $exe -ArgumentList $arguments -WorkingDirectory $directory -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput (Join-Path $runtimeDir "$name.log") -RedirectStandardError (Join-Path $runtimeDir "$name.error.log")
    @{ pid = $process.Id; started = $process.StartTime.ToUniversalTime().ToString('o') } | ConvertTo-Json | Set-Content $stateFile
    for ($attempt = 0; $attempt -lt 45; $attempt++) {
        if ($process.HasExited) {
            # Otro inicio puede haber dejado listo el mismo servicio mientras
            # este proceso intentaba ocupar su puerto.
            if ($healthUrl) {
                $health = $null
                try { $health = Invoke-RestMethod $healthUrl -TimeoutSec 5 } catch {}
                if ($health -and $health.service -eq $expectedService) {
                    Write-Host "$name ya está disponible."
                    return
                }
            }
            throw "$name terminó. Revise .runtime/$name.error.log."
        }
        if (!$healthUrl) { Write-Host "$name iniciado."; return }
        $health = $null
        try { $health = Invoke-RestMethod $healthUrl -TimeoutSec 2 } catch {}
        if ($health -and $health.service -eq $expectedService) { Write-Host "$name disponible."; return }
        Start-Sleep -Seconds 1
    }
    throw "$name no respondió. Revise .runtime/$name.error.log."
}
Start-LocalService 'api' $nodeExe @('scripts/start.js') $backendDir 'http://127.0.0.1:3001/health' 'minimarket-api'
Start-LocalService 'audit-worker' $nodeExe @('dist/modules/auditoria/worker.js') $backendDir $null $null
Start-LocalService 'ia' $pythonExe @('-m', 'uvicorn', 'app.main:app', '--host', '127.0.0.1', '--port', '8001') $iaDir 'http://127.0.0.1:8001/health' 'minimarket-ia'
Start-LocalService 'web' $nodeExe @('scripts/serve-web.js') $backendDir 'http://127.0.0.1:8080/health-local' 'minimarket-web'
Write-Host 'MiniMarket Pro disponible en http://localhost:8080'
Start-Process 'http://localhost:8080' | Out-Null
