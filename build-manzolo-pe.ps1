<#
.SYNOPSIS
  Manzolo PE: builds a WinPE ISO from scratch with Microsoft's ADK, with a start-up menu.

.DESCRIPTION
  Runs on any Windows 10/11 or Windows Server (amd64), as administrator, with no window needed
  (it works over SSH and in CI). Re-runnable: what is already downloaded or installed is skipped,
  the work folder is rebuilt.
    1. Windows ADK 10.1.26100 (Deployment Tools only: ~100 MB instead of ~2 GB)
    2. WinPE add-on, same version (the two must match)
    3. copype amd64 -> Dism mount -> optional packages + language packs -> keyboard -> commit
    4. the Manzolo PE layer (skipped with -Base): the start-up menu (menu\ in this repository),
       Explorer++ as file manager (downloaded from its GitHub releases), startnet.cmd that opens the menu
    5. MakeWinPEMedia /ISO -> <Work>\ManzoloPE.iso (or ManzoloPE-base.iso with -Base), sha256 next to it
  Log: <Work>\build.log (DISM's own log: C:\Windows\Logs\DISM\dism.log).

.PARAMETER Base
  Build the bare WinPE (prompt only), without the menu and Explorer++.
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
  5 commit, 6 ISO, 7 no ISO at the end, 8 the Manzolo PE layer (menu files, Explorer++).
  A newer ADK: change the two links below, both together
  (https://learn.microsoft.com/windows-hardware/get-started/adk-install).
#>
param(
    [switch]$Base,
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
$Dl  = "$Work\download"; $Pe = "$Work\WinPE_amd64"
$Name = if ($Base) { 'ManzoloPE-base' } else { 'ManzoloPE' }
$Iso = "$Work\$Name.iso"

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
$env_ = "call `"$Kit\Deployment Tools\DandISetEnv.bat`" >nul"
function Run-Cmd($label, $body) {
    $f = "$Work\$label.cmd"
    Set-Content $f "@echo off`r`n$env_`r`n$body" -Encoding Ascii
    # cmd does the redirection itself: DISM's progress on stderr never becomes a PowerShell error.
    cmd /c "`"$f`" >> `"$Log`" 2>&1"
    return $LASTEXITCODE
}
function Fail($rc, $what) { T "build failed at step $rc ($what, see $Log)"; exit $rc }

T "building: copype, packages + $Lang, keyboard $InputLocale"
$rc = Run-Cmd 'build-1' @"
call copype amd64 "$Pe" || exit /b 2
Dism /Mount-Image /ImageFile:"$Pe\media\sources\boot.wim" /Index:1 /MountDir:"$Pe\mount" || exit /b 2
set OC=%WinPERoot%\amd64\WinPE_OCs
$loop
Dism /Image:"$Pe\mount" /Set-InputLocale:$InputLocale || exit /b 4
"@
if ($rc) { Fail $rc 'image' }

if (-not $Base) {
    try {
        T 'adding the Manzolo PE layer: menu, Explorer++, startnet.cmd'
        $dst = "$Pe\mount\ManzoloPE"
        New-Item -ItemType Directory -Force "$dst\Tools" | Out-Null
        Copy-Item "$PSScriptRoot\menu\menu.ps1", "$PSScriptRoot\menu\menu.cmd" $dst
        Set-Content "$dst\lang.txt" $Lang -Encoding Ascii
        Copy-Item "$PSScriptRoot\menu\menu.cmd" "$Pe\mount\Windows\System32\menu.cmd"
        Copy-Item "$PSScriptRoot\menu\startnet.cmd" "$Pe\mount\Windows\System32\startnet.cmd" -Force
        $zip = "$Dl\explorerpp_x64.zip"
        if (-not (Test-Path $zip)) {
            $rel = Invoke-RestMethod 'https://api.github.com/repos/derceg/explorerplusplus/releases/latest' -Headers @{ 'User-Agent' = 'manzolo-pe' }
            $asset = $rel.assets | Where-Object name -like '*x64*.zip' | Select-Object -First 1
            if (-not $asset) { throw 'no x64 zip in the latest Explorer++ release' }
            T "downloading Explorer++ $($rel.tag_name)"
            Invoke-WebRequest $asset.browser_download_url -OutFile $zip -UseBasicParsing
        }
        Expand-Archive $zip "$dst\Tools\Explorer++" -Force
        if (-not (Get-ChildItem "$dst\Tools\Explorer++" -Recurse -Filter 'Explorer++.exe')) { throw 'Explorer++.exe not in the zip' }
    } catch {
        T "Manzolo PE layer failed: $_"
        Run-Cmd 'discard' "Dism /Unmount-Image /MountDir:`"$Pe\mount`" /Discard" | Out-Null
        exit 8
    }
}

T 'commit and ISO'
$rc = Run-Cmd 'build-2' @"
Dism /Unmount-Image /MountDir:"$Pe\mount" /Commit || exit /b 5
call MakeWinPEMedia /ISO /F "$Pe" "$Iso" || exit /b 6
"@
if ($rc) { Fail $rc 'commit or ISO' }
if (-not (Test-Path $Iso)) { Fail 7 'no ISO' }
$h = (Get-FileHash $Iso -Algorithm SHA256).Hash.ToLower()
Set-Content "$Iso.sha256" "$h  $Name.iso" -Encoding Ascii
T ("done: {0} ({1:N0} MB) sha256 {2}" -f $Iso, ((Get-Item $Iso).Length / 1MB), $h)
exit 0
