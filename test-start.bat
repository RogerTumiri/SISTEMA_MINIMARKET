@echo off
set "SCRIPT_DIR=%~dp0"
echo Directorio: "%SCRIPT_DIR%backend"
cd /d "%SCRIPT_DIR%backend"
start "MiniMarket - Backend API" cmd /k "npm run dev"
