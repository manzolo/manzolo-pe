@echo off
rem sfc on an installed Windows that is not running. It REPAIRS the system files it finds damaged.
title System files check, offline
call "%~dp0find-windows.cmd"
set /p D=Drive letter of the Windows to check (without the colon): 
if "%D%"=="" exit /b
if not exist %D%:\Windows\System32\config\SOFTWARE (echo No Windows on %D%: & pause & exit /b)
echo This repairs damaged system files on %D%:\Windows. Close this window to stop.
pause
sfc /scannow /offbootdir=%D%:\ /offwindir=%D%:\Windows
pause
