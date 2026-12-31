<#
  Tests of the diagnosis and of the repair plans of scripts\boot-repair.ps1, on made-up disks:
  a healthy PC must come out clean, and each fault put in on purpose must be found, with the right
  commands proposed. No disk is read: Get-Findings and Get-Plan are pure functions.
  Run: powershell -NoProfile -File tests\boot-repair.Tests.ps1   (pwsh works too). Exit 1 if a check fails.
#>
$ErrorActionPreference = 'Stop'
$env:MANZOLO_PE_TEST = '1'
. "$PSScriptRoot/../scripts/boot-repair.ps1"
$script:failed = 0; $script:checks = 0
function Check($name, $cond) { $script:checks++; if (-not $cond) { $script:failed++; Write-Host "FAIL  $name" -ForegroundColor Red } }
function Ids($c) { @(Get-Findings $c | ForEach-Object Id) }
function Bad($c) { @(Get-Findings $c | Where-Object { $_.Level -eq 'bad' } | ForEach-Object Id) }
function Plans($c) { @(Get-PlanIds @(Get-Findings $c) $c) }
function Cmds($plan) { @($plan.Steps | ForEach-Object { if ($_.DiskPart) { 'diskpart: ' + ($_.DiskPart -join ' / ') } else { $_.Cmd } }) }

# A healthy Windows 11 on a GPT disk: EFI (1), MSR (2), Windows (3), recovery (4). The stick started in UEFI mode.
function New-Uefi {
    [pscustomobject]@{
        Firmware = 'UEFI'; Source = ''; SysCount = 1; HasMsr = $true; Bootsect = $true; NewLetter = 'T:'
        Disk = [pscustomobject]@{ Number = 0; Style = 'GPT'; LargestFree = [long]0 }
        Win = [pscustomobject]@{ Letter = 'C:'; Disk = 0; Part = 3; Name = 'Windows 11'; Build = 26100; Locale = ''; WinloadEfi = $true; WinloadExe = $true
                                 BootSrc = $true; SystemHive = $true; Pending = $false; Dirty = $false; Free = [long]40GB; Encrypted = $false }
        Sys = [pscustomobject]@{ Letter = 'S:'; Part = 1; Size = [long]100MB; Free = [long]70MB; Readable = $true; HasEfi = $true; Bootmgfw = $true; BootX64 = $true
                                 Bootmgr = $false; Bcd = $true; BcdReadable = $true; OsDevices = @('partition=C:'); OtherLoaders = @() }
    }
}
# A healthy Windows 10 on an MBR disk: one active partition with Windows and its boot files.
function New-Bios {
    $c = New-Uefi
    $c.Firmware = 'BIOS'; $c.Disk.Style = 'MBR'; $c.HasMsr = $false; $c.Win.Part = 1; $c.Win.Name = 'Windows 10'; $c.Win.Build = 19045
    $c.Sys = [pscustomobject]@{ Letter = 'C:'; Part = 1; Size = [long]60GB; Free = [long]40GB; Readable = $true; HasEfi = $false; Bootmgfw = $false; BootX64 = $false
                                Bootmgr = $true; Bcd = $true; BcdReadable = $true; OsDevices = @('partition=C:'); OtherLoaders = @() }
    $c
}

foreach ($lang in 'en', 'it') {
    $it = $lang -eq 'it'

    # Healthy: nothing wrong, and the repairs are only offered as things to try, the mild ones.
    $c = New-Uefi
    Check "$lang healthy UEFI is clean" ((Bad $c).Count -eq 0)
    Check "$lang healthy UEFI plans" ((Plans $c) -join ',' -eq 'uefi-rebuild,esp-format,sfc,dism,chkdsk')
    $c = New-Bios
    Check "$lang healthy BIOS is clean" ((Bad $c).Count -eq 0)
    Check "$lang healthy BIOS plans" ((Plans $c) -join ',' -eq 'bios-rebuild,sfc,dism,chkdsk')

    # BCD gone: found, and bcdboot is proposed without renaming a file that is not there.
    $c = New-Uefi; $c.Sys.Bcd = $false; $c.Sys.BcdReadable = $false; $c.Sys.OsDevices = @()
    Check "$lang BCD missing found" ((Bad $c) -join ',' -eq 'BCD_MISSING')
    Check "$lang BCD missing first plan" ((Plans $c)[0] -eq 'uefi-rebuild')
    $cm = Cmds (Get-Plan 'uefi-rebuild' $c 'T1')
    Check "$lang BCD missing no rename" (-not ($cm -match '^ren '))
    Check "$lang BCD missing bcdboot" ($cm -contains 'bcdboot C:\Windows /s S: /f UEFI')
    Check "$lang backup before bcdboot" ($cm[0] -eq 'mkdir "C:\ManzoloPE-boot-backup-T1"' -and $cm[1] -like 'robocopy S:\EFI "C:\ManzoloPE-boot-backup-T1\EFI"*')

    # BCD damaged: the old one is set aside before the new one is written, and the last step reads it back.
    $c = New-Uefi; $c.Sys.BcdReadable = $false; $c.Sys.OsDevices = @()
    Check "$lang BCD unreadable found" ((Bad $c) -join ',' -eq 'BCD_UNREADABLE')
    $cm = Cmds (Get-Plan 'uefi-rebuild' $c 'T1')
    $iRen = [array]::IndexOf($cm, 'ren "S:\EFI\Microsoft\Boot\BCD" BCD.old-T1'); $iBoot = [array]::IndexOf($cm, 'bcdboot C:\Windows /s S: /f UEFI')
    Check "$lang rename before bcdboot" ($iRen -gt 0 -and $iBoot -gt $iRen -and $cm[$iRen - 1] -like 'attrib -h -s -r*')
    Check "$lang verify last" ($cm[-1] -eq 'bcdedit /store "S:\EFI\Microsoft\Boot\BCD" /enum osloader')

    # BCD that points to another partition, or to none.
    $c = New-Uefi; $c.Sys.OsDevices = @('partition=D:')
    Check "$lang BCD elsewhere found" ((Bad $c) -join ',' -eq 'BCD_ELSEWHERE')
    $c = New-Uefi; $c.Sys.OsDevices = @('partition=D:', 'partition=C:')
    Check "$lang BCD with two Windows is clean" ((Bad $c).Count -eq 0)
    $c = New-Uefi; $c.Sys.OsDevices = @()
    Check "$lang BCD empty found" ((Bad $c) -join ',' -eq 'BCD_NO_ENTRY')

    # Boot manager gone from the EFI partition; fallback loader gone (a warning, not a fault).
    $c = New-Uefi; $c.Sys.Bootmgfw = $false
    Check "$lang bootmgfw missing found" ((Bad $c) -join ',' -eq 'ESP_NO_BOOTMGR' -and (Plans $c)[0] -eq 'uefi-rebuild')
    $c = New-Uefi; $c.Sys.BootX64 = $false
    Check "$lang fallback missing is a warning" ((Bad $c).Count -eq 0 -and (Ids $c) -contains 'ESP_NO_FALLBACK' -and (Plans $c)[0] -eq 'uefi-rebuild')

    # EFI partition unreadable: format it, by disk and partition number, with a letter of its own; nothing to copy first.
    $c = New-Uefi; $c.Sys = [pscustomobject]@{ Letter = ''; Part = 1; Size = [long]100MB; Free = [long]0; Readable = $false; HasEfi = $false; Bootmgfw = $false; BootX64 = $false; Bootmgr = $false; Bcd = $false; BcdReadable = $false; OsDevices = @(); OtherLoaders = @() }
    Check "$lang ESP raw found" ((Bad $c) -join ',' -eq 'ESP_RAW')
    Check "$lang ESP raw plans" ((Plans $c) -join ',' -eq 'esp-format,sfc,dism,chkdsk')
    $p = Get-Plan 'esp-format' $c 'T1'; $cm = Cmds $p
    Check "$lang ESP raw diskpart" ($cm -contains 'diskpart: select disk 0 / select partition 1 / format fs=fat32 quick label=SYSTEM / assign letter=T')
    Check "$lang ESP raw no copy" (-not ($cm -match '^robocopy'))
    Check "$lang ESP raw bcdboot on the new letter" ($cm -contains 'bcdboot C:\Windows /s T: /f UEFI')
    Check "$lang ESP format is high risk" ($p.Risk -eq 'high')

    # No EFI partition: shrink Windows only when the disk has no room; no second MSR.
    $c = New-Uefi; $c.Sys = $null; $c.SysCount = 0; $c.HasMsr = $false
    Check "$lang ESP missing found" ((Bad $c) -join ',' -eq 'ESP_MISSING' -and (Ids $c) -contains 'MSR_MISSING')
    Check "$lang ESP missing plans" ((Plans $c) -join ',' -eq 'esp-create,sfc,dism,chkdsk')
    $cm = Cmds (Get-Plan 'esp-create' $c 'T1')
    Check "$lang ESP create checks first" ($cm[0] -eq 'chkdsk C:')
    Check "$lang ESP create shrinks" ($cm[1] -eq 'diskpart: select disk 0 / select partition 3 / shrink desired=300 minimum=300 / create partition efi size=260 / format fs=fat32 quick label=SYSTEM / assign letter=T / create partition msr size=16')
    $c.Disk.LargestFree = [long]1GB; $c.HasMsr = $true
    $cm = Cmds (Get-Plan 'esp-create' $c 'T1')
    Check "$lang ESP create in free space" ($cm[1] -eq 'diskpart: select disk 0 / create partition efi size=260 / format fs=fat32 quick label=SYSTEM / assign letter=T')

    # More than one EFI partition and none chosen: said, not decided.
    $c = New-Uefi; $c.Sys = $null; $c.SysCount = 2
    Check "$lang many ESP is not decided" ((Ids $c) -contains 'ESP_MANY' -and (Plans $c) -notcontains 'uefi-rebuild' -and (Plans $c) -notcontains 'esp-create')

    # The stick started the wrong way for this disk.
    $c = New-Uefi; $c.Firmware = 'BIOS'
    Check "$lang PE in BIOS on a GPT disk" ((Ids $c) -contains 'PE_MODE')
    Check "$lang PE in UEFI on a GPT disk" ((Ids (New-Uefi)) -notcontains 'PE_MODE')

    # BIOS: no active partition; boot manager gone.
    $c = New-Bios; $c.Sys = $null; $c.SysCount = 0
    Check "$lang no active found" ((Bad $c) -join ',' -eq 'NO_ACTIVE' -and (Plans $c)[0] -eq 'bios-rebuild')
    $cm = Cmds (Get-Plan 'bios-rebuild' $c 'T1')
    Check "$lang no active commands" (($cm -join ' | ') -eq 'mkdir "C:\ManzoloPE-boot-backup-T1" | diskpart: select disk 0 / select partition 1 / active | bcdboot C:\Windows /s C: /f BIOS | bootsect /nt60 C: /mbr | bcdedit /store "C:\Boot\BCD" /enum osloader')
    $c = New-Bios; $c.Sys.Bootmgr = $false
    Check "$lang bootmgr missing found" ((Bad $c) -join ',' -eq 'BIOS_NO_BOOTMGR')
    $cm = Cmds (Get-Plan 'bios-rebuild' $c 'T1')
    Check "$lang BIOS keeps the old BCD" ($cm -contains 'copy /y "C:\Boot\BCD" "C:\ManzoloPE-boot-backup-T1\BCD"' -and $cm -contains 'ren "C:\Boot\BCD" BCD.old-T1' -and -not ($cm -match '^diskpart'))
    $c = New-Bios; $c.Bootsect = $false
    Check "$lang no bootsect: said and not proposed" ((Ids $c) -contains 'NO_BOOTSECT' -and -not ((Cmds (Get-Plan 'bios-rebuild' $c 'T1')) -match '^bootsect'))

    # Windows itself: files, registry, filesystem, update, BitLocker, the language of the boot menu.
    $c = New-Uefi; $c.Win.WinloadEfi = $false
    Check "$lang winload missing" ((Bad $c) -join ',' -eq 'WINLOAD_MISSING' -and (Plans $c)[0] -eq 'sfc')
    $c = New-Uefi; $c.Win.SystemHive = $false
    Check "$lang hive missing" ((Bad $c) -join ',' -eq 'HIVE_MISSING')
    $c = New-Uefi; $c.Win.Dirty = $true
    Check "$lang dirty: chkdsk first, once" ((Plans $c)[0] -eq 'chkdsk' -and @((Plans $c) -eq 'chkdsk').Count -eq 1)
    $cm = Cmds (Get-Plan 'chkdsk' $c 'T1')
    Check "$lang chkdsk looks before repairing" (($cm -join ' | ') -eq 'chkdsk C: | chkdsk C: /f /x')
    $c = New-Uefi; $c.Win.Pending = $true
    Check "$lang pending update" ((Plans $c) -contains 'revert-pending' -and (Cmds (Get-Plan 'revert-pending' $c 'T1')) -contains 'dism /image:C:\ /cleanup-image /revertpendingactions')
    Check "$lang no pending, no revert" ((Plans (New-Uefi)) -notcontains 'revert-pending')
    $c = New-Uefi; $c.Win.Encrypted = $true
    Check "$lang BitLocker warned" ((Ids $c) -contains 'BITLOCKER' -and (Get-Plan 'uefi-rebuild' $c 'T1').Before.Count -eq 3)
    Check "$lang no BitLocker, no warning" ((Ids (New-Uefi)) -notcontains 'BITLOCKER' -and (Get-Plan 'uefi-rebuild' (New-Uefi) 'T1').Before.Count -eq 2)
    $c = New-Uefi; $c.Win.Locale = 'it-it'
    Check "$lang locale" ((Cmds (Get-Plan 'uefi-rebuild' $c 'T1')) -contains 'bcdboot C:\Windows /s S: /f UEFI /l it-it')
    $c = New-Uefi; $c.Sys.OtherLoaders = @('ubuntu')
    Check "$lang another system is named" (((Get-Plan 'uefi-rebuild' $c 'T1').Before -join ' ') -like '*ubuntu*')

    # DISM: looks before repairing, on the Windows that is off; the installation files are used when there are some.
    $cm = Cmds (Get-Plan 'dism' (New-Uefi) 'T1')
    Check "$lang DISM without source" (($cm -join ' | ') -eq 'mkdir "C:\ManzoloPE-scratch" | dism /image:C:\ /cleanup-image /scanhealth /scratchdir:"C:\ManzoloPE-scratch" | dism /image:C:\ /cleanup-image /restorehealth /scratchdir:"C:\ManzoloPE-scratch"')
    $c = New-Uefi; $c.Source = 'esd:E:\sources\install.esd:1'
    $p = Get-Plan 'dism' $c 'T1'
    Check "$lang DISM with source" ((Cmds $p)[2] -eq 'dism /image:C:\ /cleanup-image /restorehealth /source:esd:E:\sources\install.esd:1 /limitaccess /scratchdir:"C:\ManzoloPE-scratch"')
    Check "$lang DISM names the source" (($p.Before -join ' ') -like '*E:\sources\install.esd *')
    Check "$lang DISM after sfc" ([array]::IndexOf((Plans (New-Uefi)), 'dism') -eq [array]::IndexOf((Plans (New-Uefi)), 'sfc') + 1)

    # The treasure hunt: what the user saw changes the order, never hides a fault that was found.
    Check "$lang six symptoms" ((Get-Symptoms).Count -eq 6 -and -not ((Get-Symptoms) | Where-Object { $_.Text.Length -lt 20 }))
    $c = New-Uefi; $f = @(Get-Findings $c); $pl = @(Get-PlanIds $f $c)
    foreach ($sy in (Get-Symptoms)) {
        $r = Get-Route $sy.Id $f $pl $c
        Check "$lang route $($sy.Id): same repairs" ((@($r.PlanIds) | Sort-Object) -join ',' -eq (($pl | Sort-Object) -join ','))
        Check "$lang route $($sy.Id): advice" ($r.Advice.Length -gt 60)
    }
    Check "$lang blue screen: system files first" ((Get-Route 'blue' $f $pl $c).PlanIds[0] -eq 'sfc')
    Check "$lang wheel: filesystem first" ((Get-Route 'wheel' $f $pl $c).PlanIds[0] -eq 'chkdsk')
    Check "$lang message, healthy: engine order" ((Get-Route 'message' $f $pl $c).PlanIds -join ',' -eq ($pl -join ','))
    $c = New-Uefi; $c.Win.Pending = $true; $f = @(Get-Findings $c); $pl = @(Get-PlanIds $f $c)
    Check "$lang loop with a pending update: undo it first" ((Get-Route 'loop' $f $pl $c).PlanIds[0] -eq 'revert-pending')
    $c = New-Uefi; $c.Sys.Bcd = $false; $c.Sys.BcdReadable = $false; $c.Sys.OsDevices = @(); $f = @(Get-Findings $c); $pl = @(Get-PlanIds $f $c)
    foreach ($sy in (Get-Symptoms)) { Check "$lang BCD missing stays first for $($sy.Id)" ((Get-Route $sy.Id $f $pl $c).PlanIds[0] -eq 'uefi-rebuild') }
    Check "$lang BCD missing, blue: the other boot repair, then the system files" (((Get-Route 'blue' $f $pl $c).PlanIds[0..2] -join ',') -eq 'uefi-rebuild,esp-format,sfc')
    $c = New-Bios; $c.Sys = $null; $c.SysCount = 0; $f = @(Get-Findings $c); $pl = @(Get-PlanIds $f $c)
    Check "$lang no active stays first for wheel" ((Get-Route 'wheel' $f $pl $c).PlanIds[0] -eq 'bios-rebuild')

    # A disk with no partition table: nothing is proposed.
    $c = New-Uefi; $c.Disk.Style = 'RAW'
    Check "$lang no table" ((Ids $c) -join ',' -eq 'DISK_NO_TABLE' -and (Plans $c).Count -eq 0)

    # Every command that changes the disk asks for the whole word, and no command that only reads does.
    $all = @()
    foreach ($ctx in (New-Uefi), (New-Bios)) {
        $ctx.Win.Pending = $true
        foreach ($id in (Plans $ctx)) { $all += (Get-Plan $id $ctx 'T1').Steps }
    }
    $c = New-Uefi; $c.Sys = $null; $c.SysCount = 0; $all += (Get-Plan 'esp-create' $c 'T1').Steps
    $c = New-Bios; $c.Sys = $null; $c.SysCount = 0; $all += (Get-Plan 'bios-rebuild' $c 'T1').Steps
    foreach ($st in $all) {
        $text = if ($st.DiskPart) { $st.DiskPart -join ' ' } else { $st.Cmd }
        $writes = $text -match '^(ren|bcdboot|bootsect|sfc) |^dism .*(revertpendingactions|restorehealth)|format fs=|shrink|create partition|^select .* active$|chkdsk .* /f'
        Check "$lang danger mark: $text" ($st.Danger -eq [bool]$writes)
        Check "$lang explained: $text" ($st.What.Length -gt 40)
    }
    Check "$lang plans collected" ($all.Count -gt 25)
}
# Long lines are broken between words and keep their indent; nothing is lost.
$long = '   Risk: ' + (('word ' * 40).Trim())
$w = @(Wrap $long 60)
Check 'wrap: every line fits' (-not ($w | Where-Object { $_.Length -gt 60 }))
Check 'wrap: indent kept' (-not ($w | Where-Object { -not $_.StartsWith('   ') -or $_.StartsWith('    ') }))
Check 'wrap: nothing lost' ((($w | ForEach-Object { $_.Trim() }) -join ' ') -eq $long.Trim())
Check 'wrap: short line untouched' ((@(Wrap '  short' 60)).Count -eq 1 -and @(Wrap '  short' 60)[0] -eq '  short')
Check 'wrap: empty line' ((@(Wrap '' 60)).Count -eq 1)

# The two languages really are two.
$it = $false; $en = (Get-Findings (New-Bios | ForEach-Object { $_.Sys = $null; $_ }))[0].Text
$it = $true; $ita = (Get-Findings (New-Bios | ForEach-Object { $_.Sys = $null; $_ }))[0].Text
Check 'two languages' ($en -like 'No partition*' -and $ita -like 'Nessuna partizione*')

# The two scripts: no syntax errors, saved with the BOM, and the window uses only what the engine has.
$dir = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts'
foreach ($f in 'boot-repair.ps1', 'boot-repair-gui.ps1') {
    $err = $null; $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $dir $f), [ref]$null, [ref]$err)
    Check "$f parses" (-not $err)
    $b = [IO.File]::ReadAllBytes((Join-Path $dir $f))
    Check "$f has the BOM" ($b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
    $names = @($ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object Name)
    if ($f -notlike '*gui*') { $engine = $names; continue }
    foreach ($fn in 'Get-Firmware', 'Read-Pc', 'Get-SysParts', 'New-Context', 'Get-Findings', 'Get-PlanIds', 'Get-Plan', 'Get-Symptoms', 'Get-Route', 'Show-Disks', 'Show-Steps', 'Size', 'L') {
        Check "the window calls $fn, which the engine has" ($engine -contains $fn)
    }
}

Write-Host "$($script:checks - $script:failed) of $($script:checks) checks passed"
if ($script:failed) { exit 1 }
