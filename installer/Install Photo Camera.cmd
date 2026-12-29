@echo off
setlocal
rem Start Windows PowerShell with its default modules even from a PowerShell 7 shell.
set "PSModulePath="
if not "%~1"=="" (
    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Photo-Camera.ps1" -GamePath "%~1"
    exit /b
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Photo-Camera.ps1"
set "result=%errorlevel%"
pause
exit /b %result%
