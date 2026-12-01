$ErrorActionPreference = 'Stop'
Start-ScheduledTask -TaskName 'PredictStock - Inicio local'
for ($i=0; $i -lt 120; $i++) {
    try {
        $web=Invoke-RestMethod 'http://127.0.0.1:8080/health-local' -TimeoutSec 2
        $api=Invoke-RestMethod 'http://127.0.0.1:3001/health' -TimeoutSec 2
        if ($web.service -eq 'minimarket-web' -and $api.service -eq 'minimarket-api') { Start-Process 'http://localhost:8080'; exit }
    } catch {}
    Start-Sleep -Seconds 2
}
throw 'El sistema no responde. Consulte .runtime/supervisor-error.log.'
