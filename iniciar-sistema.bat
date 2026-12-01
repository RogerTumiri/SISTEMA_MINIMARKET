@echo off
setlocal
cd /d "%~dp0"
echo PredictStock - inicio local completo
powershell.exe -NoProfile -File "%~dp0scripts\windows\iniciar-local.ps1"
if errorlevel 1 pause
endlocal
