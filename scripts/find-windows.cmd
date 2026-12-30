@echo off
rem Lists the drives that hold a Windows installation (drive letters in WinPE differ from the installed system).
title Where is Windows?
rem A partition without a drive letter cannot be seen: give one to the large NTFS ones first.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0mount-data.ps1" -Quiet
set found=
for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z) do if exist %%D:\Windows\System32\config\SOFTWARE (echo   %%D:  has a Windows installation & set found=1)
if not defined found echo   No Windows installation found. A BitLocker drive shows up only after unlocking: manage-bde -status
echo.
echo list volume | diskpart
echo.
pause
