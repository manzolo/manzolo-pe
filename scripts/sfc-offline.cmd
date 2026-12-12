@echo off
rem sfc on an installed Windows that is not running. It REPAIRS the system files it finds damaged.
title Repair system files, offline (sfc)
call "%~dp0find-windows.cmd"
set /p D=Drive letter of the Windows to repair (without the colon): 
if "%D%"=="" exit /b
if not exist %D%:\Windows\System32\config\SOFTWARE (echo No Windows on %D%: & pause & exit /b)
echo sfc REPAIRS: it replaces the damaged system files it finds on %D%:\Windows.
echo Save the data first if they matter. Close this window to stop.
pause
sfc /scannow /offbootdir=%D%:\ /offwindir=%D%:\Windows
pause
