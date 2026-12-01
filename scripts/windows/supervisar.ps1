$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$mutex = New-Object Threading.Mutex($false, 'Local\PredictStockSupervisor')
if (!$mutex.WaitOne(0)) { exit 0 }
try {
    while ($true) {
        try { & (Join-Path $root 'scripts/windows/iniciar-local.ps1') -Production -NoBrowser }
        catch { $_.Exception.Message | Out-File (Join-Path $root '.runtime/supervisor-error.log') -Append -Encoding utf8 }
        Start-Sleep -Seconds 30
    }
} finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
