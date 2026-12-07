@echo off
rem Double-click installer for Windows: runs install.ps1 for the current user.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
echo.
pause
