@echo off
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-Snapshot.ps1" %*
set "mod_status=%errorlevel%"
if not "%mod_status%"=="0" pause
exit /b %mod_status%
