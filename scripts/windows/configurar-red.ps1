param([switch]$Tailscale)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$admin = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (!$admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Abra PowerShell como administrador para configurar la red.' }
if ($Tailscale) {
    $ts = Join-Path $env:ProgramFiles 'Tailscale/tailscale.exe'
    if (!(Test-Path $ts)) { throw 'Instale Tailscale y vincule el equipo a su cuenta.' }
    & $ts status
    if ($LASTEXITCODE -ne 0) { throw 'Inicie sesion en Tailscale.' }
    $previous = & $ts serve status --json
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo revisar la publicacion existente.' }
    if (($previous | ConvertFrom-Json).PSObject.Properties.Name.Count -gt 0) { throw 'Ya existe una publicacion Serve. Revisela antes de cambiarla; no se sobrescribio.' }
    & $ts set --unattended=true
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo activar el modo desatendido.' }
    & $ts serve --bg http://127.0.0.1:8080
    if ($LASTEXITCODE -ne 0) { throw 'Complete la habilitacion de HTTPS indicada por Tailscale y repita.' }
    & $ts serve status
    exit
}
$envFile = Join-Path $root '.runtime/web.env'
$content = if (Test-Path $envFile) { Get-Content $envFile -Raw } else { '' }
if (Test-Path $envFile) { Copy-Item -LiteralPath $envFile -Destination "$envFile.before-lan-$(Get-Date -Format yyyyMMddHHmmss)" }
$content = ($content -replace '(?m)^WEB_HTTP_HOST=.*\r?\n?', '') + "`nWEB_HTTP_HOST=0.0.0.0`n"
[IO.File]::WriteAllText($envFile,$content)
if (!(Get-NetFirewallRule -Name 'PredictStock-LAN' -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name 'PredictStock-LAN' -DisplayName 'PredictStock LAN' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8080 -RemoteAddress LocalSubnet -Profile Private -ErrorAction Stop | Out-Null
}
Write-Host 'LAN preparada para redes privadas. Reinicie el servidor web para aplicar cambios de escucha.'
