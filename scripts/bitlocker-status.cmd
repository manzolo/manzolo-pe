@echo off
rem BitLocker state of every volume (needs the WinPE-SecureStartup component).
title BitLocker status
manage-bde -status
echo.
echo To unlock with the recovery key: manage-bde -unlock D: -RecoveryPassword 111111-222222-...
pause
