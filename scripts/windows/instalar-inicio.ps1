param([switch]$Disable)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$name = 'PredictStock - Inicio local'
if ($Disable) { Disable-ScheduledTask -TaskName $name | Out-Null; Write-Host 'Inicio automatico desactivado; datos conservados.'; exit }
foreach ($file in @('backend/dist/main.js','frontend/build/web/main.dart.js','.runtime/local-configured')) {
    if (!(Test-Path (Join-Path $root $file))) { throw "Prepare la instalacion: falta $file" }
}
$identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$existing = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
$script = Join-Path $PSScriptRoot 'supervisar.ps1'
$arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""
if ($existing -and $existing.Actions.Arguments -ne $arguments) { throw 'Existe otra instalacion con esta tarea. No se sobrescribio.' }
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arguments -WorkingDirectory $root
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $identity
$principal = New-ScheduledTaskPrincipal -UserId $identity -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
$shortcutPath = Join-Path ([Environment]::GetFolderPath('Desktop')) 'PredictStock.lnk'
if (Test-Path $shortcutPath) { Copy-Item -LiteralPath $shortcutPath -Destination "$shortcutPath.before-local-$(Get-Date -Format yyyyMMddHHmmss)" }
$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcutPath)
$shortcut.TargetPath = 'powershell.exe'
$shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'abrir.ps1')`""
$shortcut.WorkingDirectory = $root
$shortcut.WindowStyle = 7
$shortcut.Save()
Write-Host 'Inicio al entrar a Windows y acceso directo preparados.'
