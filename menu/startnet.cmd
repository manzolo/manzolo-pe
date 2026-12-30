@echo off
rem Manzolo PE: start WinPE, then the shell. If the shell is missing or fails, the old menu; then this prompt.
rem Type "shell" or "menu" to open them again.
wpeinit
rem WinPE can leave a large NTFS partition (the Windows of this PC, often) without a drive letter: give it one.
if exist X:\ManzoloPE\Scripts\mount-data.ps1 powershell -NoProfile -ExecutionPolicy Bypass -File X:\ManzoloPE\Scripts\mount-data.ps1 -Quiet
title Manzolo PE
if not exist X:\ManzoloPE\Shell\ManzoloShell.exe goto menu
start "" /wait X:\ManzoloPE\Shell\ManzoloShell.exe
if not errorlevel 1 goto end
echo The shell ended with an error (X:\ManzoloPE\Shell\shell.log): opening the menu.
:menu
call X:\ManzoloPE\menu.cmd
:end
echo Type "shell" for the desktop, "menu" for the menu, "wpeutil reboot" to restart.
