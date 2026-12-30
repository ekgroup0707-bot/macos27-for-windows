@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0fast.ps1" start -Full
echo.
pause
