@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0zhidao-qa.ps1" %*
exit /b %ERRORLEVEL%
