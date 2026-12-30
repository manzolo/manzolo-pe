@echo off
rem Windows does not start: diagnosis and guided repair of the boot.
rem   boot-repair            the window with buttons (boot-repair-gui.ps1); if it cannot open, the text version
rem   boot-repair /text      the text version in this prompt (boot-repair.ps1)
rem   boot-repair -Report F  text version with its own options
if not "%~1"=="" goto text
rem -WindowStyle Hidden puts this prompt away while the window is open; the text version brings it back.
powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0boot-repair-gui.ps1"
if not errorlevel 1 exit /b 0
:text
set BR_ARGS=%*
if /i "%~1"=="/text" set BR_ARGS=
mode con cols=124 lines=38
powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Normal -File "%~dp0boot-repair.ps1" %BR_ARGS%
