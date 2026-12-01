param(
    [Parameter(Mandatory = $true)][string]$ServerUrl,
    [string]$AndroidSdk = (Join-Path $env:LOCALAPPDATA 'Android/sdk')
)
$ErrorActionPreference = 'Stop'
$projectDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$frontendDir = Join-Path $projectDir 'frontend'
if (!(Test-Path (Join-Path $frontendDir 'android/key.properties'))) { throw 'Prepare android/key.properties con una clave de firma privada antes de distribuir el APK.' }
$server = [Uri]$ServerUrl
if (!$server.IsAbsoluteUri -or $server.Scheme -notin @('http','https') -or $server.UserInfo -or
    $server.AbsolutePath -ne '/' -or $server.Query -or $server.Fragment) {
    throw 'Indica solo el origen del negocio, por ejemplo http://192.168.9.154:8080'
}
if ($server.Host -in @('localhost','127.0.0.1','0.0.0.0','::1')) {
    throw 'La app necesita la IP real de la PC, no localhost.'
}
$parsedAddress = $null
$isPrivate = $false
if ([System.Net.IPAddress]::TryParse($server.Host, [ref]$parsedAddress) -and
    $parsedAddress.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
    $octets = $parsedAddress.GetAddressBytes()
    $isPrivate = $octets[0] -eq 10 -or ($octets[0] -eq 192 -and $octets[1] -eq 168) -or
        ($octets[0] -eq 172 -and $octets[1] -ge 16 -and $octets[1] -le 31) -or ($octets[0] -eq 100 -and $octets[1] -ge 64 -and $octets[1] -le 127)
}
if ($server.Scheme -eq 'http' -and !$isPrivate) {
    throw 'HTTP se permite solo con una IP privada de la red local. Para Internet usa HTTPS.'
}
if (!(Test-Path -LiteralPath (Join-Path $AndroidSdk 'platforms'))) {
    throw 'Falta el SDK de Android. Instala Android Studio/SDK desde developer.android.com/studio y acepta su licencia antes de generar el APK.'
}
$env:ANDROID_HOME = $AndroidSdk
$origin = $server.GetLeftPart([UriPartial]::Authority)
$resourceDir = Join-Path $frontendDir 'android/app/src/lan/res/xml'
New-Item -ItemType Directory -Path $resourceDir -Force | Out-Null
$hostXml = [System.Security.SecurityElement]::Escape($server.Host)
$allowHttp = ($server.Scheme -eq 'http').ToString().ToLowerInvariant()
$networkConfig = "<?xml version=`"1.0`" encoding=`"utf-8`"?><network-security-config><base-config cleartextTrafficPermitted=`"true`"/><domain-config cleartextTrafficPermitted=`"$allowHttp`"><domain includeSubdomains=`"false`">$hostXml</domain></domain-config></network-security-config>"
[System.IO.File]::WriteAllText((Join-Path $resourceDir 'network_security_config.xml'), $networkConfig)
Push-Location $frontendDir
try {
    flutter.bat build apk --release --flavor lan --no-pub "--dart-define=API_BASE_URL=$origin/api/v1"
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo compilar el APK. Revisa el diagnóstico de Android.' }
} finally { Pop-Location }
$apk = Join-Path $frontendDir 'build/app/outputs/flutter-apk/app-lan-release.apk'
if (!(Test-Path -LiteralPath $apk)) { throw 'La compilación no produjo el APK esperado.' }
$downloadsDir = Join-Path $projectDir '.runtime/android'
New-Item -ItemType Directory -Path $downloadsDir -Force | Out-Null
Copy-Item -LiteralPath $apk -Destination (Join-Path $downloadsDir 'MiniMarket-Pro.apk') -Force
$release = @{
    sha256 = (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash.ToLowerInvariant()
    bytes = (Get-Item -LiteralPath $apk).Length
    serverUrl = $origin
    createdAt = [DateTime]::UtcNow.ToString('o')
}
$release | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $downloadsDir 'release.json') -Encoding UTF8
Write-Host "APK generado para $origin. En el teléfono abre PredictStock y pulsa Instalar app > Descargar Android."
Write-Host 'La PC debe seguir encendida. Puede cambiar el servidor desde Configurar servidor en el login móvil.'
