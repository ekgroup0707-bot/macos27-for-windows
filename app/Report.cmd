@echo off
rem Collects logs into a macos27-report-*.txt file. Does not start, stop or change the VM.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0macos27.ps1" report
pause
