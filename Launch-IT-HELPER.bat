@echo off
setlocal
cd /d "%~dp0"
title IT-HELPER Portable Toolkit

net session >nul 2>&1
if errorlevel 1 (
    powershell.exe -NoLogo -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

if not exist "%~dp0IT-HELPER.ps1" (
    echo ERROR: IT-HELPER.ps1 was not found in:
    echo %~dp0
    pause
    exit /b 1
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0IT-HELPER.ps1"
set "ExitCode=%ERRORLEVEL%"

if not "%ExitCode%"=="0" (
    echo.
    echo IT-HELPER exited with error code: %ExitCode%
    pause
)

exit /b %ExitCode%
