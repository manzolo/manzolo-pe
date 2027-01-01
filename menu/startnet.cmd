@echo off
rem Manzolo PE: start WinPE, then the shell. If the shell is missing or fails, the old menu; then this prompt.
rem Type "shell" or "menu" to open them again.
wpeinit
rem WinPE can leave a large NTFS partition (the Windows of this PC, often) without a drive letter: give it one.
if exist X:\ManzoloPE\Scripts\mount-data.ps1 powershell -NoProfile -ExecutionPolicy Bypass -File X:\ManzoloPE\Scripts\mount-data.ps1 -Quiet
rem Command line tools (smartctl, wimlib, Sysinternals): their folders go in the PATH, so they answer from any prompt.
if exist X:\ManzoloPE\cli-path.txt for /f "usebackq delims=" %%p in ("X:\ManzoloPE\cli-path.txt") do call :addpath "%%p"
rem WinPE has neither OpenGL nor Direct2D. GTK programs (Manzolo Commander, Manzolo Notepad, Manzolo System Info) need the first to start:
rem Mesa's opengl32.dll is in the PATH above. And they draw text through the second unless told to use FreeType.
set PANGOCAIRO_BACKEND=fc
rem WinPE is in English whatever the language it was built for: Manzolo System Info is told the language here.
set PELANG=
if exist X:\ManzoloPE\lang.txt set /p PELANG=<X:\ManzoloPE\lang.txt
if /i "%PELANG:~0,2%"=="it" set MANZOLO_SYSINFO_LANGUAGE=it
set PELANG=
set VER=
if exist X:\ManzoloPE\version.txt set /p VER=<X:\ManzoloPE\version.txt
title Manzolo PE %VER%
if not exist X:\ManzoloPE\Shell\ManzoloShell.exe goto menu
start "" /wait X:\ManzoloPE\Shell\ManzoloShell.exe
if not errorlevel 1 goto end
echo The shell ended with an error (X:\ManzoloPE\Shell\shell.log): opening the menu.
:menu
call X:\ManzoloPE\menu.cmd
:end
echo Type "shell" for the desktop, "menu" for the menu, "wpeutil reboot" to restart.
goto :eof

:addpath
rem %1 is a folder; one that starts with ? is looked for on every drive (the stick or the ISO)
set "P=%~1"
if not "%P:~0,1%"=="?" (set "PATH=%PATH%;%P%" & goto :eof)
for %%d in (C D E F G H I J K L M N O P Q R S T U V W Y Z) do if exist "%%d%P:~1%\" set "FOUND=%%d%P:~1%"
if defined FOUND set "PATH=%PATH%;%FOUND%"
set FOUND=
goto :eof
