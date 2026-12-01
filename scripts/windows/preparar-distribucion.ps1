param([Parameter(Mandatory=$true)][string]$Destination)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$target = [IO.Path]::GetFullPath($Destination)
if (Test-Path $target) { throw 'Use una carpeta nueva; no se sobrescriben instalaciones.' }
Push-Location (Join-Path $root 'backend')
try { npm.cmd run build; if ($LASTEXITCODE -ne 0) { throw 'Fallo backend' } } finally { Pop-Location }
Push-Location (Join-Path $root 'frontend')
try { flutter.bat build web --no-pub --no-web-resources-cdn --pwa-strategy=none; if ($LASTEXITCODE -ne 0) { throw 'Fallo Flutter' } } finally { Pop-Location }
New-Item -ItemType Directory -Path $target | Out-Null
# Lista explicita: nunca copiar .env, .runtime, uploads, bases, modelos entrenados del negocio ni entornos virtuales.
$items = @('iniciar-sistema.bat','configurar-correo.bat','docker-compose.local.yml','scripts/windows','docs/EJECUCION_LOCAL.md','README.md',
 'backend/dist','backend/assets','backend/src/database','backend/scripts','backend/package.json','backend/package-lock.json','backend/tsconfig.json','backend/setup-database.js',
 'frontend/build/web','ia_service/app','ia_service/requirements.txt','ia_service/instalar-deps.bat')
foreach ($item in $items) {
    $source = Join-Path $root $item
    $dest = Join-Path $target $item
    if (Test-Path $source -PathType Container) {
        New-Item -ItemType Directory -Path $dest -Force | Out-Null
        Get-ChildItem -LiteralPath $source -Recurse -File | Where-Object { $_.FullName -notmatch '[\\/](__pycache__|models|trained_models)[\\/]' -and $_.Extension -notin @('.pyc','.pkl','.joblib') } | ForEach-Object {
            $relative = $_.FullName.Substring($source.Length).TrimStart('\','/')
            $out = Join-Path $dest $relative
            New-Item -ItemType Directory -Path (Split-Path $out -Parent) -Force | Out-Null
            Copy-Item -LiteralPath $_.FullName -Destination $out
        }
    } else {
        New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $source -Destination $dest
    }
}
Get-ChildItem $target -Recurse -File | ForEach-Object {
    [PSCustomObject]@{file=$_.FullName.Substring($target.Length+1);sha256=(Get-FileHash -LiteralPath $_.FullName).Hash}
} | ConvertTo-Json -Depth 3 | Set-Content (Join-Path $target 'manifest.json') -Encoding UTF8
Write-Host "Distribucion creada en $target. Instale dependencias en destino con instalar-nuevo.ps1."
