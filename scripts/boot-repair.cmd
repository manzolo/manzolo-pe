@echo off
rem Windows does not start: diagnosis and guided repair of the boot (see boot-repair.ps1).
mode con cols=124 lines=38
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0boot-repair.ps1" %*
