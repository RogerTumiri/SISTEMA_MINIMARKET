$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$mailScript = Join-Path $projectRoot 'backend/scripts/configure-recovery-mail.cjs'
$nodeExe = (Get-Command node.exe).Source
$form = New-Object System.Windows.Forms.Form
$form.Text = 'PredictStock - Configurar correo'
$form.ClientSize = New-Object System.Drawing.Size(540, 370)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font('Segoe UI', 10)
$heading = New-Object System.Windows.Forms.Label
$heading.Text = 'Cuenta remitente: enviara codigos de verificacion y recuperacion'
$heading.Location = New-Object System.Drawing.Point(24, 20)
$heading.Size = New-Object System.Drawing.Size(490, 40)
$form.Controls.Add($heading)
$email = New-Object System.Windows.Forms.TextBox
$email.Location = New-Object System.Drawing.Point(24, 68)
$email.Size = New-Object System.Drawing.Size(490, 28)
try {
    $publicConfig = & $nodeExe $mailScript --public | ConvertFrom-Json
    $email.Text = $publicConfig.user
} catch { $email.Text = '' }
$form.Controls.Add($email)
$passwordLabel = New-Object System.Windows.Forms.Label
$passwordLabel.Text = 'Contrasena de aplicacion de Google (16 caracteres)'
$passwordLabel.Location = New-Object System.Drawing.Point(24, 112)
$passwordLabel.Size = New-Object System.Drawing.Size(490, 25)
$form.Controls.Add($passwordLabel)
$password = New-Object System.Windows.Forms.TextBox
$password.UseSystemPasswordChar = $true
$password.Location = New-Object System.Drawing.Point(24, 142)
$password.Size = New-Object System.Drawing.Size(490, 28)
$form.Controls.Add($password)
$link = New-Object System.Windows.Forms.LinkLabel
$link.Text = 'Abrir Google para crear una contrasena de aplicacion'
$link.Location = New-Object System.Drawing.Point(24, 182)
$link.Size = New-Object System.Drawing.Size(490, 30)
$link.add_LinkClicked({ Start-Process 'https://myaccount.google.com/apppasswords' })
$form.Controls.Add($link)
$status = New-Object System.Windows.Forms.Label
$status.Text = 'Se configura una sola vez para toda la tienda. Usa una contrasena de aplicacion de Google, no la de PredictStock ni tu clave habitual de Gmail. Se guarda solo en este equipo.'
$status.Location = New-Object System.Drawing.Point(24, 222)
$status.Size = New-Object System.Drawing.Size(490, 75)
$form.Controls.Add($status)
$save = New-Object System.Windows.Forms.Button
$save.Text = 'Guardar y activar'
$save.Location = New-Object System.Drawing.Point(324, 310)
$save.Size = New-Object System.Drawing.Size(190, 36)
$form.AcceptButton = $save
$form.Controls.Add($save)
$save.add_Click({
    $save.Enabled = $false
    $status.Text = 'Verificando la conexion con Google...'
    [System.Windows.Forms.Application]::DoEvents()
    $process = $null
    try {
        $start = New-Object System.Diagnostics.ProcessStartInfo
        $start.FileName = $nodeExe
        $start.Arguments = '"' + $mailScript + '"'
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        # Node escribe en UTF-8: sin esto las tildes salen como simbolos raros.
        $start.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $process = [System.Diagnostics.Process]::Start($start)
        $process.StandardInput.WriteLine((@{user=$email.Text;password=$password.Text} | ConvertTo-Json -Compress))
        $process.StandardInput.Close()
        if (!$process.WaitForExit(30000)) { $process.Kill(); throw 'Timeout' }
        $result = $process.StandardOutput.ReadToEnd() | ConvertFrom-Json
        $status.Text = $result.message
        if ($result.ok) {
            $password.Clear()
            $status.Text = 'Cuenta verificada. Activando el correo en PredictStock...'
            [System.Windows.Forms.Application]::DoEvents()
            $runtimeDir = Join-Path $projectRoot '.runtime'
            [IO.Directory]::CreateDirectory($runtimeDir) | Out-Null
            $launcher = Join-Path $PSScriptRoot 'iniciar-local.ps1'
            $activation = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $launcher + '"'), '-NoBrowser') -WindowStyle Hidden -Wait -PassThru -RedirectStandardOutput (Join-Path $runtimeDir 'mail-activation.log') -RedirectStandardError (Join-Path $runtimeDir 'mail-activation.error.log')
            if ($activation.ExitCode -ne 0) {
                $status.Text = 'Cuenta guardada, pero no se pudo reiniciar el servidor. Abre iniciar-sistema.bat para activar el cambio.'
                return
            }
            [System.Windows.Forms.MessageBox]::Show('Correo activado. Vuelve a Recuperar acceso y solicita un codigo con el correo registrado en tu usuario.', 'Correo verificado') | Out-Null
            $form.Close()
        }
    } catch { $status.Text = 'No se pudo verificar. Revisa los datos y la conexion e intenta nuevamente.' }
    finally { if ($process) { $process.Dispose() }; $save.Enabled = $true }
})
[void]$form.ShowDialog()
$password.Clear()
$form.Dispose()
