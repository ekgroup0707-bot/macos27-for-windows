@echo off
rem Double-click to check this PC, set up and start macOS 27.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0macos27.ps1" %*
if errorlevel 1 pause
