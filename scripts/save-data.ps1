<#
  Manzolo PE - save the data before repairing.
  Copies the user folders of an installed Windows (or any folder) to another drive, then checks the copy.
  It only ADDS files at the destination: nothing is ever deleted or moved, on either side.
  Copy: robocopy (part of WinPE), one retry per file, junctions skipped (they loop in AppData),
  temporary folders skipped. Log and report in the destination folder.
  Exit: 0 copy verified, 1 some files could not be read (listed in the log), 2 stopped by the user or nothing to do.
  Saved as UTF-8 with BOM: Windows PowerShell 5.1 reads a file without BOM as ANSI.
#>
$ErrorActionPreference = 'Stop'
$Host.UI.RawUI.WindowTitle = 'Manzolo PE'
$langFile = 'X:\ManzoloPE\lang.txt'
$it = (Test-Path $langFile) -and ((Get-Content $langFile -Raw).Trim() -like 'it*')
function L($en, $itx) { if ($it) { $itx } else { $en } }
function Say($m, $color) { if ($color) { Write-Host $m -ForegroundColor $color } else { Write-Host $m } }
function Size($b) { if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } elseif ($b -ge 1MB) { '{0:N0} MB' -f ($b / 1MB) } else { '{0:N0} KB' -f ($b / 1KB) } }
# Read-Host adds ': ' to every prompt ("Which one? : "): ask with our own text instead.
function Read-Answer($prompt) { Write-Host $prompt -NoNewline; [Console]::ReadLine() }
function Stop-Here($m) { if ($m) { Say $m Yellow }; Say ''; Read-Answer (L 'Press Enter to close. ' 'Premi Invio per chiudere. ') | Out-Null; exit 2 }

# Folders not worth saving: caches and temporary files (by name, anywhere in the tree).
$Skip = @('Temp', 'INetCache', 'Temporary Internet Files', 'Cache', 'Code Cache', 'GPUCache', 'CrashDumps', 'WindowsApps', '$Recycle.Bin', 'System Volume Information')
$NotUsers = @('Public', 'Default', 'Default User', 'All Users', 'defaultuser0', 'WDAGUtilityAccount')

# Files and bytes under a folder: what robocopy will look at, with the same exclusions; unreadable folders counted.
function Measure-Tree($root) {
    $r = [pscustomobject]@{ Files = 0; Bytes = [long]0; Unreadable = 0 }
    $stack = New-Object Collections.Stack; $stack.Push($root)
    while ($stack.Count) {
        $d = $stack.Pop()
        try {
            $di = New-Object IO.DirectoryInfo $d
            foreach ($f in $di.GetFiles()) { $r.Files++; $r.Bytes += $f.Length }
            foreach ($s in $di.GetDirectories()) {
                if ($Skip -contains $s.Name) { continue }
                if ($s.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }   # junctions: robocopy /XJ skips them too
                $stack.Push($s.FullName)
            }
        } catch { $r.Unreadable++ }
    }
    $r
}

function Get-Volumes {
    Get-CimInstance Win32_LogicalDisk | Where-Object { $_.DeviceID -ne 'X:' -and $_.Size } | ForEach-Object {
        $root = "$($_.DeviceID)\"
        [pscustomobject]@{
            Letter = $_.DeviceID; Label = $(if ($_.VolumeName) { $_.VolumeName } else { '-' })
            Size = [long]$_.Size; Free = [long]$_.FreeSpace; ReadOnly = ($_.DriveType -eq 5)
            Windows = Test-Path "${root}Windows\System32\config\SOFTWARE"
            Users = Test-Path "${root}Users"
        }
    }
}

function Ask($prompt, $valid) {
    while ($true) {
        $a = (Read-Answer $prompt).Trim().ToUpper()
        if ($a -eq '') { return '' }
        if ($valid -contains $a) { return $a }
        Say (L "  '$a' is not one of the choices." "  '$a' non è tra le scelte.") Yellow
    }
}

Clear-Host
Say (L 'SAVE THE DATA BEFORE REPAIRING' 'SALVA I DATI PRIMA DI RIPARARE') Cyan
Say (L 'Copies files to another drive. Nothing is deleted or moved, on either side.' 'Copia i file su un altro disco. Non cancella e non sposta niente, da nessuna parte.')
Say ''

# 1. The drives.
$vols = @(Get-Volumes)
if (-not $vols) { Stop-Here (L 'No drives found: the disk controller may need a driver.' 'Nessun disco visto: il controller del disco potrebbe volere un driver.') }
Say (L 'Drives:' 'Dischi:')
foreach ($v in $vols) {
    $tags = @()
    if ($v.Windows) { $tags += 'Windows' }
    if ($v.ReadOnly) { $tags += (L 'read only' 'sola lettura') }
    Say ('  {0}  {1,-20} {2,9}  {3} {4,9}   {5}' -f $v.Letter, $v.Label, (Size $v.Size), (L 'free' 'liberi'), (Size $v.Free), ($tags -join ', '))
}
Say ''
$bitlocker = Get-CimInstance Win32_LogicalDisk | Where-Object { $_.DeviceID -ne 'X:' -and -not $_.Size -and $_.DriveType -eq 3 }
if ($bitlocker) { Say (L '  A drive with no size can be a locked BitLocker drive: unlock it first (Windows diagnosis > BitLocker status).' '  Un disco senza dimensione può essere un disco BitLocker bloccato: sbloccalo prima (Diagnosi di Windows > Stato di BitLocker).') Yellow; Say '' }

# 2. What to save.
$win = @($vols | Where-Object { $_.Windows -and $_.Users })
$sources = @()
if ($win.Count -ge 1) {
    $wv = $win[0]
    if ($win.Count -gt 1) {
        $l = Ask (L "Windows is on more than one drive ($(@($win | ForEach-Object Letter) -join ' ')). Which one? " "Windows è su più dischi ($(@($win | ForEach-Object Letter) -join ' ')). Quale? ") @($win | ForEach-Object { $_.Letter.TrimEnd(':') })
        if (-not $l) { Stop-Here }
        $wv = $win | Where-Object { $_.Letter -eq "${l}:" }
    }
    $profiles = @(Get-ChildItem "$($wv.Letter)\Users" -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { $NotUsers -notcontains $_.Name -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) })
    Say (L "Users of the Windows on $($wv.Letter) (counting the files, a moment...):" "Utenti del Windows su $($wv.Letter) (conto i file, un momento...):")
    $i = 0; $menu = @{}
    foreach ($p in $profiles) {
        $i++; $m = Measure-Tree $p.FullName; $menu["$i"] = [pscustomobject]@{ Path = $p.FullName; Name = $p.Name; M = $m }
        Say ('  {0}  {1,-24} {2,6} {3}  {4,9}' -f $i, $p.Name, $m.Files, (L 'files' 'file'), (Size $m.Bytes))
    }
    Say (L '  A  all of them' '  A  tutti')
    Say (L '  P  another folder (type its path)' '  P  un''altra cartella (scrivi il percorso)')
    $choice = Ask (L 'What do you want to save? ' 'Cosa vuoi salvare? ') (@($menu.Keys) + 'A', 'P')
    if (-not $choice) { Stop-Here }
    if ($choice -eq 'A') { $sources = @($menu.Values | Sort-Object Name) }
    elseif ($choice -ne 'P') { $sources = @($menu[$choice]) }
}
if (-not $sources) {
    if ($win.Count -eq 0) { Say (L 'No Windows with a Users folder found: type the folder to save.' 'Nessun Windows con la cartella Users: scrivi la cartella da salvare.') }
    $p = (Read-Answer (L 'Folder to save (e.g. D:\Documents): ' 'Cartella da salvare (es. D:\Documenti): ')).Trim().Trim('"')
    if (-not $p) { Stop-Here }
    if (-not (Test-Path $p -PathType Container)) { Stop-Here (L "Not a folder: $p" "Non è una cartella: $p") }
    $p = (Resolve-Path $p).ProviderPath.TrimEnd('\')
    Say (L 'Counting the files...' 'Conto i file...')
    $sources = @([pscustomobject]@{ Path = $p; Name = $(if ((Split-Path $p -Leaf)) { Split-Path $p -Leaf } else { $p.Substring(0, 1) }); M = (Measure-Tree $p) })
}
$need = [long]0; foreach ($s in $sources) { $need += $s.M.Bytes }
$srcLetters = @($sources | ForEach-Object { $_.Path.Substring(0, 2).ToUpper() })

# 3. Where to.
Say ''
$dests = @($vols | Where-Object { $srcLetters -notcontains $_.Letter -and -not $_.ReadOnly })
if (-not $dests) { Stop-Here (L 'No other writable drive: plug in an external disk or a stick, then start again.' 'Nessun altro disco scrivibile: collega un disco esterno o una chiavetta, poi riparti.') }
Say ((L 'To copy: {0} in {1} files. Where to?' 'Da copiare: {0} in {1} file. Dove?') -f (Size $need), (($sources | ForEach-Object { $_.M.Files } | Measure-Object -Sum).Sum))
foreach ($d in $dests) {
    $ok = if ($d.Free -gt $need * 1.05 + 50MB) { L 'enough space' 'spazio sufficiente' } else { L 'NOT ENOUGH SPACE' 'SPAZIO INSUFFICIENTE' }
    Say ('  {0}  {1,-20} {2} {3,9}   {4}' -f $d.Letter.TrimEnd(':'), $d.Label, (L 'free' 'liberi'), (Size $d.Free), $ok)
}
$l = Ask (L 'Destination drive letter: ' 'Lettera del disco di destinazione: ') @($dests | ForEach-Object { $_.Letter.TrimEnd(':') })
if (-not $l) { Stop-Here }
$dv = $dests | Where-Object { $_.Letter -eq "${l}:" }
if ($dv.Free -lt $need * 1.05 + 50MB) {
    Say (L "Not enough space on ${l}: ($(Size $dv.Free) free, $(Size $need) needed). Choose fewer folders or another drive." "Spazio insufficiente su ${l}: ($(Size $dv.Free) liberi, ne servono $(Size $need)). Scegli meno cartelle o un altro disco.") Red
    if ((Ask (L 'Copy anyway until it is full? (Y/N) ' 'Copiare comunque finché c''è posto? (S/N) ') @('Y', 'S', 'N')) -notin @('Y', 'S')) { Stop-Here }
}
$stamp = Get-Date -Format 'yyyy-MM-dd_HHmm'
$destRoot = "${l}:\" + (L 'Saved' 'Salvataggio') + "-$stamp"

# 4. Confirm.
Say ''
Say (L 'Summary:' 'Riepilogo:') Cyan
foreach ($s in $sources) { Say ('  {0}  ->  {1}\{2}' -f $s.Path, $destRoot, $s.Name) }
Say (L '  Nothing is deleted or moved. The log and a report go in the destination folder.' '  Non si cancella e non si sposta niente. Registro e resoconto vanno nella cartella di destinazione.')
if ((Ask (L 'Start the copy? (Y/N) ' 'Avvio la copia? (S/N) ') @('Y', 'S', 'N')) -notin @('Y', 'S')) { Stop-Here (L 'Nothing done.' 'Non ho fatto niente.') }

# 5. Copy.
New-Item -ItemType Directory -Force $destRoot | Out-Null
$log = "$destRoot\robocopy.log"
$worst = 0; $t0 = Get-Date
foreach ($s in $sources) {
    Say ''; Say ((L 'Copying {0}...' 'Copio {0}...') -f $s.Path) Cyan
    $args_ = @($s.Path, "$destRoot\$($s.Name)", '/E', '/COPY:DAT', '/DCOPY:T', '/XJ', '/R:1', '/W:1', '/MT:8', '/NP', '/NDL', '/NFL', '/BYTES', "/UNILOG+:$log", '/TEE', '/XD') + $Skip
    & robocopy.exe @args_ | Select-Object -Last 14 | ForEach-Object { Say $_ }
    if ($LASTEXITCODE -gt $worst) { $worst = $LASTEXITCODE }
}
$secs = [int]((Get-Date) - $t0).TotalSeconds

# 6. Check: what is at the destination against what was at the source.
Say ''; Say (L 'Checking the copy...' 'Controllo la copia...') Cyan
$report = New-Object Collections.Generic.List[string]
$report.Add((L 'Manzolo PE - data saved' 'Manzolo PE - dati salvati') + "  $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
$report.Add('')
$allOk = $true
foreach ($s in $sources) {
    $d = Measure-Tree "$destRoot\$($s.Name)"
    $ok = $d.Files -ge $s.M.Files -and $d.Bytes -ge $s.M.Bytes
    if (-not $ok) { $allOk = $false }
    $line = '{0}: {1} {2} ({3}) -> {4} {2} ({5})  {6}' -f $s.Path, $s.M.Files, (L 'files' 'file'), (Size $s.M.Bytes), $d.Files, (Size $d.Bytes), $(if ($ok) { 'OK' } else { L 'MISSING FILES' 'MANCANO FILE' })
    if ($s.M.Unreadable) { $line += ' - ' + ((L '{0} folders could not be read' '{0} cartelle non leggibili') -f $s.M.Unreadable) }
    $report.Add($line); Say ('  ' + $line) $(if ($ok) { 'Green' } else { 'Yellow' })
}
$errors = @(Select-String -Path $log -Pattern ' ERROR \d+ ' -ErrorAction SilentlyContinue)
$report.Add('')
$report.Add(((L 'robocopy exit code {0} (0-7 = no failure), {1} errors in robocopy.log, {2} s.' 'robocopy uscito con {0} (da 0 a 7 = nessun fallimento), {1} errori in robocopy.log, {2} s.') -f $worst, $errors.Count, $secs))
$report.Add((L 'Skipped on purpose: junctions and the folders ' 'Saltate apposta: le giunzioni e le cartelle ') + ($Skip -join ', ') + '.')
$report | Set-Content "$destRoot\$(L 'REPORT' 'RESOCONTO').txt" -Encoding UTF8
Say ''
if ($worst -lt 8 -and $allOk) {
    Say ((L 'Done: the copy is complete. It is in {0}' 'Fatto: la copia è completa. È in {0}') -f $destRoot) Green
    $rc = 0
} else {
    Say ((L 'Copy finished with problems: {0} files could not be copied (the disk may be failing). Details in {1}' 'Copia finita con problemi: {0} file non copiati (il disco potrebbe essere guasto). Dettagli in {1}') -f $errors.Count, $log) Yellow
    Say (L 'If the disk is failing, do not insist: every read can make it worse. Image it first (Disks > Disk2vhd, or a dedicated tool).' 'Se il disco è guasto non insistere: ogni lettura può peggiorarlo. Prima fanne un''immagine (Dischi > Disk2vhd, o uno strumento apposta).') Yellow
    $rc = 1
}
Say ''
Read-Answer (L 'Press Enter to close. ' 'Premi Invio per chiudere. ') | Out-Null
exit $rc
