@echo off
rem First aid guide: symptoms, causes and the commands to type (first-aid.txt).
rem   first-aid         the window with the search; if it cannot open, the guide in Notepad
rem   first-aid /text   the guide in Notepad
if /i "%~1"=="/text" goto text
powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0first-aid.ps1"
if not errorlevel 1 exit /b 0
:text
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0first-aid.ps1" -Text
