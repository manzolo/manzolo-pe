# Manzolo PE

[![build](https://github.com/manzolo/manzolo-pe/actions/workflows/build.yml/badge.svg)](https://github.com/manzolo/manzolo-pe/actions/workflows/build.yml)

Your own **WinPE**, built from scratch with Microsoft's free tools: the minimal Windows that boots
from a USB stick, with a desktop, a taskbar, a Start menu and a set of free tools to repair
and recover a Windows PC that does not start. One script, about 15 minutes, a ~1.2 GB ISO that boots in BIOS and UEFI (tested from
[Ventoy](https://www.ventoy.net)).

![The desktop and the Start menu, Italian build](docs/shell.png)

- **A desktop instead of a prompt**: [Manzolo PE Shell](https://github.com/manzolo/manzolo-pe-shell),
  a small shell written for this project (its own repository, MIT): desktop icons, taskbar with the
  open windows, network address and clock, Start menu by category, `Win`, `Win+R`, `Win+E`. The icons
  can be dragged around, and the right button opens a menu (tidy the icons, screen resolution, Run).
- **Tools to diagnose a PC**, each downloaded from its own site while you build (nothing is
  redistributed here): see [the list](#the-tools) below. Sysinternals included.
- **Windows does not start?** [Save the data](#save-the-data-before-repairing) first, then a
  [diagnosis and a guided repair of the boot](#windows-does-not-start-diagnosis-and-guided-repair):
  every command shown and explained before it runs.
- **Your tools, no rebuild**: put portable 64-bit programs in a `ManzoloPE\Tools` folder on the stick
  (or any drive): `Tools\MyTool.exe`, `.cmd`, `.bat`, or `Tools\MyTool\MyTool.exe`. They show up in
  the Start menu under "On the stick" the next time you open it.
- If the shell cannot start, the old button menu opens (`menu`); under everything there is always
  the command prompt. `-Base` builds the bare WinPE (prompt only), as `ManzoloPE-base-<version>.iso`.

> **No ISO is published here, on purpose.** The Windows ADK licence does not allow redistributing
> WinPE. This repository holds the recipe: you download the ADK from Microsoft and build your own.

## The video

[![How to build it, step by step](docs/howto.png)](https://github.com/manzolo/manzolo-pe/releases/download/v1.0/manzolo-pe-howto.en.mp4)

*Under 4 minutes, English voice and subtitles (the Windows on screen is Italian; the waits are
fast-forwarded). [Italian version](https://github.com/manzolo/manzolo-pe/releases/download/v1.0/manzolo-pe-howto.it.mp4).
Subtitles as text: [English](docs/howto.en.srt), [Italian](docs/howto.it.srt).*

## Quick start

On a supported Windows 10/11 or Windows Server (amd64), in PowerShell **as administrator**. The script
installs the Windows ADK silently: by running it you accept
[Microsoft's licence terms for the ADK](https://learn.microsoft.com/windows-hardware/get-started/adk-install),
so read them first.

```powershell
Invoke-WebRequest https://github.com/manzolo/manzolo-pe/archive/refs/heads/main.zip -OutFile manzolo-pe.zip
Expand-Archive manzolo-pe.zip . -Force
powershell -ExecutionPolicy Bypass -File .\manzolo-pe-main\build-manzolo-pe.ps1
```

Expected, after about 15 minutes: `done: C:\ManzoloPE\ManzoloPE-1.1.0.iso (1,183 MB) sha256 …`. The version comes from the `VERSION` file: it is in the name of the ISO and, inside, in `X:\ManzoloPE\version.txt` and in the title of the prompt, so you always know which build a stick holds.
Copy the ISO to a Ventoy stick (or burn it) and boot it.

Another language and keyboard, for example Italian:

```powershell
powershell -ExecutionPolicy Bypass -File .\build-manzolo-pe.ps1 -Lang it-it -InputLocale 0410:00000410
```

| Parameter | Default | What it is |
|---|---|---|
| `-Base` | off | the bare WinPE (prompt only): no shell, no tools |
| `-ToolsIn` | `media` | where the downloaded tools go: `media` (on the ISO next to `boot.wim`, they use no RAM) or `wim` (inside `boot.wim`: always there, even if the ISO is not visible as a drive after boot) |
| `-AcceptSysinternalsEula` | off | accept the [Sysinternals licence](https://learn.microsoft.com/sysinternals/license-terms) in the image, so its tools do not ask at every boot. Only if you have read it and accept it |
| `-Wallpaper` | `wallpaper\manzolo-pe.jpg` | a picture for the desktop (yours instead of ours) |
| `-NoWallpaper` | off | no picture: the shell's plain background |
| `-ShellPath` | none | a folder or zip with `ManzoloShell.exe`, instead of the latest release of the shell |
| `-ScratchMB` | `512` | writable space of the RAM disk `X:` |
| `-Work` | `C:\ManzoloPE` | work folder: downloads, the mounted image, the ISO, `build.log` |
| `-Packages` | the nine below | optional components, space separated, in dependency order |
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

The script adds three more (`WinPE-EnhancedStorage`, `WinPE-SecureStartup` for BitLocker and
`manage-bde`, `WinPE-FMAPI`) and `Dism /Set-ScratchSpace:512`: by default the RAM disk `X:` has 32 MB
of writable space, too little for real tools.

**4. The Manzolo PE layer** (what `-Base` skips), while the image is still mounted:

- the shell, from the latest release of [manzolo-pe-shell](https://github.com/manzolo/manzolo-pe-shell),
  to `X:\ManzoloPE\Shell`, with a `shell.json` generated from [`tools.json`](tools.json);
- every package of `tools.json`: downloaded, unpacked, **every exe that is not 64-bit Intel removed**
  (WinPE amd64 has no 32-bit subsystem; Sysinternals alone goes from 470 to 150 MB), and placed on
  the ISO in `ManzoloPE\Programs` (or inside `boot.wim` when it must be writable or `-ToolsIn wim`);
- `scripts\` (the diagnosis scripts) to `X:\ManzoloPE\Scripts`, `menu\` (the fallback menu) to
  `X:\ManzoloPE`, and `menu\startnet.cmd` in place of `Windows\System32\startnet.cmd`.

A tool that cannot be downloaded is skipped with a `WARNING` in `build.log`: a site that changes a
link does not break your build. Only Explorer++ is mandatory.

## Save the data before repairing

The first thing to do on a PC that does not start, before any repair: on the desktop, or `Win+S`.
It finds the Windows on the disks, lists its users with how many files each has, and copies the ones
you choose (or any folder) to another drive, in `Saved-<date>\<user>`:

- **it never deletes or moves anything**, on either side: robocopy without `/MIR` or `/MOV`;
- it checks the space before starting, and asks before copying;
- it skips caches and temporary folders and the junctions of `AppData` (they loop);
- at the end it counts files and bytes at the destination against the source, and writes
  `REPORT.txt` and `robocopy.log` next to the copy. If files could not be read, it says so and
  advises imaging the disk first instead of insisting on a failing one.

A locked BitLocker drive shows up without a size: unlock it first.

## Windows does not start: diagnosis and guided repair

For a Windows 10 or 11 that no longer starts: on the desktop, or `Win+B`. A window with buttons
that works like a treasure hunt: you say what you see, it reads the disks and says where to look,
and only then, if you ask, it repairs, one command at a time.

![What do you see when the PC starts? One button per symptom](docs/boot-repair-symptoms.png)

1. **It asks what you see** when the PC is switched on: a message on a black screen, the automatic
   repair that never ends, a blue screen, the wheel that turns for ever, the BitLocker key. The
   answer decides which repairs come first; what it finds on the disks counts more than the answer.
2. **It draws the disks as a map**: EFI system, MSR, recovery, Windows (10 or 11), with BitLocker
   if it is on; a partition that cannot be read is red. And whether each disk starts in UEFI mode
   (GPT) or BIOS (MBR).
3. **It checks what the boot needs** and lists what is wrong in plain words: no EFI system
   partition, or one that cannot be read; boot manager or boot configuration (BCD) missing, damaged,
   or pointing to another partition; no active partition on a BIOS disk; `winload` missing; a
   filesystem to check; an update left half done; the stick started in the wrong mode for that disk.

![The diagnosis: the map of the disks, what is wrong, what can be done](docs/boot-repair-diagnosis.png)

4. **It proposes the repairs**, the one to start from first, each with its risk in colour:

   | Repair | When | Commands |
   |---|---|---|
   | Write the boot files again | BCD or boot manager missing or damaged | `bcdboot`, on BIOS also `bootsect` and the active flag |
   | Format the EFI system partition and fill it again | the EFI partition cannot be read | `diskpart` (`format`), `bcdboot` |
   | Create the EFI system partition | it was deleted | `diskpart` (`shrink`, `create partition efi`), `bcdboot` |
   | Repair the system files | files of Windows missing or damaged | `sfc /scannow /offbootdir /offwindir` |
   | Check and repair the component store | `sfc` could not repair | `dism /image /cleanup-image /scanhealth`, then `/restorehealth` |
   | Undo the update left half done | Windows loops on an update | `dism /image /cleanup-image /revertpendingactions` |
   | Check and repair the filesystem | the volume is marked dirty | `chkdsk`, then `chkdsk /f /x` |

5. **A repair is a page of steps**: what to check first, to tick one by one (the commands stay off
   until then); then every command with what it does in plain words. A command that only reads has
   a button; one that changes the disk is red and wants the whole word typed.

![A repair: the checks to tick, each command explained, the red ones want the whole word](docs/boot-repair-plan.png)

![Running it: the output of each command, and what to do at the end](docs/boot-repair-run.png)

*Shown in English; an Italian build (`-Lang it-it`) speaks Italian.*

With the keyboard only: the number on a button, `Space` to tick and to run, `Esc` goes back, `F5`
reads the disks again, `F2` writes everything said so far to a text file on the Windows drive.
`boot-repair /text` in a prompt gives the same diagnosis and the same repairs as questions and
answers, and it opens by itself if the window cannot.

The rules it follows:

- **looking changes nothing**: the diagnosis only reads (the partitions a PC starts from get a
  drive letter for the session, which is not written to the disk);
- **every command is asked for**, in its turn: a button for the ones that read or copy, the whole
  word `YES` for the ones that change the disk; a command that fails stops the rest;
- **what is about to be replaced is copied first** to `ManzoloPE-boot-backup-<date>` on the
  Windows drive, and the old BCD is renamed, not deleted;
- **no guessing**: with more than one Windows or more than one EFI system partition, you choose;
- **`sfc` and DISM work on the Windows that is off** (`/offwindir`, `/image`). DISM repairs from
  Windows installation files of the same version when it finds them on another drive
  (`\sources\install.wim` or `.esd`: a Windows stick, a mounted ISO), and says so when it does not;
- after a repair, back to the diagnosis: the disks are read again and it must come out clean.

Repairing the boot is dangerous: a wrong partition number destroys data. **Save the data first**
(above), and read each command before running it.

## First aid guide

On the desktop, or `Win+G`: a guide to read when there is no other PC at hand, with no network and
no browser needed. 23 cards, from "No boot device" to "Reinstall without losing the files": what you
see, why it happens, what to do, and the commands to type.

- **Search** by a word or by what is on the screen: `0xc000000e`, `bootmgr`, `raw`, `grub`.
- **The letters are those of this PC**: it looks for Windows and the EFI partition and writes them in
  the commands; they can be changed at the top.
- **Every command has its colour**: it only looks (green), it changes something (yellow), there is no
  way back (red). The guide runs nothing: `Copy`, then right click in a prompt (`F2` opens one).
- **Only commands that WinPE has.** Many guides suggest `bootrec`, `reagentc` or `findstr`: they are
  not here, and the tests check that the guide does not use them.
- `first-aid /text` opens the whole guide in Notepad.

The text is [`scripts/first-aid.txt`](scripts/first-aid.txt), English and Italian side by side with
the commands written once: to add a card, add it there.

## The tools

| Category | What you get |
|---|---|
| Files | [Explorer++](https://explorerplusplus.com), [Manzolo Commander](https://github.com/manzolo/manzolo-commander) (two panels), [7-Zip](https://www.7-zip.org), [Notepad3](https://github.com/rizonesoft/Notepad3), [Manzolo Notepad](https://github.com/manzolo/manzolo-notepad) |
| System | [Manzolo System Info](https://github.com/manzolo/manzolo-sysinfo) (what the PC is made of: processor, memory slot by slot, video cards, disks, and the devices with their hardware IDs), [Sysinternals](https://learn.microsoft.com/sysinternals/): Process Explorer, Process Monitor, and a prompt in the folder with all the others |
| Disks | SMART health with [smartmontools](https://www.smartmontools.org) (`smartctl`), DiskPart, a read-only `chkdsk`, Disk2vhd, [WinDirStat](https://windirstat.net), [TestDisk and PhotoRec](https://www.cgsecurity.org), [wimlib](https://wimlib.net) |
| Windows diagnosis | **Save the data before repairing** (above), **First aid guide** (above), "Where is Windows?" (drive letters differ in WinPE; a large NTFS partition left without a letter gets one, at start and here), Autoruns (also of an offline Windows), [BlueScreenView](https://www.nirsoft.net/utils/blue_screen_view.html), [FullEventLogView](https://www.nirsoft.net/utils/full_event_log_view.html), **Windows does not start** (below: diagnosis and guided repair of the boot), offline `sfc` that **repairs** system files, a read-only `DISM /ScanHealth`, BitLocker status |
| Network | [Firefox](https://www.mozilla.org/firefox/) (ESR), start the network, **No network?** (loads the network drivers of the Windows installed on the PC, or of a folder of `.inf` files; Ethernet only: WinPE has no Wi-Fi service), TCPView, [PuTTY](https://www.chiark.greenend.org.uk/~sgtatham/putty/) |
| Windows tools | prompt, PowerShell, Notepad, Registry editor, Task manager |

The command line tools (`smartctl`, wimlib, Sysinternals) are in the `PATH`: they answer from any prompt, not only from the one of their menu entry.

**GTK programs in WinPE.** WinPE has neither OpenGL nor Direct2D, and a GTK 3 program asks for both: without
`opengl32.dll` it does not start at all (`0xC0000135`), and without `d2d1.dll` it dies at the first text it draws
(cairo calls `D2D1CreateFactory` through a null pointer). So the build downloads [Mesa](https://github.com/pal1000/mesa-dist-win)
(MIT), keeps its software `opengl32.dll` and `libgallium_wgl.dll` in a folder of the `PATH`, and `startnet.cmd`
sets `PANGOCAIRO_BACKEND=fc`, which makes Pango draw text with FreeType. That is all Manzolo Commander, Manzolo
Notepad and Manzolo System Info need; another GTK 3 program should start the same way.

All of them were started inside the built image (QEMU): the ones that did not start cleanly are not in the
list (System Informer: side-by-side error; Notepad++: an icon error at every start, replaced by Notepad3). To add one, add a package to `tools.json`: a `url` or
a `github` repository with an `asset` pattern, the `kind` (`zip`, `msi`, `exe`, or `7z` for an installer that is an archive underneath) and its Start menu
`entries`. A package of libraries has no entries: `keep` lists the files wanted, `path` the folder to put in the `PATH`. Left out on purpose: HWiNFO (its licence does not allow bundling without permission) and CPU-Z
(CPUID's terms of service do not allow automated downloads from its site; put it in `ManzoloPE\Tools` on the stick yourself).
Each tool keeps its own licence: read it before using it at work.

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
- **Text comes out italic in WinPE**: it ships Segoe UI *without its regular face* (`segoeui.ttf`),
  so asking for "Segoe UI" gives the italic one. Tahoma is there in both weights: the shell and the
  menu use it when `segoeui.ttf` is missing.
- **WinPE amd64 runs 64-bit programs only.** A 32-bit tool, or a 64-bit one behind a 32-bit
  launcher, does nothing. The build removes them.
- **Not every component has a language pack** (`WinPE-FMAPI` has none): adding a missing
  `…_en-us.cab` makes DISM fail.
- **`taskkill` is not in WinPE**; `Stop-Process` in PowerShell is.
- **Testing in QEMU: use `-cpu host`.** With the default `qemu64` CPU this WinPE shows the Windows
  logo and reboots.
- **Testing in QEMU, UEFI, from Ventoy: use `virtio-vga`.** With `-vga std` Windows runs but the
  screen is coloured stripes.

## Tested

| What | Result |
|---|---|
| Build on Windows 11, from a clean snapshot | ok, ~15 minutes on 2 vCPU |
| Build on GitHub's Windows runner | see the badge above |
| Boot the ISO in QEMU, BIOS and UEFI | base: reaches the prompt; full: the desktop opens, network up |
| Every tool of the list started inside the image | ok in QEMU, Firefox included; the two that did not start cleanly were removed |
| Tools from a stick in the Start menu | ok in QEMU (a USB stick with an MBR partition) |
| Boot from Ventoy 1.1.x in QEMU, BIOS and UEFI | reaches the prompt |
| Boot repair, Windows 11 on a UEFI disk (QEMU): BCD deleted; EFI partition zeroed; EFI partition deleted | each time Windows did not start before and reached the desktop after, also with a firmware that remembered nothing |
| Boot repair, Windows 10 on a BIOS disk (QEMU): no active partition, no boot files | "No bootable device" before, Windows starts after. The stick was started in UEFI mode: started in BIOS mode, not tried |
| A Windows partition that WinPE leaves without a drive letter (QEMU: the letter removed and the GPT "no drive letter" attribute set) | found by the boot repair and by "Where is Windows?", each after taking the letter away again. Seen first on a real PC with five disks, where nothing found Windows: with this fix, Windows is found there too (2026-12-31) |
| No network? (QEMU, a virtio network card WinPE has no driver for) | no adapter before; after loading the 92 network drivers of the installed Windows, an address and the gateway answers. On the same real PC, which had no network at all: the network works (2026-12-31). Wi-Fi cannot work |
| `sfc` and DISM `/ScanHealth` on a Windows 11 that is off | both run and end clean, Windows starts afterwards; `/RestoreHealth` and the undo of a pending update were not run (nothing to repair) |
| Boot repair, the window with buttons (QEMU, Windows 11 on UEFI): BCD deleted; EFI partition zeroed; a DISM `/ScanHealth` | repaired with keyboard only, Windows reached the desktop after each; the progress of DISM shown while the window stays alive. The other faults were repaired with the text version, which runs the same commands |
| First aid guide, its commands run one by one inside the image (QEMU, Windows 11 on UEFI, throw-away copies) | all of them answer. Those that change something too: boot settings, a driver added to and removed from the offline Windows, an update package removed, pending actions reverted, the EFI partition checked, formatted and filled again, `sfc`, DISM `/ScanHealth` and `/RestoreHealth` (also from an `install.wim`), the clean-up of a full disk, `robocopy` and a DISM capture to another disk. Windows started afterwards. Not run: the registry copied back from `RegBack` (empty on a current Windows) |
| First aid guide, "The internal disk does not show up" (a virtio disk WinPE has no driver for) | not listed before; listed after loading the drivers of a folder with `drvload`, then partitioned and used |
| First aid guide, no network and a shared folder (a virtio card, drivers from a folder; a guest share) | no adapter before; an address, the gateway answers, `net use` and a file copied to the share after. A share that asks for a password: not tried |
| First aid guide, "BOOTMGR is missing" (the stick started in BIOS mode; Windows 10 applied on an MBR disk with no boot files) | "No bootable device" before; after `active`, `bcdboot /f BIOS` and `bootsect`, Windows starts |
| First aid guide, BitLocker (Windows 11 encrypted for real, TPM and recovery password) | the drive is locked and the guide says so; a wrong key is refused, the right one unlocks; protection suspended, Windows starts; `-off` decrypts and Windows starts while it goes on. `tests\first-aid.Tests.ps1` checks the text, the risk marks and the search (runs in the Action) |
| Boot repair, diagnosis and plans | `tests\boot-repair.Tests.ps1`: made-up disks, a healthy one and one per fault (runs in the Action) |
| Real hardware | one desktop PC (2026-12-31): starts from Ventoy, finds Windows, network after loading its drivers. Secure Boot, a laptop, BitLocker on a real PC: not tested yet |

## Roadmap

Ideas, in the order we would do them (from a review by Codex, 2026-12-12; "save the data" and the guided boot repair are done):

1. **Real hardware**: two or three PCs, Secure Boot, directly and from Ventoy; load `.inf` drivers
   from the stick (storage, Ethernet) when the internal disk does not show up. Wi-Fi is not officially
   supported in WinPE.
2. **BitLocker, guided**: choose the volume, show the key ID, unlock with the recovery key, never
   writing the key to a log.
3. **Boot repair on real PCs**: the guided repair is done and tried in virtual machines; a real PC
   with BitLocker, a second system next to Windows, a 4K-sector disk.
4. **Shell**: the first drive scan still blocks; removed devices; search in the Start menu and full
   keyboard use; a clickable network panel (adapter, gateway, DNS; APIPA shown as no address); a list
   for windows that do not fit in the taskbar.
5. **Pinned versions and hashes** for every download, the ADK version included, and a manifest of
   what went into each build, to rebuild a stick that was already tested.
6. **Stricter CI**: the expected tool list, broken configurations, launcher regressions.
7. **Short task sheets**: "disk not found", "Windows does not start", "save the documents".

Not planned: more tools for their own sake, another redesign, a full tray, offline password reset,
remote control. A memory test is better as a separate ISO next to this one on the Ventoy stick.

## Licence and credits

**What is MIT here**: the scripts, the documentation text and the diagnosis scripts of this
repository ([LICENSE](LICENSE)); the shell and its icon set are MIT in
[their own repository](https://github.com/manzolo/manzolo-pe-shell). Everything else keeps its own terms:

- **Microsoft.** Windows, Windows PE and the Windows ADK are Microsoft's and stay under Microsoft's
  licence terms, which you accept when you install the ADK: read them. Windows PE is licensed for
  **installing and recovering Windows**, not as a general-purpose system. No Microsoft file and no
  ISO is distributed here. Microsoft and Windows are trademarks of the Microsoft group of companies;
  this project is not affiliated with or endorsed by Microsoft. The screenshots here show our own
  programs (the shell, the repair window) without the frame Windows draws around a window; in one of
  them the output box holds text printed by a Windows command (`bcdedit`).
- **The tools.** Each one is downloaded from its own site on your machine and keeps its own licence
  (GPL, LGPL, MIT, or free-to-use proprietary terms for Sysinternals and NirSoft): nothing is
  redistributed here, and the ISO you build is for you, not for publishing. The details, with sources,
  are in [docs/RIGHTS-AUDIT.md](docs/RIGHTS-AUDIT.md). Program icons visible in the screenshots belong
  to their projects.
- **The wallpaper** (`wallpaper/manzolo-pe.jpg`) is an AI-generated picture (OpenAI's image tool, in
  Codex) made from a family photo of the author as a child, with his consent. The photo was taken by a
  member of his family and is used here with the family's agreement. Whatever rights the
  author holds in it are offered under the MIT licence; it is not a licence to the depicted person's
  identity. Use `-Wallpaper` or `-NoWallpaper` for your own build.
- **The video** is not under MIT. Its voice is synthetic (XTTS-v2): the narration is subject to the
  [Coqui Public Model License 1.0.0](https://huggingface.co/coqui/XTTS-v2/blob/main/LICENSE.txt),
  **non-commercial use only**. The music is Erik Satie's Gymnopédie No. 1 played by Robin Alciatore
  for Musopen, a public-domain recording
  ([the file on Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Erik_Satie_-_gymnopedies_-_la_1_ere._lent_et_douloureux.ogg)).

The shell was written with Claude, reviewed and drawn with Codex.
