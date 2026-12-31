<#
  Manzolo PE - Windows does not start: diagnosis and guided repair of the boot (Windows 10 and 11).
  1. Reads disks and partitions and says what each one is (EFI system, MSR, recovery, Windows).
  2. Checks what the boot needs, for a UEFI disk (GPT) or a BIOS one (MBR), and lists what is wrong.
  3. Proposes repairs: for each, why, what to check first, and every command with what it does.
     Nothing is written until you ask for it; each command is shown, explained and confirmed, one by one.
  The diagnosis (Get-Findings) and the plans (Get-Plan) are pure functions of what was read:
  tests\boot-repair.Tests.ps1 feeds them made-up disks. MANZOLO_PE_TEST=1 loads the functions only.
  This is the text version (boot-repair /text) and the engine of the window: boot-repair-gui.ps1 loads
  everything up to the conversation with MANZOLO_PE_LIB=1. What to look at first comes from the symptom (Get-Route).
  -Report FILE also writes what was shown to FILE.
  Exit: 0 closed by the user, 2 nothing to work on.
  Saved as UTF-8 with BOM: Windows PowerShell 5.1 reads a file without BOM as ANSI.
#>
param([string]$Report)
$ErrorActionPreference = 'Stop'
$script:Log = New-Object Collections.Generic.List[string]
$langFile = 'X:\ManzoloPE\lang.txt'
$it = (Test-Path $langFile) -and ((Get-Content $langFile -Raw).Trim() -like 'it*')
if ($env:MANZOLO_PE_LANG) { $it = $env:MANZOLO_PE_LANG -like 'it*' }
function L($en, $itx) { if ($it) { $itx } else { $en } }
# A long line is broken between words, keeping its indent: the console would cut it in the middle of a word.
function Wrap($m, $width) {
    $m = "$m"
    if ($m.Length -le $width) { return @($m) }
    $indent = ' ' * ($m.Length - $m.TrimStart().Length)
    $out = New-Object Collections.Generic.List[string]; $line = ''
    foreach ($word in ($m.Trim() -split ' ')) {
        if ($line -and ($indent.Length + $line.Length + 1 + $word.Length) -gt $width) { $out.Add($indent + $line); $line = $word }
        elseif ($line) { $line += " $word" } else { $line = $word }
    }
    if ($line) { $out.Add($indent + $line) }
    @($out)
}
function Say($m, $color) {
    $script:Log.Add("$m")
    $width = 100; try { $width = [Math]::Max(60, $Host.UI.RawUI.WindowSize.Width - 4) } catch { }
    foreach ($x in (Wrap $m $width)) { if ($color) { Write-Host $x -ForegroundColor $color } else { Write-Host $x } }
}
function Size($b) { if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } elseif ($b -ge 1MB) { '{0:N0} MB' -f ($b / 1MB) } else { '{0:N0} KB' -f ($b / 1KB) } }
# Read-Host adds ': ' to every prompt: ask with our own text. With no keyboard (a test) the answer is empty.
function Read-Answer($prompt) { Write-Host $prompt -NoNewline; $a = [Console]::ReadLine(); if ($null -eq $a) { $a = ''; $script:Eof = $true }; $script:Log.Add("$prompt$a"); $a }
function Ask($prompt, $valid) {
    while ($true) {
        $a = (Read-Answer $prompt).Trim().ToUpper()
        if ($a -eq '' -or $valid -contains $a) { return $a }
        Say (L "  '$a' is not one of the choices." "  '$a' non è tra le scelte.") Yellow
    }
}
function Save-Report { if ($Report) { $script:Log | Set-Content $Report -Encoding UTF8 } }
function Stop-Here($m, $rc) { if ($m) { Say $m Yellow }; Say ''; Save-Report; Read-Answer (L 'Press Enter to close. ' 'Premi Invio per chiudere. ') | Out-Null; exit $rc }

# ---------------------------------------------------------------- the diagnosis (pure)
# $c: what was read about one Windows and the partition it should start from.
#   Firmware  'UEFI' or 'BIOS': how THIS stick was started
#   Disk      Number, Style ('GPT', 'MBR', other), LargestFree
#   Win       Letter ('C:'), Part, Build, WinloadEfi, WinloadExe, BootSrc, SystemHive, Pending, Dirty, Free, Encrypted
#   Sys       the EFI system partition (GPT) or the active one (MBR), $null when there is none:
#             Letter, Part, Size, Readable, HasEfi, Free, Bootmgfw, BootX64, Bootmgr, Bcd, BcdReadable, OsDevices, OtherLoaders
#   Source    Windows installation files for DISM ('wim:E:\sources\install.wim:1'), '' when there are none
#   SysCount  how many such partitions the disk has; HasMsr; Bootsect (the tool is in this PE)
function Get-Findings($c) {
    $f = New-Object Collections.ArrayList
    function Add($id, $level, $en, $itx) { [void]$f.Add([pscustomobject]@{ Id = $id; Level = $level; Text = (L $en $itx) }) }
    $w = $c.Win.Letter
    $gpt = $c.Disk.Style -eq 'GPT'
    if ($c.Disk.Style -notin @('GPT', 'MBR')) {
        Add 'DISK_NO_TABLE' 'bad' 'The disk has no partition table that Windows recognises.' 'Il disco non ha una tabella delle partizioni che Windows riconosce.'
        return $f
    }
    function Check-Bcd {
        if (-not $c.Sys.Bcd) { Add 'BCD_MISSING' 'bad' 'The boot configuration (BCD) is missing: the boot manager does not know which Windows to start.' 'Manca la configurazione di avvio (BCD): il boot manager non sa quale Windows far partire.' }
        elseif (-not $c.Sys.BcdReadable) { Add 'BCD_UNREADABLE' 'bad' 'The boot configuration (BCD) is there but cannot be read: it is damaged.' 'La configurazione di avvio (BCD) c''è ma non si legge: è danneggiata.' }
        elseif (@($c.Sys.OsDevices).Count -eq 0) { Add 'BCD_NO_ENTRY' 'bad' 'The boot configuration (BCD) has no Windows in it.' 'La configurazione di avvio (BCD) non contiene nessun Windows.' }
        elseif (@($c.Sys.OsDevices) -notcontains "partition=$w") { Add 'BCD_ELSEWHERE' 'bad' "The boot configuration (BCD) does not point to the Windows on $w (it says: $(@($c.Sys.OsDevices) -join ', '))." "La configurazione di avvio (BCD) non punta al Windows su $w (dice: $(@($c.Sys.OsDevices) -join ', '))." }
    }
    if ($gpt) {
        if ($c.SysCount -eq 0) { Add 'ESP_MISSING' 'bad' 'The disk has no EFI system partition: a UEFI PC has nowhere to start from.' 'Il disco non ha la partizione di sistema EFI: un PC UEFI non ha da dove partire.' }
        elseif (-not $c.Sys) { Add 'ESP_MANY' 'warn' 'The disk has more than one EFI system partition: you choose which one.' 'Il disco ha più di una partizione di sistema EFI: scegli tu quale.' }
        elseif (-not $c.Sys.Readable) { Add 'ESP_RAW' 'bad' 'The EFI system partition is there but has no readable FAT32 filesystem: it is damaged.' 'La partizione di sistema EFI c''è ma non ha un filesystem FAT32 leggibile: è danneggiata.' }
        else {
            if (-not $c.Sys.Bootmgfw) { Add 'ESP_NO_BOOTMGR' 'bad' 'The Windows boot manager (\EFI\Microsoft\Boot\bootmgfw.efi) is missing from the EFI system partition.' 'Nella partizione di sistema EFI manca il boot manager di Windows (\EFI\Microsoft\Boot\bootmgfw.efi).' }
            Check-Bcd
            if (-not $c.Sys.BootX64) { Add 'ESP_NO_FALLBACK' 'warn' 'The fallback loader (\EFI\Boot\bootx64.efi) is missing: the PC starts only if its firmware still remembers Windows.' 'Manca il loader di riserva (\EFI\Boot\bootx64.efi): il PC parte solo se il firmware ricorda ancora Windows.' }
            if ($c.Sys.Free -lt 15MB) { Add 'ESP_FULL' 'warn' "The EFI system partition is almost full ($(Size $c.Sys.Free) free): the boot files may not fit." "La partizione di sistema EFI è quasi piena ($(Size $c.Sys.Free) liberi): i file di avvio potrebbero non starci." }
        }
        if (-not $c.HasMsr) { Add 'MSR_MISSING' 'info' 'No MSR partition (Microsoft reserved). Windows starts without it: it is not the cause.' 'Manca la partizione MSR (riservata Microsoft). Windows parte anche senza: non è la causa.' }
        if (-not $c.Win.WinloadEfi) { Add 'WINLOAD_MISSING' 'bad' "$w\Windows\System32\winload.efi is missing: the boot manager has no Windows to load." "Manca $w\Windows\System32\winload.efi: il boot manager non ha un Windows da caricare." }
        if ($c.Firmware -eq 'BIOS') { Add 'PE_MODE' 'warn' 'This disk starts in UEFI mode but the stick was started in BIOS (legacy) mode: the repair cannot tell the firmware about Windows. Better: restart the stick in UEFI mode.' 'Questo disco parte in UEFI ma la chiavetta è stata avviata in BIOS (legacy): la riparazione non può dire al firmware dov''è Windows. Meglio riavviare la chiavetta in modalità UEFI.' }
    } else {
        if (-not $c.Sys) { Add 'NO_ACTIVE' 'bad' 'No partition of the disk is marked active: a BIOS PC does not know where to start from.' 'Nessuna partizione del disco è segnata come attiva: un PC BIOS non sa da dove partire.' }
        else {
            if (-not $c.Sys.Bootmgr) { Add 'BIOS_NO_BOOTMGR' 'bad' "The Windows boot manager ($($c.Sys.Letter)\bootmgr) is missing from the active partition." "Nella partizione attiva manca il boot manager di Windows ($($c.Sys.Letter)\bootmgr)." }
            Check-Bcd
        }
        if (-not $c.Win.WinloadExe) { Add 'WINLOAD_MISSING' 'bad' "$w\Windows\System32\winload.exe is missing: the boot manager has no Windows to load." "Manca $w\Windows\System32\winload.exe: il boot manager non ha un Windows da caricare." }
        if (-not $c.Bootsect) { Add 'NO_BOOTSECT' 'warn' 'bootsect.exe is not in this PE: the boot sector cannot be rewritten from here.' 'In questa PE non c''è bootsect.exe: il settore di avvio non si può riscrivere da qui.' }
        if ($c.Firmware -eq 'UEFI') { Add 'PE_MODE_MBR' 'info' 'This disk starts in BIOS (legacy) mode: the PC must have legacy boot (CSM) on to start it.' 'Questo disco parte in BIOS (legacy): il PC deve avere l''avvio legacy (CSM) acceso per farlo partire.' }
    }
    if (-not $c.Win.BootSrc) { Add 'BOOTSRC_MISSING' 'bad' "$w\Windows\Boot is incomplete: there are no boot files to copy from. The system files are damaged." "$w\Windows\Boot è incompleta: non ci sono file di avvio da cui copiare. I file di sistema sono danneggiati." }
    if (-not $c.Win.SystemHive) { Add 'HIVE_MISSING' 'bad' "The SYSTEM registry file of $w is missing or empty: Windows stops right after the boot manager." "Il file di registro SYSTEM di $w manca o è vuoto: Windows si ferma subito dopo il boot manager." }
    if ($c.Win.Dirty) { Add 'FS_DIRTY' 'warn' "The filesystem of $w asks for a check (it was not closed cleanly, or has errors)." "Il filesystem di $w chiede un controllo (non è stato chiuso bene, o ha errori)." }
    if ($c.Win.Pending) { Add 'PENDING' 'warn' 'An update was left half done (WinSxS\pending.xml): Windows may stop or loop while it starts.' 'Un aggiornamento è rimasto a metà (WinSxS\pending.xml): Windows può fermarsi o girare a vuoto mentre parte.' }
    if ($c.Win.Free -lt 500MB) { Add 'DISK_FULL' 'warn' "Only $(Size $c.Win.Free) free on ${w}: Windows may not manage to start." "Solo $(Size $c.Win.Free) liberi su ${w}: Windows potrebbe non riuscire a partire." }
    if ($c.Win.Encrypted) { Add 'BITLOCKER' 'warn' "$w is encrypted with BitLocker. After ANY repair of the boot, Windows asks for the 48-digit recovery key: have it at hand BEFORE repairing." "$w è cifrato con BitLocker. Dopo QUALUNQUE riparazione dell'avvio Windows chiede la chiave di ripristino di 48 cifre: tienila pronta PRIMA di riparare." }
    if ($c.Win.Build -and $c.Win.Build -lt 10240) { Add 'OLD_WINDOWS' 'warn' 'This is older than Windows 10: the repairs here were written and tried for Windows 10 and 11.' 'È più vecchio di Windows 10: le riparazioni qui sono scritte e provate per Windows 10 e 11.' }
    $f
}

# Which repairs to propose, the first being the one to start from.
function Get-PlanIds($findings, $c) {
    $has = @{}; foreach ($x in $findings) { $has[$x.Id] = $true }
    $ids = New-Object Collections.ArrayList
    if ($has.DISK_NO_TABLE) { return @() }
    if ($has.FS_DIRTY) { [void]$ids.Add('chkdsk') }
    $bcd = $has.BCD_MISSING -or $has.BCD_UNREADABLE -or $has.BCD_NO_ENTRY -or $has.BCD_ELSEWHERE
    if ($c.Disk.Style -eq 'GPT') {
        if ($has.ESP_MISSING) { [void]$ids.Add('esp-create') }
        elseif ($has.ESP_RAW) { [void]$ids.Add('esp-format') }
        elseif ($c.Sys) {
            if ($bcd -or $has.ESP_NO_BOOTMGR -or $has.ESP_NO_FALLBACK) { $ids.Insert(0, 'uefi-rebuild') } else { [void]$ids.Add('uefi-rebuild') }
            [void]$ids.Add('esp-format')
        }
    } else {
        if ($bcd -or $has.NO_ACTIVE -or $has.BIOS_NO_BOOTMGR) { $ids.Insert(0, 'bios-rebuild') } else { [void]$ids.Add('bios-rebuild') }
    }
    if ($has.PENDING) { [void]$ids.Add('revert-pending') }
    if ($has.WINLOAD_MISSING -or $has.BOOTSRC_MISSING) { $ids.Insert(0, 'sfc') } else { [void]$ids.Add('sfc') }
    [void]$ids.Add('dism')
    if (-not $has.FS_DIRTY) { [void]$ids.Add('chkdsk') }
    @($ids)
}

# One repair: why, what to check first, and the commands in order. Each step: What (what the command does,
# in plain words), Cmd (exactly what is run), DiskPart (the lines given to diskpart, when Cmd is diskpart),
# Danger (it erases or rewrites something that cannot be put back by hand), Ok (highest exit code that is fine).
function Get-Plan($id, $c, $stamp) {
    $w = $c.Win.Letter; $n = $c.Disk.Number
    $s = if ($c.Sys -and $c.Sys.Letter) { $c.Sys.Letter } else { $c.NewLetter }
    $bk = "$w\ManzoloPE-boot-backup-$stamp"
    $loc = if ($c.Win.Locale) { " /l $($c.Win.Locale)" } else { '' }
    $steps = New-Object Collections.ArrayList
    function Step($en, $itx, $cmd, $danger, $ok, $dp) { [void]$steps.Add([pscustomobject]@{ What = (L $en $itx); Cmd = $cmd; Danger = [bool]$danger; Ok = [int]$ok; DiskPart = $dp }) }
    function Backup-Folder { Step "Makes a folder on $w for the copies of what is about to be changed. It only adds a folder." "Crea su $w una cartella per le copie di ciò che sta per essere cambiato. Aggiunge solo una cartella." "mkdir `"$bk`"" }
    function Verify($store) { Step 'Reads the new boot configuration and shows it: "osdevice" must name the partition of Windows. It writes nothing.' 'Rilegge la nuova configurazione di avvio e la mostra: «osdevice» deve indicare la partizione di Windows. Non scrive niente.' "bcdedit /store `"$store`" /enum osloader" }
    $before = New-Object Collections.ArrayList
    [void]$before.Add((L 'The data are saved elsewhere, if they matter ("Save the data before repairing", Win+S).' 'I dati sono al sicuro altrove, se contano («Salva i dati prima di riparare», Win+S).'))
    if ($c.Win.Encrypted) { [void]$before.Add((L 'You have the BitLocker recovery key (48 digits): Windows will ask for it at the next start.' 'Hai la chiave di ripristino di BitLocker (48 cifre): Windows la chiederà al prossimo avvio.')) }
    [void]$before.Add((L "The Windows to repair is the one on $w, on disk ${n}: look again at the list above." "Il Windows da riparare è quello su $w, sul disco ${n}: riguarda l'elenco qui sopra."))
    $p = [ordered]@{ Id = $id; Risk = 'low' }
    switch ($id) {
        'uefi-rebuild' {
            $p.Title = L 'Write the boot files again (UEFI)' 'Riscrivi i file di avvio (UEFI)'
            $p.Why = L "Copies the boot manager from $w\Windows to the EFI system partition $s and makes a new boot configuration (BCD) that points to this Windows. The old BCD is kept, with another name. The usual cure when Windows does not start but its files are there." "Copia il boot manager da $w\Windows nella partizione di sistema EFI $s e crea una nuova configurazione di avvio (BCD) che punta a questo Windows. Il BCD vecchio resta, con un altro nome. È la cura solita quando Windows non parte ma i suoi file ci sono."
            $p.Risk = 'medium'
            if ($c.Sys.OtherLoaders) { [void]$before.Add((L "The EFI partition also holds: $($c.Sys.OtherLoaders -join ', '). They are not touched, but the PC will start Windows first." "Nella partizione EFI ci sono anche: $($c.Sys.OtherLoaders -join ', '). Non vengono toccati, ma il PC partirà prima da Windows.")) }
            Backup-Folder
            if ($c.Sys.HasEfi) { Step "Copies the whole content of the EFI system partition ($s\EFI) into that folder: if something goes wrong, the files of before are there. It only reads from $s." "Copia tutto il contenuto della partizione di sistema EFI ($s\EFI) in quella cartella: se qualcosa va storto, i file di prima sono lì. Da $s legge soltanto." "robocopy $s\EFI `"$bk\EFI`" /E /R:1 /W:1 /NP /NFL /NDL /NJH" $false 7 }
            if ($c.Sys.Bcd) {
                Step 'The BCD file is hidden and protected: this takes those marks off, so that it can be renamed. Nothing is deleted.' 'Il file BCD è nascosto e protetto: questo toglie quei segni, per poterlo rinominare. Non si cancella niente.' "attrib -h -s -r `"$s\EFI\Microsoft\Boot\BCD`""
                Step 'Sets the old boot configuration aside with another name, so that a new one is made from scratch. To go back: delete the new BCD and give this one its name again.' 'Mette da parte la vecchia configurazione di avvio con un altro nome, così ne nasce una nuova da zero. Per tornare indietro: cancella il BCD nuovo e ridai a questo il suo nome.' "ren `"$s\EFI\Microsoft\Boot\BCD`" BCD.old-$stamp" $true
            }
            Step "bcdboot copies the boot files of this Windows to $s (/s), for a UEFI PC (/f UEFI), and writes a BCD that starts $w\Windows. When the stick was started in UEFI mode it also tells the firmware to start Windows first." "bcdboot copia i file di avvio di questo Windows su $s (/s), per un PC UEFI (/f UEFI), e scrive un BCD che fa partire $w\Windows. Se la chiavetta è partita in UEFI dice anche al firmware di avviare Windows per primo." "bcdboot $w\Windows /s $s /f UEFI$loc" $true
            Verify "$s\EFI\Microsoft\Boot\BCD"
        }
        'bios-rebuild' {
            $p.Title = L 'Write the boot files and the boot sector again (BIOS)' 'Riscrivi i file di avvio e il settore di avvio (BIOS)'
            $p.Why = L "Copies the boot manager from $w\Windows to the partition the PC starts from ($s), makes a new boot configuration (BCD) and rewrites the boot code at the start of the disk and of that partition." "Copia il boot manager da $w\Windows nella partizione da cui il PC parte ($s), crea una nuova configurazione di avvio (BCD) e riscrive il codice di avvio in testa al disco e a quella partizione."
            $p.Risk = 'medium'
            if (-not $c.Sys) { $s = $w }
            [void]$before.Add((L 'No other boot manager lives at the start of this disk (GRUB of a Linux, a disk encryption): it would be overwritten.' 'In testa a questo disco non vive un altro boot manager (GRUB di un Linux, una cifratura del disco): verrebbe sovrascritto.'))
            Backup-Folder
            if ($c.Sys -and $c.Sys.Bcd) {
                Step 'The BCD file is hidden and protected: this takes those marks off, so that it can be copied and renamed. Nothing is deleted.' 'Il file BCD è nascosto e protetto: questo toglie quei segni, per poterlo copiare e rinominare. Non si cancella niente.' "attrib -h -s -r `"$s\Boot\BCD`""
                Step 'Copies the old boot configuration into the backup folder.' 'Copia la vecchia configurazione di avvio nella cartella delle copie.' "copy /y `"$s\Boot\BCD`" `"$bk\BCD`""
                Step 'Sets the old boot configuration aside with another name, so that a new one is made from scratch.' 'Mette da parte la vecchia configurazione di avvio con un altro nome, così ne nasce una nuova da zero.' "ren `"$s\Boot\BCD`" BCD.old-$stamp" $true
            }
            if (-not $c.Sys) {
                Step "Marks partition $($c.Win.Part) of disk $n as active: it is the mark a BIOS reads to know which partition to start from. Only one partition of a disk can have it." "Segna come attiva la partizione $($c.Win.Part) del disco ${n}: è il segno che un BIOS legge per sapere da quale partizione partire. Solo una partizione per disco può averlo." 'diskpart' $true 0 @("select disk $n", "select partition $($c.Win.Part)", 'active')
            }
            Step "bcdboot copies the boot files of this Windows to $s (/s), for a BIOS PC (/f BIOS), and writes a BCD that starts $w\Windows." "bcdboot copia i file di avvio di questo Windows su $s (/s), per un PC BIOS (/f BIOS), e scrive un BCD che fa partire $w\Windows." "bcdboot $w\Windows /s $s /f BIOS$loc" $true
            if ($c.Bootsect) { Step "bootsect rewrites the boot code of the partition $s (/nt60: the one that looks for bootmgr) and, with /mbr, the one at the very start of the disk. The partition table is not touched; a boot manager that lived there (GRUB) is lost." "bootsect riscrive il codice di avvio della partizione $s (/nt60: quello che cerca bootmgr) e, con /mbr, quello in testa al disco. La tabella delle partizioni non viene toccata; un boot manager che viveva lì (GRUB) va perso." "bootsect /nt60 $s /mbr" $true }
            Verify "$s\Boot\BCD"
        }
        'esp-format' {
            $p.Title = L 'Format the EFI system partition and write the boot files again' 'Formatta la partizione di sistema EFI e riscrivi i file di avvio'
            $p.Why = L "For an EFI system partition that cannot be read any more, or when writing the boot files again was not enough. It ERASES partition $($c.Sys.Part) of disk $n (the small EFI one, never the one of Windows) and fills it again from $w\Windows." "Per una partizione di sistema EFI che non si legge più, o quando riscrivere i file di avvio non è bastato. CANCELLA la partizione $($c.Sys.Part) del disco $n (quella piccola EFI, mai quella di Windows) e la riempie di nuovo da $w\Windows."
            $p.Risk = 'high'
            [void]$before.Add((L "Partition $($c.Sys.Part) of disk $n really is the EFI one: about $(Size $c.Sys.Size), no documents in it." "La partizione $($c.Sys.Part) del disco $n è davvero quella EFI: circa $(Size $c.Sys.Size), nessun documento dentro."))
            [void]$before.Add((L 'No other system starts from it (a Linux next to Windows keeps its GRUB there): it would not start any more.' 'Nessun altro sistema parte da lì (un Linux accanto a Windows ci tiene il suo GRUB): non partirebbe più.'))
            Backup-Folder
            if ($c.Sys.Readable -and $c.Sys.HasEfi) { Step "Copies what can still be read of the EFI system partition into that folder. It only reads from $s." "Copia nella cartella quello che della partizione di sistema EFI si legge ancora. Da $s legge soltanto." "robocopy $s\EFI `"$bk\EFI`" /E /R:1 /W:1 /NP /NFL /NDL /NJH" $false 7 }
            $dp = @("select disk $n", "select partition $($c.Sys.Part)", 'format fs=fat32 quick label=SYSTEM')
            if (-not $c.Sys.Letter) { $dp += "assign letter=$($s.TrimEnd(':'))" }
            Step "diskpart selects disk $n, then its partition $($c.Sys.Part), and makes a new empty FAT32 filesystem in it: EVERYTHING in that partition is erased. A wrong number here erases another partition." "diskpart sceglie il disco $n, poi la sua partizione $($c.Sys.Part), e ci crea un filesystem FAT32 nuovo e vuoto: TUTTO quello che c'è in quella partizione viene cancellato. Un numero sbagliato qui cancella un'altra partizione." 'diskpart' $true 0 $dp
            Step "bcdboot copies the boot files of this Windows to the empty partition $s (/s), for a UEFI PC (/f UEFI), and writes a BCD that starts $w\Windows." "bcdboot copia i file di avvio di questo Windows nella partizione vuota $s (/s), per un PC UEFI (/f UEFI), e scrive un BCD che fa partire $w\Windows." "bcdboot $w\Windows /s $s /f UEFI$loc" $true
            Verify "$s\EFI\Microsoft\Boot\BCD"
        }
        'esp-create' {
            $shrink = $c.Disk.LargestFree -lt 300MB
            $p.Title = L 'Make a new EFI system partition and write the boot files in it' 'Crea una nuova partizione di sistema EFI e scrivici i file di avvio'
            $p.Why = if ($shrink) { L "The disk has no EFI system partition and no free space for one: the partition of Windows is made 300 MB smaller, and in that space a 260 MB EFI partition is made$(if (-not $c.HasMsr) { ' (and a 16 MB MSR one)' })." "Il disco non ha la partizione di sistema EFI né spazio libero per farla: la partizione di Windows viene ristretta di 300 MB, e in quello spazio nasce una partizione EFI da 260 MB$(if (-not $c.HasMsr) { ' (e una MSR da 16 MB)' })." }
                     else { L "The disk has no EFI system partition: a 260 MB one is made in the free space of the disk$(if (-not $c.HasMsr) { ' (and a 16 MB MSR one)' })." "Il disco non ha la partizione di sistema EFI: ne nasce una da 260 MB nello spazio libero del disco$(if (-not $c.HasMsr) { ' (e una MSR da 16 MB)' })." }
            $p.Risk = 'high'
            [void]$before.Add((L 'A deleted partition can often be found again with TestDisk (Disks menu): try that first, it changes less.' 'Una partizione cancellata spesso si ritrova con TestDisk (menu Dischi): prova prima quello, cambia di meno.'))
            if ($shrink) { [void]$before.Add((L "The filesystem of $w is sound (the first step checks it): never shrink a partition with errors." "Il filesystem di $w è sano (il primo passo lo controlla): mai restringere una partizione con errori.")) }
            Step "chkdsk without options only reads: it checks the filesystem of $w and changes nothing. If it reports errors, stop here and repair them first (the plan `"Check and repair the filesystem`")." "chkdsk senza opzioni legge soltanto: controlla il filesystem di $w e non cambia niente. Se segnala errori, fermati qui e riparali prima (il piano «Controlla e ripara il filesystem»)." "chkdsk $w" $false 0
            $dp = @("select disk $n")
            if ($shrink) { $dp += "select partition $($c.Win.Part)", 'shrink desired=300 minimum=300' }
            $dp += 'create partition efi size=260', 'format fs=fat32 quick label=SYSTEM', "assign letter=$($s.TrimEnd(':'))"
            if (-not $c.HasMsr) { $dp += 'create partition msr size=16' }
            $en = "diskpart selects disk $n"; $itx = "diskpart sceglie il disco $n"
            if ($shrink) { $en += ", makes partition $($c.Win.Part) (Windows) 300 MB smaller: the files stay, only free space is taken"; $itx += ", restringe di 300 MB la partizione $($c.Win.Part) (Windows): i file restano, si toglie solo spazio libero" }
            $en += "; makes a 260 MB partition of type EFI in the free space, gives it a FAT32 filesystem and the letter $s"; $itx += "; crea nello spazio libero una partizione da 260 MB di tipo EFI, le dà un filesystem FAT32 e la lettera $s"
            if (-not $c.HasMsr) { $en += '; then a 16 MB MSR partition, which Windows expects on a GPT disk'; $itx += '; poi una partizione MSR da 16 MB, che Windows si aspetta su un disco GPT' }
            Step "$en. It changes the partition table: a wrong disk number here damages another disk." "$itx. Cambia la tabella delle partizioni: un numero di disco sbagliato qui danneggia un altro disco." 'diskpart' $true 0 $dp
            Step "bcdboot copies the boot files of this Windows to the new partition $s (/s), for a UEFI PC (/f UEFI), and writes a BCD that starts $w\Windows." "bcdboot copia i file di avvio di questo Windows nella nuova partizione $s (/s), per un PC UEFI (/f UEFI), e scrive un BCD che fa partire $w\Windows." "bcdboot $w\Windows /s $s /f UEFI$loc" $true
            Verify "$s\EFI\Microsoft\Boot\BCD"
        }
        'chkdsk' {
            $p.Title = L "Check and repair the filesystem of $w" "Controlla e ripara il filesystem di $w"
            $p.Why = L 'A filesystem with errors can stop Windows while it starts. First a look that changes nothing, then the repair.' 'Un filesystem con errori può fermare Windows mentre parte. Prima uno sguardo che non cambia niente, poi la riparazione.'
            $p.Risk = 'medium'
            [void]$before.Add((L 'The disk itself is healthy (Disks > SMART): on a failing disk a repair can lose more files. Image it first.' 'Il disco in sé è sano (Dischi > SMART): su un disco guasto una riparazione può far perdere altri file. Prima fanne un''immagine.'))
            Step "chkdsk without options only reads: it checks the filesystem of $w and says what it finds. It changes nothing." "chkdsk senza opzioni legge soltanto: controlla il filesystem di $w e dice cosa trova. Non cambia niente." "chkdsk $w" $false 3
            Step "chkdsk /f repairs the errors it finds in the filesystem of ${w} (/x: also when a program has it open): files that were damaged can end up in found.000 or be lost. Run it only if the step before reported errors." "chkdsk /f ripara gli errori che trova nel filesystem di ${w} (/x: anche se un programma lo tiene aperto): i file danneggiati possono finire in found.000 o andare persi. Lancialo solo se il passo prima ha segnalato errori." "chkdsk $w /f /x" $true 2
        }
        'revert-pending' {
            $p.Title = L 'Undo the update left half done' 'Annulla l''aggiornamento rimasto a metà'
            $p.Why = L 'Windows was installing updates when it stopped, and now may loop on them at every start. DISM cancels what was not finished; the updates will be offered again later.' 'Windows stava installando aggiornamenti quando si è fermato, e ora può girarci sopra a ogni avvio. DISM annulla quello che non era finito; gli aggiornamenti verranno riproposti più avanti.'
            $p.Risk = 'medium'
            Step "DISM works on the Windows in $w\ (/image), which is not running, and cancels the update steps that were waiting (/revertpendingactions). It can take many minutes." "DISM lavora sul Windows in $w\ (/image), che è spento, e annulla i passi di aggiornamento rimasti in attesa (/revertpendingactions). Può metterci molti minuti." "dism /image:$w\ /cleanup-image /revertpendingactions" $true
        }
        'sfc' {
            $p.Title = L 'Repair the system files of Windows (sfc)' 'Ripara i file di sistema di Windows (sfc)'
            $p.Why = L 'When files of Windows itself are missing or damaged. sfc compares the protected system files with the copies Windows keeps, and puts back the ones that differ.' 'Quando mancano o sono rovinati file di Windows stesso. sfc confronta i file di sistema protetti con le copie che Windows tiene da parte, e rimette quelli diversi.'
            Step "sfc checks every protected file of the Windows in $w\Windows, which is not running (/offwindir), and replaces the damaged ones. It can take half an hour." "sfc controlla ogni file protetto del Windows in $w\Windows, che è spento (/offwindir), e sostituisce quelli rovinati. Può metterci mezz'ora." "sfc /scannow /offbootdir=$w\ /offwindir=$w\Windows" $true
        }
        'dism' {
            $scratch = "$w\ManzoloPE-scratch"
            $p.Title = L 'Check and repair the store of Windows components (DISM)' 'Controlla e ripara l''archivio dei componenti di Windows (DISM)'
            $p.Why = L 'Windows keeps a good copy of each of its files in a store (WinSxS): sfc takes the files from there. If the store itself is damaged, sfc says it could not repair some files: DISM repairs the store, then sfc is run again.' 'Windows tiene una copia buona di ogni suo file in un archivio (WinSxS): sfc prende i file da lì. Se è rovinato l''archivio stesso, sfc dice che non è riuscito a riparare alcuni file: DISM ripara l''archivio, poi si rilancia sfc.'
            if ($c.Source) { [void]$before.Add((L "The Windows installation files found in $(($c.Source -split ':', 2)[1] -replace ':\d+$', '') are of the SAME version and language as the Windows to repair: with different ones DISM stops with an error and changes nothing." "I file di installazione di Windows trovati in $(($c.Source -split ':', 2)[1] -replace ':\d+$', '') sono della STESSA versione e lingua del Windows da riparare: con altri DISM si ferma con un errore e non cambia niente.")) }
            else { [void]$before.Add((L 'No Windows installation files were found (\sources\install.wim or install.esd on a stick or a mounted ISO). Without them DISM can repair only with what the store still has: if it ends with error 0x800f081f, plug in a Windows stick of the same version and language and open this again.' 'Non ho trovato file di installazione di Windows (\sources\install.wim o install.esd su una chiavetta o una ISO montata). Senza, DISM ripara solo con quello che l''archivio ha ancora: se finisce con l''errore 0x800f081f, collega una chiavetta di Windows della stessa versione e lingua e riapri questo strumento.')) }
            Step "DISM needs room for its temporary files, and the stick's own disk (X:) is small: this makes a folder for them on $w. It can be deleted afterwards." "DISM vuole spazio per i suoi file temporanei, e il disco della chiavetta (X:) è piccolo: questo crea una cartella apposta su $w. Dopo si può cancellare." "mkdir `"$scratch`"" $false 1
            Step "DISM works on the Windows in $w\ (/image), which is not running, and checks the whole component store (/scanhealth). It only reads: at the end it says whether the store is healthy, repairable or not repairable. Many minutes." "DISM lavora sul Windows in $w\ (/image), che è spento, e controlla tutto l'archivio dei componenti (/scanhealth). Legge soltanto: alla fine dice se l'archivio è sano, riparabile o non riparabile. Molti minuti." "dism /image:$w\ /cleanup-image /scanhealth /scratchdir:`"$scratch`"" $false
            if ($c.Source) {
                Step "DISM repairs the damaged components of the store (/restorehealth), taking the good ones from the Windows installation files (/source; the number at the end is the edition inside the file) and never from the Internet (/limitaccess). Run it only if the step before said 'repairable'. Half an hour or more." "DISM ripara i componenti rovinati dell'archivio (/restorehealth), prendendo quelli buoni dai file di installazione di Windows (/source; il numero in fondo è l'edizione dentro il file) e mai da Internet (/limitaccess). Lancialo solo se il passo prima ha detto «riparabile». Mezz'ora o più." "dism /image:$w\ /cleanup-image /restorehealth /source:$($c.Source) /limitaccess /scratchdir:`"$scratch`"" $true
            } else {
                Step "DISM repairs the damaged components of the store (/restorehealth) with what the store itself still has. Run it only if the step before said 'repairable'. Half an hour or more." "DISM ripara i componenti rovinati dell'archivio (/restorehealth) con quello che l'archivio stesso ha ancora. Lancialo solo se il passo prima ha detto «riparabile». Mezz'ora o più." "dism /image:$w\ /cleanup-image /restorehealth /scratchdir:`"$scratch`"" $true
            }
        }
        default { throw "unknown plan $id" }
    }
    $p.Before = @($before); $p.Steps = @($steps); $p.Backup = $bk
    [pscustomobject]$p
}

# ---------------------------------------------------------------- the treasure hunt (pure): from what the user sees to where to look
function Get-Symptoms {
    @(
        [pscustomobject]@{ Id = 'message'; Text = (L 'A black screen with a message: "No boot device", "BOOTMGR is missing", "Boot configuration data", an error 0xc00000...' 'Uno schermo nero con una scritta: «No boot device», «BOOTMGR is missing», «Boot configuration data», un errore 0xc00000...') }
        [pscustomobject]@{ Id = 'loop'; Text = (L 'It says "Preparing automatic repair", tries, and comes back to the same point' 'Dice «Preparazione ripristino automatico», ci prova, e torna sempre lì') }
        [pscustomobject]@{ Id = 'blue'; Text = (L 'A blue screen with an error, then it restarts' 'Uno schermo blu con un errore, poi si riavvia') }
        [pscustomobject]@{ Id = 'wheel'; Text = (L 'The Windows logo with the circle that turns for ever, or a black screen after the logo' 'Il logo di Windows con il cerchio che gira all''infinito, o schermo nero dopo il logo') }
        [pscustomobject]@{ Id = 'bitlocker'; Text = (L 'It asks for the BitLocker recovery key' 'Chiede la chiave di ripristino di BitLocker') }
        [pscustomobject]@{ Id = 'unknown'; Text = (L 'Something else, or I do not know: check everything' 'Altro, o non lo so: controlla tutto') }
    )
}
# The same repairs, in the order that fits what the user saw, and a few words on where the cause usually is.
function Get-Route($symptom, $findings, $planIds, $c) {
    $boot = @('esp-create', 'esp-format', 'uefi-rebuild', 'bios-rebuild')
    $bootBad = [bool]($findings | Where-Object { $_.Level -eq 'bad' -and $_.Id -match '^(ESP_|BCD_|NO_ACTIVE|BIOS_NO_BOOTMGR)' })
    $first = @(); $advice = ''
    switch ($symptom) {
        'message' {
            $advice = if ($bootBad) { L 'That message comes from before Windows: the PC did not find what to start. The diagnosis agrees: the problem is in the boot files, marked in red.' 'Quella scritta viene da prima di Windows: il PC non ha trovato da cosa partire. La diagnosi è d''accordo: il guasto è nei file di avvio, segnato in rosso.' }
                      else { L 'That message comes from before Windows, but the boot files look in place. Look first in the firmware (BIOS setup): is this disk seen, and is it first in the boot order? If it is, writing the boot files again is the next thing to try.' 'Quella scritta viene da prima di Windows, ma i file di avvio sembrano al loro posto. Guarda prima nel firmware (setup del BIOS): il disco si vede, ed è il primo nell''ordine di avvio? Se sì, riscrivere i file di avvio è la prossima cosa da provare.' }
        }
        'loop' {
            $first = @('revert-pending', 'chkdsk', 'sfc', 'dism')
            $advice = L 'The boot manager works: it is Windows that starts and falls. The usual causes: an update left half done, a filesystem with errors, damaged system files. Start from the first repair proposed.' 'Il boot manager funziona: è Windows che parte e cade. Le cause solite: un aggiornamento rimasto a metà, un filesystem con errori, file di sistema rovinati. Comincia dalla prima riparazione proposta.'
        }
        'blue' {
            $first = @('revert-pending', 'sfc', 'dism', 'chkdsk')
            $advice = L 'A blue screen means Windows started and then stopped: the boot files are not the cause. Read the error first (Windows diagnosis > BlueScreenView): if it names a driver, that is the culprit. Then the repairs below, in order.' 'Uno schermo blu vuol dire che Windows è partito e poi si è fermato: i file di avvio non c''entrano. Leggi prima l''errore (Diagnosi di Windows > BlueScreenView): se nomina un driver, il colpevole è quello. Poi le riparazioni qui sotto, in ordine.'
        }
        'wheel' {
            $first = @('chkdsk', 'revert-pending', 'sfc', 'dism')
            $advice = L 'Windows starts and never arrives. Often it is the disk: look at its health first (Disks > SMART). If the disk is failing, save the data and stop: repairs make it worse. If it is healthy, the repairs below, in order.' 'Windows parte e non arriva mai. Spesso è il disco: guarda prima la sua salute (Dischi > SMART). Se il disco sta cedendo, salva i dati e fermati: le riparazioni peggiorano. Se è sano, le riparazioni qui sotto, in ordine.'
        }
        'bitlocker' {
            $advice = L 'Nothing is broken: the disk is encrypted and wants its key, 48 digits. It is in the Microsoft account of whoever set up the PC (account.microsoft.com/devices/recoverykey), or printed, or on a stick. It asks for it after a firmware update or a change to the boot files: for this reason, on an encrypted disk, do not write the boot files again without the key in hand.' 'Non c''è niente di rotto: il disco è cifrato e vuole la sua chiave, 48 cifre. Sta nell''account Microsoft di chi ha configurato il PC (account.microsoft.com/devices/recoverykey), o stampata, o su una chiavetta. La chiede dopo un aggiornamento del firmware o una modifica ai file di avvio: per questo, su un disco cifrato, non riscrivere i file di avvio senza la chiave in mano.'
        }
        default { $advice = L 'Everything was checked. What is in red is where to start from; with nothing in red, the repairs are in the order in which they are usually worth trying.' 'Ho controllato tutto. Quello che è in rosso è da dove cominciare; senza niente in rosso, le riparazioni sono nell''ordine in cui di solito conviene provarle.' }
    }
    # A fault that was found comes before a guess: what the diagnosis put first stays first.
    $ids = New-Object Collections.ArrayList
    if ($bootBad -or -not $first) { foreach ($x in $planIds) { if ($boot -contains $x -and $bootBad) { [void]$ids.Add($x) } } }
    foreach ($x in $first) { if ($planIds -contains $x -and $ids -notcontains $x) { [void]$ids.Add($x) } }
    foreach ($x in $planIds) { if ($ids -notcontains $x) { [void]$ids.Add($x) } }
    [pscustomobject]@{ Advice = $advice; PlanIds = @($ids) }
}

if ($env:MANZOLO_PE_TEST) { return }

# ---------------------------------------------------------------- reading the PC (changes nothing on the disks)
$script:Given = @{}
$Guid = @{ '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}' = 'ESP'; '{e3c9e316-0b5c-4db8-817d-f92df00215ae}' = 'MSR'
           '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}' = 'Recovery'; '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}' = 'Data'
           # Linux: filesystem, root (x86-64), home, swap, LVM, LUKS. Windows cannot read them: that is not damage.
           '{0fc63daf-8483-4772-8e79-3d69d8477de4}' = 'Linux'; '{4f68bce3-e8cd-4db1-96e7-fbcaf984b709}' = 'Linux'
           '{933ac7e1-2eb4-4f13-b844-0e14e2aef915}' = 'Linux'; '{0657fd6d-a4ab-43c4-84e5-0933c84b4f4f}' = 'Linux'
           '{e6d6d379-f507-44c2-a23c-238f2a3df928}' = 'Linux'; '{ca7d7ccb-63ed-4c53-861c-1742536059cc}' = 'Linux' }
# The output of a command, as it comes. Progress lines (chkdsk, DISM) are redrawn on one line and kept out of the report.
function Show-Native {
    process {
        $line = "$_".Replace("`0", '')   # sfc writes UTF-16 when its output is not a console
        if ($line -match 'ETA:|^\s*\[[= ]*\d+[.,]\d%') { Write-Host ("`r    " + $line.Trim().PadRight(110)) -NoNewline; $script:Progress = $true; return }
        if ($script:Progress) { Write-Host ''; $script:Progress = $false }
        if ($line.Trim() -or -not $script:Blank) { Say "    $line" }
        $script:Blank = -not $line.Trim()
    }
}
function Invoke-DiskPart($lines) {
    $file = Join-Path $env:TEMP 'manzolo-diskpart.txt'
    $lines | Set-Content $file -Encoding Ascii
    cmd.exe /c "diskpart /s `"$file`"" | Show-Native
    $LASTEXITCODE
}
function Get-FreeLetter {
    $used = @(Get-CimInstance Win32_LogicalDisk | ForEach-Object { $_.DeviceID })
    foreach ($x in 'S', 'T', 'U', 'V', 'W', 'R', 'Q', 'P', 'O', 'N') { if ($used -notcontains "${x}:") { return "${x}:" } }
}
function Get-Parts {
    $enc = @{}
    try {
        Get-CimInstance -Namespace root\cimv2\Security\MicrosoftVolumeEncryption -ClassName Win32_EncryptableVolume -ErrorAction Stop |
            ForEach-Object { if ($_.DriveLetter) { $enc[$_.DriveLetter] = $_ } }
    } catch { }
    # Letters and filesystems come from Win32_Volume, matched by the volume path: the Storage cmdlets do not see
    # a letter that diskpart has just given to an EFI partition, and find no volume at all for some USB sticks.
    $vols = @{}
    foreach ($v in @(Get-CimInstance Win32_Volume)) { $vols["$($v.DeviceID)".ToLower()] = $v }
    foreach ($p in @(Get-Partition | Sort-Object DiskNumber, PartitionNumber)) {
        $vol = $null
        foreach ($ap in @($p.AccessPaths)) { if ("$ap" -like '\\?\Volume*' -and $vols.ContainsKey("$ap".ToLower())) { $vol = $vols["$ap".ToLower()] } }
        $letter = if ($vol -and $vol.DriveLetter) { "$($vol.DriveLetter)".ToUpper() } elseif ([int][char]$p.DriveLetter) { "$($p.DriveLetter):" } else { "$($script:Given["$($p.DiskNumber)/$($p.PartitionNumber)"])" }
        $role = if ($p.GptType) { $Guid["$($p.GptType)".ToLower()] } elseif ($p.MbrType -eq 0x27) { 'Recovery' } elseif ($p.MbrType -eq 0xEF) { 'ESP' } else { 'Data' }
        if (-not $role) { $role = 'Other' }
        $fs = if ($vol -and $vol.FileSystem) { "$($vol.FileSystem)" } else { '' }
        $e = if ($letter) { $enc[$letter] } else { $null }
        [pscustomobject]@{
            Disk = $p.DiskNumber; Part = $p.PartitionNumber; Size = [long]$p.Size; Role = $role; Active = [bool]$p.IsActive
            Letter = $letter; FS = $fs; Label = $(if ($vol) { "$($vol.Label)" } else { '' })
            Free = $(if ($vol -and $vol.FreeSpace) { [long]$vol.FreeSpace } else { [long]0 })
            Dirty = [bool]($vol -and $vol.DirtyBitSet)
            Encrypted = [bool]($e -and ($e.ProtectionStatus -ne 0 -or $e.ConversionStatus -ne 0))
            Locked = [bool]($e -and $e.ProtectionStatus -eq 2 -and -not $fs)
        }
    }
}
# The partitions a PC starts from have no letter: give them one, for this session only (it is not written on the disk).
# The same for a large NTFS data partition that WinPE left without a letter: it may be the Windows we are looking for
# (seen on a PC with five disks, 2026-12-30: Windows was there and nothing found it).
function Mount-SystemParts($parts) {
    $done = $false
    foreach ($p in $parts) {
        $system = $p.Role -eq 'ESP' -or $p.Active
        $maybeWindows = $p.Role -eq 'Data' -and $p.FS -eq 'NTFS' -and $p.Size -ge 16GB
        if (-not ($system -or $maybeWindows) -or $p.Letter -or -not $p.FS) { continue }
        $l = Get-FreeLetter; if (-not $l) { continue }
        $file = Join-Path $env:TEMP 'manzolo-diskpart.txt'
        @("select disk $($p.Disk)", "select partition $($p.Part)", "assign letter=$($l.TrimEnd(':'))") | Set-Content $file -Encoding Ascii
        cmd.exe /c "diskpart /s `"$file`"" | Out-Null
        if ($LASTEXITCODE -eq 0) { $script:Given["$($p.Disk)/$($p.Part)"] = $l }
        $done = $true
    }
    $done
}
function Get-Windows($parts) {
    foreach ($p in $parts) {
        if (-not $p.Letter -or $p.Letter -eq 'X:') { continue }
        $r = "$($p.Letter)\Windows"
        if (-not (Test-Path "$r\System32\config") -or -not (Test-Path "$r\System32\ntoskrnl.exe")) { continue }
        $build = 0; $name = 'Windows'
        try {
            $v = [Diagnostics.FileVersionInfo]::GetVersionInfo("$r\System32\ntoskrnl.exe")
            $build = $v.FileBuildPart
            $name = if ($v.FileMajorPart -lt 10) { "Windows $($v.FileMajorPart).$($v.FileMinorPart)" } elseif ($build -ge 22000) { 'Windows 11' } else { 'Windows 10' }
        } catch { }
        $hive = Get-Item "$r\System32\config\SYSTEM" -Force -ErrorAction SilentlyContinue
        $locale = ''
        if ($it -and (Test-Path "$r\Boot\EFI\it-IT")) { $locale = 'it-it' }
        [pscustomobject]@{
            Letter = $p.Letter; Disk = $p.Disk; Part = $p.Part; Name = $name; Build = $build; Locale = $locale
            WinloadEfi = Test-Path "$r\System32\winload.efi"; WinloadExe = Test-Path "$r\System32\winload.exe"
            BootSrc = (Test-Path "$r\Boot\EFI\bootmgfw.efi") -or (Test-Path "$r\Boot\PCAT\bootmgr")
            SystemHive = [bool]($hive -and $hive.Length -gt 1MB)
            Pending = Test-Path "$r\WinSxS\pending.xml"
            Repaired = Test-Path "$r\System32\LogFiles\Srt\SrtTrail.txt"
            Dirty = $p.Dirty; Free = $p.Free; Encrypted = $p.Encrypted
        }
    }
}
# Windows installation files on any other drive (a Windows stick, a mounted ISO): what DISM can repair from.
function Get-InstallSource($skip) {
    foreach ($d in @(Get-CimInstance Win32_LogicalDisk | ForEach-Object DeviceID)) {
        if ($d -eq $skip -or $d -eq 'X:') { continue }
        if (Test-Path "$d\sources\install.wim") { return "wim:$d\sources\install.wim:1" }
        if (Test-Path "$d\sources\install.esd") { return "esd:$d\sources\install.esd:1" }
    }
    ''
}
function Get-SysState($p, $style) {
    $s = [ordered]@{ Letter = $p.Letter; Part = $p.Part; Size = $p.Size; Free = $p.Free; Readable = [bool]($p.Letter -and $p.FS -like 'FAT*')
                     HasEfi = $false; Bootmgfw = $false; BootX64 = $false; Bootmgr = $false; Bcd = $false; BcdReadable = $false; OsDevices = @(); OtherLoaders = @() }
    if ($style -ne 'GPT') { $s.Readable = [bool]($p.Letter -and $p.FS) }
    if ($s.Readable) {
        $l = $p.Letter
        $store = if ($style -eq 'GPT') { "$l\EFI\Microsoft\Boot\BCD" } else { "$l\Boot\BCD" }
        $s.HasEfi = Test-Path "$l\EFI"
        $s.Bootmgfw = Test-Path "$l\EFI\Microsoft\Boot\bootmgfw.efi"
        $s.BootX64 = Test-Path "$l\EFI\Boot\bootx64.efi"
        $s.Bootmgr = [bool](Get-Item "$l\bootmgr" -Force -ErrorAction SilentlyContinue)
        $s.Bcd = [bool](Get-Item $store -Force -ErrorAction SilentlyContinue)
        if ($s.Bcd) {
            $out = @(cmd.exe /c "bcdedit /store `"$store`" /enum osloader 2>&1")
            $s.BcdReadable = ($LASTEXITCODE -eq 0)
            $s.OsDevices = @($out | Where-Object { $_ -match '^osdevice\s+(\S.*)$' } | ForEach-Object { ($_ -replace '^osdevice\s+', '').Trim() })
        }
        if ($style -eq 'GPT') { $s.OtherLoaders = @(Get-ChildItem "$l\EFI" -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin @('Microsoft', 'Boot') } | ForEach-Object Name) }
    }
    [pscustomobject]$s
}

function Show-Disks($disks, $parts, $wins) {
    $roles = @{ ESP = (L 'EFI system' 'sistema EFI'); MSR = (L 'MSR (reserved)' 'MSR (riservata)'); Recovery = (L 'recovery' 'ripristino'); Data = (L 'data' 'dati'); Linux = 'Linux'; Other = (L 'other' 'altro') }
    foreach ($d in $disks) {
        Say ((L 'Disk {0}  {1}  {2}  {3}' 'Disco {0}  {1}  {2}  {3}') -f $d.Number, $d.FriendlyName, (Size $d.Size), $(if ($d.PartitionStyle -eq 'GPT') { L 'GPT: starts in UEFI mode' 'GPT: parte in UEFI' } elseif ($d.PartitionStyle -eq 'MBR') { L 'MBR: starts in BIOS (legacy) mode' 'MBR: parte in BIOS (legacy)' } else { "$($d.PartitionStyle)" })) Cyan
        foreach ($p in @($parts | Where-Object { $_.Disk -eq $d.Number })) {
            $what = $roles[$p.Role]
            if ($p.Active) { $what += L ', active' ', attiva' }
            if ($p.Locked) { $what += L ', BitLocker: LOCKED' ', BitLocker: BLOCCATA' } elseif ($p.Encrypted) { $what += ', BitLocker' }
            $win = $wins | Where-Object { $_.Letter -eq $p.Letter -and $p.Letter }
            if ($win) { $what = "$($win.Name) (build $($win.Build))" + $(if ($p.Encrypted) { ', BitLocker' }) + $(if ($p.Active) { L ', active' ', attiva' }) }
            $fs = if ($p.FS) { $p.FS } elseif ($p.Role -eq 'MSR' -or $p.Role -eq 'Linux') { '-' } else { L 'unreadable' 'illeggibile' }
            Say ('   {0,2}  {1,-3} {2,-11} {3,9}   {4}' -f $p.Part, $p.Letter, $fs, (Size $p.Size), $what) $(if ($win) { 'Green' })
        }
    }
}

function Show-Plan($plan, $index) {
    $risk = @{ low = (L 'low: it replaces system files with their good copies' 'basso: sostituisce file di sistema con le loro copie buone')
               medium = (L 'MEDIUM: it changes things Windows needs to start' 'MEDIO: cambia cose che servono a Windows per partire')
               high = (L 'HIGH: it erases or creates partitions. A wrong number destroys data' 'ALTO: cancella o crea partizioni. Un numero sbagliato distrugge dati') }
    Say ''
    Say ("$index. $($plan.Title)") Cyan
    Say ("   $($plan.Why)")
    Say ((L '   Risk: ' '   Rischio: ') + $risk[$plan.Risk]) $(if ($plan.Risk -eq 'high') { 'Red' } elseif ($plan.Risk -eq 'medium') { 'Yellow' })
}
function Show-Steps($plan) {
    Say ''
    Say (L 'Check BEFORE starting:' 'Da verificare PRIMA di cominciare:') Yellow
    foreach ($b in $plan.Before) { Say "   [ ] $b" }
    Say ''
    Say (L 'The commands, in order:' 'I comandi, in ordine:') Cyan
    $i = 0
    foreach ($st in $plan.Steps) {
        $i++
        Say ''
        Say ("   $i. $($st.What)")
        if ($st.DiskPart) { Say '      > diskpart' $(if ($st.Danger) { 'Red' } else { 'White' }); foreach ($x in $st.DiskPart) { Say "          $x" $(if ($st.Danger) { 'Red' } else { 'White' }) } }
        else { Say "      > $($st.Cmd)" $(if ($st.Danger) { 'Red' } else { 'White' }) }
    }
    Say ''
    Say (L 'In red: the commands that change the disk. The others only read or copy.' 'In rosso: i comandi che cambiano il disco. Gli altri leggono o copiano soltanto.')
}
function Invoke-Plan($plan) {
    $yes = L 'YES' 'SI'
    $i = 0
    foreach ($st in $plan.Steps) {
        $i++
        Say ''
        Say (((L 'Step {0} of {1}: ' 'Passo {0} di {1}: ') -f $i, $plan.Steps.Count) + $st.What) Cyan
        if ($st.DiskPart) { Say '   > diskpart'; foreach ($x in $st.DiskPart) { Say "       $x" } } else { Say "   > $($st.Cmd)" }
        if ($st.Danger) {
            Say (L '   This command CHANGES the disk.' '   Questo comando CAMBIA il disco.') Red
            $a = (Read-Answer ((L '   Type {0} to run it, Enter to stop here: ' '   Scrivi {0} per eseguirlo, Invio per fermarti qui: ') -f $yes)).Trim().ToUpper()
            if ($a -ne $yes) { Say (L '   Stopped: this step and the following ones were not run.' '   Fermato: questo passo e i seguenti non sono stati eseguiti.') Yellow; return $false }
        } else {
            $a = Ask (L '   Run it? (Y yes / N skip it / Enter stop here) ' '   Lo eseguo? (S sì / N saltalo / Invio fermati qui) ') @('Y', 'S', 'N')
            if ($a -eq '') { Say (L '   Stopped: this step and the following ones were not run.' '   Fermato: questo passo e i seguenti non sono stati eseguiti.') Yellow; return $false }
            if ($a -eq 'N') { continue }
        }
        if ($st.DiskPart) { $rc = Invoke-DiskPart $st.DiskPart }
        else { cmd.exe /c "$($st.Cmd) 2>&1" | Show-Native; $rc = $LASTEXITCODE }
        if ($script:Progress) { Write-Host ''; $script:Progress = $false }
        if ($rc -gt $st.Ok) {
            Say ((L '   The command ended with an error (code {0}): stopped here. Nothing else was run.' '   Il comando è finito con un errore (codice {0}): mi fermo qui. Non ho eseguito altro.') -f $rc) Red
            if (Test-Path $plan.Backup) { Say ((L '   The copies of before are in {0}' '   Le copie di prima sono in {0}') -f $plan.Backup) Yellow }
            return $false
        }
        Say (L '   Done.' '   Fatto.') Green
    }
    $true
}

# Everything that is read, in one go. It changes nothing on the disks (letters for the session only).
function Get-Firmware { $fw = 'BIOS'; try { if ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control').PEFirmwareType -eq 2) { $fw = 'UEFI' } } catch { }; $fw }
function Read-Pc {
    $disks = @(Get-Disk | Sort-Object Number); $parts = @(); $wins = @()
    if ($disks) {
        $parts = @(Get-Parts)
        if (Mount-SystemParts $parts) { $parts = @(Get-Parts) }
        $wins = @(Get-Windows $parts)
    }
    [pscustomobject]@{ Disks = $disks; Parts = $parts; Wins = $wins }
}
# The partitions the disk of this Windows can start from: the EFI system ones (GPT) or the active ones (MBR).
function Get-SysParts($pc, $win) {
    $style = "$(($pc.Disks | Where-Object { $_.Number -eq $win.Disk }).PartitionStyle)"
    @($pc.Parts | Where-Object { $_.Disk -eq $win.Disk -and $(if ($style -eq 'GPT') { $_.Role -eq 'ESP' } else { $_.Active }) })
}
function New-Context($pc, $win, $sysPart, $fw) {
    $disk = $pc.Disks | Where-Object { $_.Number -eq $win.Disk }
    $style = "$($disk.PartitionStyle)"
    [pscustomobject]@{
        Firmware = $fw; Win = $win; SysCount = @(Get-SysParts $pc $win).Count; NewLetter = (Get-FreeLetter)
        Disk = [pscustomobject]@{ Number = $disk.Number; Style = $style; LargestFree = [long]$disk.LargestFreeExtent }
        Sys = $(if ($sysPart) { Get-SysState $sysPart $style } else { $null })
        HasMsr = [bool]($pc.Parts | Where-Object { $_.Disk -eq $win.Disk -and $_.Role -eq 'MSR' })
        Bootsect = Test-Path "$env:SystemRoot\System32\bootsect.exe"
        Source = (Get-InstallSource $win.Letter)
    }
}

# boot-repair-gui.ps1 loads everything above and has its own window instead of what follows.
if ($env:MANZOLO_PE_LIB) { return }

# ---------------------------------------------------------------- the conversation
$Host.UI.RawUI.WindowTitle = 'Manzolo PE'
# The diagnosis and the repairs are longer than the window: keep them, to scroll back.
try { $b = $Host.UI.RawUI.BufferSize; $b.Height = 3000; $Host.UI.RawUI.BufferSize = $b } catch { }
$fw = Get-Firmware
$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
while ($true) {
    Clear-Host
    Say (L 'WINDOWS DOES NOT START: DIAGNOSIS AND GUIDED REPAIR' 'WINDOWS NON PARTE: DIAGNOSI E RIPARAZIONE GUIDATA') Cyan
    Say (L 'Looking at the disks changes nothing. A repair is run only if you ask, one command at a time.' 'Guardare i dischi non cambia niente. Una riparazione parte solo se la chiedi, un comando alla volta.')
    Say (L 'Repairing the boot is dangerous: a wrong command can make things worse. Save the data first (Win+S).' 'Riparare l''avvio è pericoloso: un comando sbagliato può peggiorare le cose. Prima salva i dati (Win+S).') Yellow
    Say ''
    Write-Host (L 'Reading the disks...' 'Leggo i dischi...') -ForegroundColor DarkGray
    $pc = Read-Pc; $disks = $pc.Disks; $parts = $pc.Parts; $wins = $pc.Wins
    if (-not $disks) { Stop-Here (L 'No disks found: the disk controller may need a driver, or the disk is dead.' 'Nessun disco visto: il controller potrebbe volere un driver, o il disco è morto.') 2 }
    Say ((L 'This stick was started in {0} mode.' 'Questa chiavetta è partita in modalità {0}.') -f $fw)
    Say ''
    Show-Disks $disks $parts $wins
    Say ''
    $locked = @($parts | Where-Object Locked)
    if ($locked) { Say (L 'A partition is locked by BitLocker: until it is unlocked its Windows cannot be seen. In a prompt: manage-bde -unlock X: -RecoveryPassword <the 48 digits>, then open this again.' 'Una partizione è bloccata da BitLocker: finché non si sblocca il suo Windows non si vede. In un prompt: manage-bde -unlock X: -RecoveryPassword <le 48 cifre>, poi riapri questo strumento.') Yellow; Say '' }
    if (-not $wins) { Stop-Here (L 'No Windows found on these disks. If a partition is missing from the list, TestDisk (Disks menu) can look for it.' 'Nessun Windows trovato su questi dischi. Se nell''elenco manca una partizione, TestDisk (menu Dischi) può cercarla.') 2 }
    $win = $wins[0]
    if ($wins.Count -gt 1) {
        $l = Ask ((L 'More than one Windows ({0}). Which one does not start? (letter, Enter to close) ' 'Più di un Windows ({0}). Quale non parte? (lettera, Invio per chiudere) ') -f (@($wins | ForEach-Object Letter) -join ' ')) @($wins | ForEach-Object { $_.Letter.TrimEnd(':') })
        if (-not $l) { Save-Report; exit 0 }
        $win = $wins | Where-Object { $_.Letter -eq "${l}:" }
    }
    $sysParts = @(Get-SysParts $pc $win)
    $sysPart = $null
    if ($sysParts.Count -eq 1) { $sysPart = $sysParts[0] }
    elseif ($sysParts.Count -gt 1) {
        $n = Ask ((L 'Disk {0} has more than one EFI system partition ({1}). Which one does the PC start from? (number, Enter to close) ' 'Il disco {0} ha più partizioni di sistema EFI ({1}). Da quale parte il PC? (numero, Invio per chiudere) ') -f $win.Disk, (@($sysParts | ForEach-Object Part) -join ', ')) @($sysParts | ForEach-Object { "$($_.Part)" })
        if (-not $n) { Save-Report; exit 0 }
        $sysPart = $sysParts | Where-Object { "$($_.Part)" -eq $n }
    }
    $c = New-Context $pc $win $sysPart $fw
    $findings = @(Get-Findings $c)
    Say ((L 'DIAGNOSIS of {0} on {1} (disk {2}, partition {3})' 'DIAGNOSI di {0} su {1} (disco {2}, partizione {3})') -f $win.Name, $win.Letter, $win.Disk, $win.Part) Cyan
    $bad = @($findings | Where-Object { $_.Level -eq 'bad' })
    foreach ($x in $findings) {
        $mark = @{ bad = (L 'PROBLEM' 'GUASTO  '); warn = (L 'WARNING' 'ATTENTO '); info = (L 'NOTE   ' 'NOTA    ') }[$x.Level]
        $color = @{ bad = 'Red'; warn = 'Yellow'; info = 'Gray' }[$x.Level]
        Say "  $mark  $($x.Text)" $color
    }
    if (-not $bad) {
        Say (L '  Everything the boot needs is in its place: boot manager, boot configuration, Windows loader.' '  Tutto quello che serve all''avvio è al suo posto: boot manager, configurazione di avvio, loader di Windows.') Green
        Say (L '  If Windows still does not start, the cause is further on: a driver, an update, the system files, the disk. See the blue screens (Windows diagnosis > BlueScreenView) and the health of the disk (Disks > SMART).' '  Se Windows non parte lo stesso, la causa è più avanti: un driver, un aggiornamento, i file di sistema, il disco. Guarda le schermate blu (Diagnosi di Windows > BlueScreenView) e la salute del disco (Dischi > SMART).')
    }
    if ($win.Repaired) { Say ((L '  Windows already tried to repair itself: its notes are in {0}' '  Windows ha già provato a ripararsi da solo: i suoi appunti sono in {0}') -f "$($win.Letter)\Windows\System32\LogFiles\Srt\SrtTrail.txt") Gray }
    $ids = @(Get-PlanIds $findings $c)
    if (-not $ids) { Stop-Here (L 'Nothing to propose from here: TestDisk (Disks menu) can look for lost partitions.' 'Niente da proporre da qui: TestDisk (menu Dischi) può cercare le partizioni perse.') 2 }
    $plans = @($ids | ForEach-Object { Get-Plan $_ $c $stamp })
    Say ''
    Say $(if ($bad) { L 'WHAT CAN BE DONE (the first is where to start from)' 'COSA SI PUÒ FARE (il primo è da dove cominciare)' } else { L 'WHAT CAN BE TRIED' 'COSA SI PUÒ PROVARE' }) Cyan
    for ($i = 0; $i -lt $plans.Count; $i++) { Show-Plan $plans[$i] ($i + 1) }
    Say ''
    Save-Report
    $a = Ask (L 'Number of a repair to see its commands (Enter to close): ' 'Numero di una riparazione per vederne i comandi (Invio per chiudere): ') @(1..$plans.Count | ForEach-Object { "$_" })
    if (-not $a) { Save-Report; exit 0 }
    $plan = $plans[[int]$a - 1]
    Say ''
    Say $plan.Title Cyan
    Say $plan.Why
    Show-Steps $plan
    Say ''
    $a = Ask (L 'R  run them one at a time, asking before each    F  write them to a text file    Enter  back: ' 'E  eseguili uno alla volta, chiedendo prima di ognuno    F  scrivili in un file di testo    Invio  indietro: ') @('R', 'E', 'F')
    if ($a -eq 'F') {
        $file = "$($win.Letter)\ManzoloPE-boot-repair-$stamp.txt"
        $script:Log | Set-Content $file -Encoding UTF8
        Say ((L 'Written to {0}: diagnosis and commands, to read or to run by hand in a prompt.' 'Scritto in {0}: diagnosi e comandi, da leggere o da lanciare a mano in un prompt.') -f $file) Green
    } elseif ($a) {
        $ok = Invoke-Plan $plan
        Say ''
        if ($ok) { Say (L 'All the steps are done. The diagnosis is run again now: it must come out clean. Then restart the PC without the stick.' 'Tutti i passi sono fatti. Ora rifaccio la diagnosi: deve uscire pulita. Poi riavvia il PC senza la chiavetta.') Green }
    }
    Save-Report
    $again = (Read-Answer (L 'Enter to run the diagnosis again, Q to close: ' 'Invio per rifare la diagnosi, Q per chiudere: ')).Trim().ToUpper()
    if ($again -eq 'Q' -or $script:Eof) { Save-Report; exit 0 }
}
