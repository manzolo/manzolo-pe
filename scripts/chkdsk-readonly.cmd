@echo off
rem chkdsk without /f: it reads and reports, it does not change the disk.
title Check a disk (read only)
echo list volume | diskpart
set /p D=Drive letter to check (without the colon): 
if "%D%"=="" exit /b
chkdsk %D%:
echo.
echo Nothing was changed. To repair: chkdsk %D%: /f
pause
