@echo off
set "SCRIPT_DIR=%~dp0"
echo Starting in: "%SCRIPT_DIR%backend"
start "MiniMarket - Backend API" /D "%SCRIPT_DIR%backend" cmd /k "npm run dev"
