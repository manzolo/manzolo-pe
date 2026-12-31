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
    4. the Manzolo PE layer (skipped with -Base): the shell (desktop, taskbar, Start menu: its own project,
       github.com/manzolo/manzolo-pe-shell), the tools listed in tools.json (each downloaded from its own
       site: nothing is redistributed here), the diagnosis scripts, startnet.cmd that opens the shell
    5. MakeWinPEMedia /ISO -> <Work>\ManzoloPE.iso (or ManzoloPE-base.iso with -Base), sha256 next to it
  Log: <Work>\build.log (DISM's own log: C:\Windows\Logs\DISM\dism.log).

.PARAMETER Base
  Build the bare WinPE (prompt only), without the menu and Explorer++.
.PARAMETER Work
  Work folder. Default C:\ManzoloPE.
.PARAMETER Packages
  Optional components to add, space separated, in dependency order.
.PARAMETER ToolsIn
  Where the downloaded tools go: media (on the ISO, next to boot.wim: they do not use RAM; default) or
  wim (inside boot.wim: always there, even if the ISO is not visible as a drive after boot).
.PARAMETER ShellPath
  A folder or a zip with ManzoloShell.exe, instead of the latest release of manzolo-pe-shell.
.PARAMETER Wallpaper
  A picture (png or jpg) for the desktop. Default: wallpaper\manzolo-pe.jpg of this repository.
.PARAMETER NoWallpaper
  No picture: the shell's plain background.
.PARAMETER ScratchMB
  Writable space of the RAM disk X:, in MB (32, 64, 128, 256 or 512). Default 512.
.PARAMETER AcceptSysinternalsEula
  Accept the Sysinternals licence for the image, so its tools do not ask at every boot.
  Use it only if you have read and accept https://learn.microsoft.com/sysinternals/license-terms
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
  5 commit, 6 ISO, 7 no ISO at the end, 8 the Manzolo PE layer (shell, menu, a tool that is not optional).
  A tool that cannot be downloaded is skipped with a WARNING in the log, unless tools.json says "optional": false.
  A newer ADK: change the two links below, both together
  (https://learn.microsoft.com/windows-hardware/get-started/adk-install).
#>
param(
    [switch]$Base,
    [string]$Work = 'C:\ManzoloPE',
    [string]$Packages = 'WinPE-WMI WinPE-NetFX WinPE-Scripting WinPE-PowerShell WinPE-StorageWMI WinPE-DismCmdlets WinPE-EnhancedStorage WinPE-SecureStartup WinPE-FMAPI',
    [string]$Lang = 'en-us',
    [string]$InputLocale = 'en-US',
    [ValidateSet('media', 'wim')][string]$ToolsIn = 'media',
    [string]$ShellPath = '',
    [string]$Wallpaper = '',
    [switch]$NoWallpaper,
    [int]$ScratchMB = 512,
    [switch]$AcceptSysinternalsEula
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is many times faster without the bar
$AdkUrl   = 'https://go.microsoft.com/fwlink/?linkid=2289980'   # adksetup.exe, ADK 10.1.26100
$WinPEUrl = 'https://go.microsoft.com/fwlink/?linkid=2289981'   # adkwinpesetup.exe, same version
$Kit = 'C:\Program Files (x86)\Windows Kits\10\Assessment and Deployment Kit'
$Dl  = "$Work\download"; $Pe = "$Work\WinPE_amd64"
# The version goes in the file name (ManzoloPE-1.1.0.iso) and in the image (X:\ManzoloPE\version.txt): one always knows which build a stick holds.
$Version = if (Test-Path "$PSScriptRoot\VERSION") { (Get-Content "$PSScriptRoot\VERSION" -TotalCount 1).Trim() } else { 'dev' }
$Name = $(if ($Base) { 'ManzoloPE-base' } else { 'ManzoloPE' }) + "-$Version"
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
    # Not every component has a language pack (WinPE-FMAPI has none).
    # WinPE itself is in English: without the English pack too, a tool that has only its $Lang texts prints nothing
    # (manage-bde: no output, exit code -1).
    $c = $_; $lp = ''
    foreach ($x in @('en-us', $Lang) | Select-Object -Unique) {
        if (Test-Path "$Kit\Windows Preinstallation Environment\amd64\WinPE_OCs\$x\${c}_$x.cab") { $lp += " /PackagePath:`"%OC%\$x\${c}_$x.cab`"" }
    }
    "Dism /Image:`"$Pe\mount`" /Add-Package /PackagePath:`"%OC%\$_.cab`"$lp || exit /b 3"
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
Dism /Image:"$Pe\mount" /Set-ScratchSpace:$ScratchMB || exit /b 4
"@
if ($rc) { Fail $rc 'image' }

# --- The Manzolo PE layer -------------------------------------------------------------------------
function Get-Download($pkg) {
    # Returns the downloaded file of a package of tools.json (cached in <Work>\download).
    if ($pkg.github) {
        # Without a token GitHub allows 60 API calls an hour per address: enough at home, not on a shared runner.
        $hd = @{ 'User-Agent' = 'manzolo-pe' }
        if ($env:GITHUB_TOKEN) { $hd['Authorization'] = "Bearer $env:GITHUB_TOKEN" }
        $rel = Invoke-RestMethod "https://api.github.com/repos/$($pkg.github)/releases/latest" -Headers $hd
        $asset = $rel.assets | Where-Object name -like $pkg.asset | Select-Object -First 1
        if (-not $asset) { throw "no asset like $($pkg.asset) in the latest release of $($pkg.github)" }
        $url = $asset.browser_download_url; $ver = $rel.tag_name
    } else { $url = $pkg.url; $ver = '' }
    # The version is in the cached name: a new release is downloaded again, not taken from an old file.
    $leaf = [IO.Path]::GetFileName(([uri]$url).AbsolutePath); if (-not $leaf) { $leaf = 'download.bin' }   # a "latest" link has no file name
    $file = "$Dl\$($pkg.id)-" + $(if ($ver) { ($ver -replace '[^\w.-]', '_') + '-' }) + $leaf
    if (-not (Test-Path $file)) {
        T "downloading $($pkg.id) $ver"
        try { Invoke-WebRequest $url -OutFile $file -UseBasicParsing -UserAgent 'Mozilla/5.0 manzolo-pe' }
        catch { if (Test-Path $file) { Remove-Item $file -Force }; throw }
    }
    $file
}
function Expand-Package($pkg, $file, $dir) {
    if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
    New-Item -ItemType Directory -Force $dir | Out-Null
    switch ($pkg.kind) {
        'zip' { Expand-Archive $file $dir -Force }
        'exe' { Copy-Item $file (Join-Path $dir ($pkg.entries[0].exe)) }
        'msi' {   # administrative install: unpacks the files, installs nothing
            $p = Start-Process msiexec.exe -ArgumentList "/a `"$file`" /qn TARGETDIR=`"$dir`"" -Wait -PassThru
            if ($p.ExitCode -ne 0) { throw "msiexec /a exit $($p.ExitCode)" }
        }
        '7z' {   # installers that are archives underneath (NSIS, 7z SFX): unpacked with the 7-Zip downloaded just before
            $z = Get-ChildItem "$Pe\media\ManzoloPE\Programs\7zip", "$Pe\mount\ManzoloPE\Programs\7zip" -Recurse -Filter 7z.exe -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $z) { throw 'needs the 7zip package before it in tools.json' }
            & $z.FullName x $file "-o$dir" -y | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "7z exit $LASTEXITCODE" }
        }
        default { throw "unknown kind $($pkg.kind)" }
    }
    # WinPE amd64 has no 32-bit subsystem: an exe for another processor cannot start there. Away with them
    # (Sysinternals alone ships three builds of everything: 470 MB become 150).
    Get-ChildItem $dir -Recurse -Filter *.exe | Where-Object { (Get-Machine $_.FullName) -ne 0x8664 } | Remove-Item -Force
}
function Get-Machine($file) {
    # The "machine" field of the PE header: 0x8664 is amd64.
    try {
        $fs = [IO.File]::OpenRead($file); $b = New-Object byte[] 4096; $n = $fs.Read($b, 0, 4096); $fs.Close()
        $pe = [BitConverter]::ToInt32($b, 0x3C)
        if ($pe + 6 -gt $n) { return 0 }
        [BitConverter]::ToUInt16($b, $pe + 4)
    } catch { 0 }
}

if (-not $Base) {
    try {
        T "adding the Manzolo PE layer: shell, menu, tools ($ToolsIn), startnet.cmd"
        $dst = "$Pe\mount\ManzoloPE"
        New-Item -ItemType Directory -Force "$dst\Tools", "$dst\Scripts", "$dst\Shell" | Out-Null
        Copy-Item "$PSScriptRoot\menu\menu.ps1", "$PSScriptRoot\menu\menu.cmd" $dst
        Copy-Item "$PSScriptRoot\scripts\*.cmd", "$PSScriptRoot\scripts\*.ps1", "$PSScriptRoot\scripts\*.txt" "$dst\Scripts"
        Set-Content "$dst\lang.txt" $Lang -Encoding Ascii
        Set-Content "$dst\version.txt" $Version -Encoding Ascii
        Copy-Item "$PSScriptRoot\menu\menu.cmd", "$PSScriptRoot\menu\shell.cmd" "$Pe\mount\Windows\System32"
        Copy-Item "$PSScriptRoot\menu\startnet.cmd" "$Pe\mount\Windows\System32\startnet.cmd" -Force

        # The shell: its own project (github.com/manzolo/manzolo-pe-shell), latest release or -ShellPath (a folder or a zip).
        if ($ShellPath -and (Test-Path $ShellPath -PathType Container)) { Copy-Item "$ShellPath\*" "$dst\Shell" -Recurse -Force; T "shell from $ShellPath" }
        else {
            $zip = if ($ShellPath) { $ShellPath } else { Get-Download ([pscustomobject]@{ id = 'shell'; github = 'manzolo/manzolo-pe-shell'; asset = 'ManzoloShell*.zip' }) }
            Expand-Archive $zip "$dst\Shell" -Force
        }
        if (-not (Test-Path "$dst\Shell\ManzoloShell.exe")) { throw 'ManzoloShell.exe is not in the shell package' }

        $cat = Get-Content "$PSScriptRoot\tools.json" -Raw -Encoding UTF8 | ConvertFrom-Json
        $it = $Lang -like 'it*'
        $items = New-Object Collections.ArrayList
        function Add-Item($e, $path) {
            $c = $cat.categories.($e.category)
            $o = [ordered]@{ name = $e.name; category = $c.en; category_it = $c.it; path = $path }
            if ($e.name_it) { $o.name_it = $e.name_it }
            if ($e.args) { $o.args = $e.args }
            if ($e.desktop) { $o.desktop = $true }
            if ($e.winKey) { $o.winKey = $e.winKey }
            if ($e.icon) { $o.icon = $e.icon }
            foreach ($k in 'featured', 'networkHelp', 'hint', 'hint_it') { if ($e.$k) { $o[$k] = $e.$k } }   # what the shell shows first, and where its network panel sends
            [void]$items.Add($o)
        }
        $media = "$Pe\media\ManzoloPE\Programs"; $inWim = "$dst\Programs"; $got = 0; $missed = @(); $cli = @()
        foreach ($pkg in $cat.packages) {
            $where = if ($pkg.into -eq 'wim' -or $ToolsIn -eq 'wim') { $inWim } else { $media }
            # Explorer++ keeps its old place: the fallback menu looks for it there.
            $dir = if ($pkg.id -eq 'explorerpp') { "$dst\Tools\Explorer++" } else { "$where\$($pkg.id)" }
            try {
                Expand-Package $pkg (Get-Download $pkg) $dir
                $root = if ($dir.StartsWith("$Pe\mount")) { 'X:' + $dir.Substring("$Pe\mount".Length) } else { '?:' + $dir.Substring("$Pe\media".Length) }
                if ($pkg.keep) {   # a package of which only some files are wanted (Mesa: two DLLs out of 300 MB)
                    Get-ChildItem $dir -Recurse -File | Where-Object { $r = $_.FullName.Substring($dir.Length + 1); -not ($pkg.keep | Where-Object { $r -like $_ }) } | Remove-Item -Force
                    if (-not (Get-ChildItem $dir -Recurse -File)) { throw "none of $($pkg.keep -join ', ') is in the package" }
                    Get-ChildItem $dir -Recurse -Directory | Sort-Object { $_.FullName.Length } -Descending | Where-Object { -not (Get-ChildItem $_.FullName -Force) } | Remove-Item -Force
                }
                # A folder of libraries that other programs look for (Mesa's opengl32.dll): in the PATH, as the command line tools.
                if ($pkg.path) { if (-not (Test-Path "$dir\$($pkg.path)")) { throw "no folder $($pkg.path) in the package" }; $cli += "$root\$($pkg.path)" }
                foreach ($e in $pkg.entries) {
                    # More than one build in the package: the 64-bit Intel one (WinPE amd64 runs nothing else).
                    $exe = Get-ChildItem $dir -Recurse -Filter $e.exe | Sort-Object {
                        $r = $_.FullName.Substring($dir.Length)
                        if ($r -match '(x|amd)64') { 0 } elseif ($r -match 'arm|x86|i386|win32|bin32') { 2 } else { 1 }
                    } | Select-Object -First 1
                    if (-not $exe) { throw "$($e.exe) is not in the package" }
                    $rel = $exe.FullName.Substring($dir.Length)
                    if ($e.prompt) {   # a prompt opened in the package folder, for its command line tools
                        $first = if ($e.promptCmd) { $e.promptCmd } else { 'dir /w *.exe' }
                        Set-Content (Join-Path $exe.DirectoryName 'prompt.cmd') "@echo off`r`ncd /d `"%~dp0`"`r`n$first`r`ncmd /k" -Encoding Ascii
                        $rel = $rel.Substring(0, $rel.Length - $exe.Name.Length) + 'prompt.cmd'
                    }
                    Add-Item $e ($root + $rel)
                    # Command line tools answer from any prompt: startnet.cmd puts these folders in the PATH (?: = whatever drive the stick is).
                    if ($e.prompt) { $cli += ($root + $rel.Substring(0, $rel.LastIndexOf('\'))) }
                }
                $got++
            } catch {
                if ($pkg.optional -eq $false) { throw "$($pkg.id): $_" }
                T "WARNING tool skipped: $($pkg.id): $($_.Exception.Message)"; $missed += $pkg.id
                if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
            }
        }
        foreach ($e in $cat.builtin) { Add-Item $e $e.path }
        Set-Content "$dst\cli-path.txt" $cli -Encoding Ascii
        # The Start menu shows the categories in the order of their first item: the order of tools.json's "categories".
        $order = @($cat.categories.PSObject.Properties | ForEach-Object { $_.Value.en })
        $items = @(foreach ($c in $order) { $items | Where-Object { $_.category -eq $c } })   # Sort-Object is not stable in PowerShell 5
        $icons = [ordered]@{}
        foreach ($c in $cat.categories.PSObject.Properties) { if ($c.Value.icon) { $icons[$(if ($it) { $c.Value.it } else { $c.Value.en })] = $c.Value.icon } }
        T ("tools: $got of $($cat.packages.Count) packages in" + $(if ($missed) { " (skipped: $($missed -join ', '))" }))

        $cfg = [ordered]@{
            title = 'Manzolo PE'; version = $Version; language = $(if ($it) { 'it' } else { 'en' }); hideParentConsole = $true
            scan = @('ManzoloPE\Tools'); scanCategory = 'On the stick'; scanCategory_it = 'Sulla chiavetta'
            categoryIcons = $icons
            items = $items
        }
        if (-not $Wallpaper -and -not $NoWallpaper) { $Wallpaper = "$PSScriptRoot\wallpaper\manzolo-pe.jpg" }
        if ($NoWallpaper) { $Wallpaper = '' }
        if ($Wallpaper) {
            if (-not (Test-Path $Wallpaper)) { throw "wallpaper not found: $Wallpaper" }
            $wp = 'wallpaper' + [IO.Path]::GetExtension($Wallpaper)
            Copy-Item $Wallpaper "$dst\Shell\$wp"; $cfg.wallpaper = "%SHELL%\$wp"
        }
        [IO.File]::WriteAllText("$dst\Shell\shell.json", ($cfg | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $true))

        if ($AcceptSysinternalsEula) {
            # WinPE runs as SYSTEM: its HKCU is the DEFAULT hive of the image.
            T 'Sysinternals licence accepted in the image (you asked for it: -AcceptSysinternalsEula)'
            $rc = Run-Cmd 'eula' "reg load HKLM\MPE_DEFAULT `"$Pe\mount\Windows\System32\config\DEFAULT`" || exit /b 1`r`nreg add HKLM\MPE_DEFAULT\Software\Sysinternals /v EulaAccepted /t REG_DWORD /d 1 /f`r`nreg unload HKLM\MPE_DEFAULT || exit /b 1"
            if ($rc) { throw 'could not write the Sysinternals licence flag' }
        }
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
