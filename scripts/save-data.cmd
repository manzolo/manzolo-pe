@echo off
rem Save the data before repairing: a guided copy to another drive (see save-data.ps1).
mode con cols=120 lines=45
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0save-data.ps1"
