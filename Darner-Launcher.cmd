@echo off
setlocal
if /i "%~1"=="check" (
    powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Darner-Launcher.ps1" -Check
    exit /b
)
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Darner-Launcher.ps1"
