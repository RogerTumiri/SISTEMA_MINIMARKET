@echo off
setlocal
cd /d "%~dp0"
echo MiniMarket - inicio local completo
powershell.exe -NoProfile -File "%~dp0iniciar-local.ps1"
if errorlevel 1 pause
endlocal
