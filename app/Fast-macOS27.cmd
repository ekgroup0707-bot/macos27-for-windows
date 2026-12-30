@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0fast.ps1" %*
echo.
pause
