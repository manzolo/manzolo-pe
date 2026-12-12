# Manzolo PE

[![build](https://github.com/manzolo/manzolo-pe/actions/workflows/build.yml/badge.svg)](https://github.com/manzolo/manzolo-pe/actions/workflows/build.yml)

Your own **WinPE**, built from scratch with Microsoft's free tools: the minimal Windows that boots
from a USB stick, with a start-up menu, a file manager and your own portable tools. One script,
about 15 minutes, a ~545 MB ISO that boots in BIOS and UEFI (tested from [Ventoy](https://www.ventoy.net)).

![The start-up menu, Italian build, booted from Ventoy in UEFI: the stick is drive C: and its tool is the green button](docs/menu.png)

- **The menu** opens by itself: files ([Explorer++](https://github.com/derceg/explorerplusplus)),
  command prompt, PowerShell, Notepad, Registry, Task manager, DiskPart, network, reboot, shut down,
  and the drives it sees with label and size. Every button has a key (1-8, R, 0, X).
- **Your tools, no rebuild**: put portable programs in a `ManzoloPE\Tools` folder on the stick (or
  any drive): `Tools\MyTool.exe`, `.cmd`, `.bat`, or `Tools\MyTool\MyTool.exe`. They appear as
  green buttons (keys A, B, C…); *Refresh* (R) finds a stick plugged in later.
- Closing the menu leaves the command prompt; type `menu` to open it again.
- `-Base` builds the bare WinPE instead (prompt only), as `ManzoloPE-base.iso`.

> **No ISO is published here, on purpose.** The Windows ADK licence does not allow redistributing
> WinPE. This repository holds the recipe: you download the ADK from Microsoft and build your own.

## The video

[![How to build it, step by step](docs/howto.png)](https://github.com/manzolo/manzolo-pe/releases/download/v1.0/manzolo-pe-howto.en.mp4)

*Under 4 minutes, English voice and subtitles (the Windows on screen is Italian; the waits are
fast-forwarded). [Italian version](https://github.com/manzolo/manzolo-pe/releases/download/v1.0/manzolo-pe-howto.it.mp4).
Subtitles as text: [English](docs/howto.en.srt), [Italian](docs/howto.it.srt).*

## Quick start

On any Windows 10/11 or Windows Server (amd64), in PowerShell **as administrator**:

```powershell
Invoke-WebRequest https://github.com/manzolo/manzolo-pe/archive/refs/heads/main.zip -OutFile manzolo-pe.zip
Expand-Archive manzolo-pe.zip . -Force
powershell -ExecutionPolicy Bypass -File .\manzolo-pe-main\build-manzolo-pe.ps1
```

Expected, after about 15 minutes: `done: C:\ManzoloPE\ManzoloPE.iso (543 MB) sha256 …`.
Copy the ISO to a Ventoy stick (or burn it) and boot it.

Another language and keyboard, for example Italian:

```powershell
powershell -ExecutionPolicy Bypass -File .\build-manzolo-pe.ps1 -Lang it-it -InputLocale 0410:00000410
```

| Parameter | Default | What it is |
|---|---|---|
| `-Base` | off | the bare WinPE (prompt only), no menu, no Explorer++ |
| `-Work` | `C:\ManzoloPE` | work folder: downloads, the mounted image, the ISO, `build.log` |
| `-Packages` | the six below | optional components, space separated, in dependency order |
| `-Lang` | `en-us` | language pack added for every component |
| `-InputLocale` | `en-US` | keyboard layout, as `Dism /Set-InputLocale` wants it |

The script can be run again: downloads and installs already done are skipped, a mount left by a
broken run is discarded, the work folder is rebuilt. It needs no window, so it also runs over SSH.
A virtual machine is a good place for it: the ADK stays out of your PC.

## What the script does (the same commands, by hand)

**1. Download the two installers** from Microsoft's page
[Download and install the Windows ADK](https://learn.microsoft.com/windows-hardware/get-started/adk-install):
the *Windows ADK* and the *Windows PE add-on*. They must be the same version (here 10.1.26100).

**2. Install them**, the Deployment Tools only (about 100 MB instead of 2 GB):

```powershell
.\adksetup.exe /quiet /norestart /ceip off /features OptionId.DeploymentTools | Out-Null
.\adkwinpesetup.exe /quiet /norestart /ceip off /features OptionId.WindowsPreinstallationEnvironment | Out-Null
```

**3. Open "Deployment and Imaging Tools Environment"** as administrator (Start menu, *Windows Kits*)
and build:

```bat
copype amd64 C:\WinPE_amd64
Dism /Mount-Image /ImageFile:C:\WinPE_amd64\media\sources\boot.wim /Index:1 /MountDir:C:\WinPE_amd64\mount

set OC=%WinPERoot%\amd64\WinPE_OCs
for %P in (WinPE-WMI WinPE-NetFX WinPE-Scripting WinPE-PowerShell WinPE-StorageWMI WinPE-DismCmdlets) do Dism /Image:C:\WinPE_amd64\mount /Add-Package /PackagePath:"%OC%\%P.cab" /PackagePath:"%OC%\en-us\%P_en-us.cab"

Dism /Image:C:\WinPE_amd64\mount /Set-InputLocale:en-US
Dism /Unmount-Image /MountDir:C:\WinPE_amd64\mount /Commit
MakeWinPEMedia /ISO C:\WinPE_amd64 C:\WinPE_amd64\WinPE.iso
```

The six packages give you PowerShell with the storage and DISM cmdlets. The order matters:
PowerShell needs WMI, .NET and Scripting before it.

**4. The Manzolo PE layer** (what `-Base` skips), while the image is still mounted: `menu\` of this
repository goes to `X:\ManzoloPE`, Explorer++ (latest x64 release, downloaded at build time) to
`X:\ManzoloPE\Tools\Explorer++`, and `menu\startnet.cmd` replaces `Windows\System32\startnet.cmd`,
so after `wpeinit` the menu opens. The menu is PowerShell with Windows Forms: it needs WinPE-NetFX
and WinPE-PowerShell, which are among the six packages.

## Things that bit us

- **DISM writes its progress to stderr.** In PowerShell with `$ErrorActionPreference = 'Stop'` a
  native command that writes to stderr becomes an error even when it worked. The script lets `cmd`
  do the redirection and looks at the exit code.
- **A visible console can freeze DISM.** With QuickEdit on, a click in the window selects text and
  the output stops until a key is pressed: `copype` sat for ten minutes on "Unmounting" with the
  work already done. Press Esc, or run the script without a console.
- **Start-menu search may open a web search** instead of the ADK prompt. Use the shortcut in
  *Windows Kits*, or run `DandISetEnv.bat` from the Deployment Tools folder.
- **A PowerShell script with accents must be saved as UTF-8 with BOM**: Windows PowerShell 5.1 reads
  a file without BOM as ANSI ("attività" became "attivitÃ").
- **`Get-PSDrive` does not see a stick plugged in after PowerShell started**: the menu asks
  `Win32_LogicalDisk` instead.
- **The WinPE font is italic** (Segoe UI is not in WinPE and the fallback looks slanted): it is
  WinPE, not the menu; Explorer++ looks the same.
- **Testing in QEMU: use `-cpu host`.** With the default `qemu64` CPU this WinPE shows the Windows
  logo and reboots.
- **Testing in QEMU, UEFI, from Ventoy: use `virtio-vga`.** With `-vga std` Windows runs but the
  screen is coloured stripes.

## Tested

| What | Result |
|---|---|
| Build on Windows 11, from a clean snapshot | ok, ~15 minutes on 2 vCPU |
| Build on GitHub's Windows runner | see the badge above |
| Boot the ISO in QEMU, BIOS and UEFI | base: reaches the prompt; with the menu: the menu opens, network up |
| Menu: Explorer++, tools from a stick, refresh | ok in QEMU (a USB stick with an MBR partition) |
| Boot from Ventoy 1.1.x in QEMU, BIOS and UEFI | reaches the prompt |
| Real hardware, Secure Boot | not tested yet |

## Roadmap

- A few curated portable tools fetched at build time (7-Zip, a disk tool, a browser), each from its
  own release page, so nothing is redistributed here.
- A desktop with a taskbar is out of scope: that needs files from a full Windows install
  (what PhoenixPE-style builders do).

## Licence and credits

The scripts and the documentation are under the [MIT licence](LICENSE). Windows, Windows PE and the
Windows ADK are Microsoft's: this project is not affiliated with or endorsed by Microsoft, ships no
Microsoft binaries, and what you build is subject to the ADK licence terms. The video's voice is
synthetic (XTTS-v2, Coqui Public Model License: non-commercial use); the music is Erik Satie's
Gymnopédie No. 1 played by Robin Alciatore for Musopen (public domain, via Wikimedia Commons).
