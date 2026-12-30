@echo off
rem No network? Loads the network drivers of the Windows installed on this PC (see load-network-drivers.ps1).
rem With a folder of .inf drivers instead:  load-network-drivers.cmd D:\drivers
title Network drivers
mode con cols=120 lines=40
if "%~1"=="" (powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0load-network-drivers.ps1") else (powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0load-network-drivers.ps1" -From "%~1")
echo.
pause
