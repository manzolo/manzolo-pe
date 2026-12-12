<#
.SYNOPSIS
  Manzolo PE base: builds a WinPE ISO from scratch with Microsoft's ADK.

.DESCRIPTION
  Runs on any Windows 10/11 or Windows Server (amd64), as administrator, with no window needed
  (it works over SSH and in CI). Re-runnable: what is already downloaded or installed is skipped,
  the work folder is rebuilt.
    1. Windows ADK 10.1.26100 (Deployment Tools only: ~100 MB instead of ~2 GB)
    2. WinPE add-on, same version (the two must match)
    3. copype amd64 -> Dism mount -> optional packages + language packs -> keyboard -> commit
    4. MakeWinPEMedia /ISO -> <Work>\ManzoloPE-base.iso (~540 MB), with its sha256 next to it
  Log: <Work>\build.log (DISM's own log: C:\Windows\Logs\DISM\dism.log).

.PARAMETER Work
  Work folder. Default C:\ManzoloPE.
.PARAMETER Packages
  Optional components to add, space separated, in dependency order.
.PARAMETER Lang
  Language pack added for every component (a folder of WinPE_OCs). Default en-us.
.PARAMETER InputLocale
  Keyboard layout, as DISM /Set-InputLocale wants it. Default en-US; Italian is 0410:00000410.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File build-manzolo-pe.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File build-manzolo-pe.ps1 -Lang it-it -InputLocale 0410:00000410

.NOTES
  Exit codes: 0 ok, 1 ADK or add-on install failed, 2 copype or mount, 3 a package, 4 keyboard,
  5 commit, 6 ISO, 7 no ISO at the end.
  A newer ADK: change the two links below, both together
  (https://learn.microsoft.com/windows-hardware/get-started/adk-install).
#>
param(
    [string]$Work = 'C:\ManzoloPE',
    [string]$Packages = 'WinPE-WMI WinPE-NetFX WinPE-Scripting WinPE-PowerShell WinPE-StorageWMI WinPE-DismCmdlets',
    [string]$Lang = 'en-us',
    [string]$InputLocale = 'en-US'
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is many times faster without the bar
$AdkUrl   = 'https://go.microsoft.com/fwlink/?linkid=2289980'   # adksetup.exe, ADK 10.1.26100
$WinPEUrl = 'https://go.microsoft.com/fwlink/?linkid=2289981'   # adkwinpesetup.exe, same version
$Kit = 'C:\Program Files (x86)\Windows Kits\10\Assessment and Deployment Kit'
$Dl  = "$Work\download"; $Pe = "$Work\WinPE_amd64"; $Iso = "$Work\ManzoloPE-base.iso"

New-Item -ItemType Directory -Force $Dl | Out-Null
$Log = "$Work\build.log"
Set-Content $Log "Manzolo PE base, $(Get-Date -Format s)" -Encoding Ascii
function T($m) { $l = "{0:HH:mm:ss} {1}" -f (Get-Date), $m; Write-Host $l; Add-Content $Log $l -Encoding Ascii }

function Install($name, $url, $exe, $feature, $probe) {
    if (Test-Path $probe) { T "$name already installed"; return }
    if (-not (Test-Path "$Dl\$exe")) { T "downloading $name"; Invoke-WebRequest $url -OutFile "$Dl\$exe" -UseBasicParsing }
    T "installing $name"
    $p = Start-Process "$Dl\$exe" -ArgumentList "/quiet /norestart /ceip off /features $feature" -Wait -PassThru
    if ($p.ExitCode -ne 0 -or -not (Test-Path $probe)) { T "${name}: install failed (exit $($p.ExitCode))"; exit 1 }
}
Install 'ADK (Deployment Tools)' $AdkUrl 'adksetup.exe' 'OptionId.DeploymentTools' "$Kit\Deployment Tools\DandISetEnv.bat"
Install 'WinPE add-on' $WinPEUrl 'adkwinpesetup.exe' 'OptionId.WindowsPreinstallationEnvironment' "$Kit\Windows Preinstallation Environment\copype.cmd"

# A mount left behind by a broken run blocks copype: discard it.
$ErrorActionPreference = 'Continue'
if (Test-Path "$Pe\mount\Windows") { T 'discarding a leftover mount'; & dism.exe /Unmount-Image /MountDir:"$Pe\mount" /Discard | Out-Null }
& dism.exe /Cleanup-Wim | Out-Null
$ErrorActionPreference = 'Stop'
if (Test-Path $Pe) { Remove-Item -Recurse -Force $Pe }

# The build runs in cmd, inside the ADK's own environment ("Deployment and Imaging Tools Environment").
$loop = ($Packages -split '\s+' | Where-Object { $_ } | ForEach-Object {
    "Dism /Image:`"$Pe\mount`" /Add-Package /PackagePath:`"%OC%\$_.cab`" /PackagePath:`"%OC%\$Lang\${_}_$Lang.cab`" || exit /b 3"
}) -join "`r`n"
$bat = @"
@echo off
call "$Kit\Deployment Tools\DandISetEnv.bat" >nul
call copype amd64 "$Pe" || exit /b 2
Dism /Mount-Image /ImageFile:"$Pe\media\sources\boot.wim" /Index:1 /MountDir:"$Pe\mount" || exit /b 2
set OC=%WinPERoot%\amd64\WinPE_OCs
$loop
Dism /Image:"$Pe\mount" /Set-InputLocale:$InputLocale || exit /b 4
Dism /Unmount-Image /MountDir:"$Pe\mount" /Commit || exit /b 5
call MakeWinPEMedia /ISO /F "$Pe" "$Iso" || exit /b 6
"@
Set-Content "$Work\build.cmd" $bat -Encoding Ascii
T "building: copype, packages + $Lang, keyboard $InputLocale, commit, ISO"
# cmd does the redirection itself: DISM's progress on stderr never becomes a PowerShell error.
cmd /c "`"$Work\build.cmd`" >> `"$Log`" 2>&1"
$rc = $LASTEXITCODE
if ($rc -ne 0 -or -not (Test-Path $Iso)) {
    if (-not $rc) { $rc = 7 }
    T "build failed at step $rc (see $Log)"; exit $rc
}
$h = (Get-FileHash $Iso -Algorithm SHA256).Hash.ToLower()
Set-Content "$Iso.sha256" "$h  ManzoloPE-base.iso" -Encoding Ascii
T ("done: {0} ({1:N0} MB) sha256 {2}" -f $Iso, ((Get-Item $Iso).Length / 1MB), $h)
exit 0
