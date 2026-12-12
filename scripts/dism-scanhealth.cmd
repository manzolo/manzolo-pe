@echo off
rem DISM /ScanHealth on an installed Windows: it only reports whether the component store is damaged.
title Image health, offline
call "%~dp0find-windows.cmd"
set /p D=Drive letter of the Windows to check (without the colon): 
if "%D%"=="" exit /b
Dism /Image:%D%:\ /Cleanup-Image /ScanHealth
echo.
echo Nothing was changed. To repair, with a matching install.wim as source: Dism /Image:%D%:\ /Cleanup-Image /RestoreHealth /Source:...
pause
