<#
  Manzolo PE - Windows does not start, in a window: the same diagnosis and the same repairs of boot-repair.ps1
  (it loads them from there), with buttons instead of a prompt.
  1. What do you see when the PC starts? One button per symptom: it decides where to look first.
  2. The disks as a map, what is wrong, and the repairs in the order that fits.
  3. One repair: what to check first (to tick), then each command with what it does. A command that only
     reads has a button; one that changes the disk is red and wants the whole word typed.
  Keys: the number on a button; Esc goes back; F5 reads the disks again.
  Exit: 0 closed by the user, 3 the window cannot be made (no WinForms): boot-repair.cmd then opens the text version.
  Saved as UTF-8 with BOM: Windows PowerShell 5.1 reads a file without BOM as ANSI.
#>
$ErrorActionPreference = 'Stop'
try { Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing } catch { exit 3 }
$env:MANZOLO_PE_LIB = '1'
. (Join-Path $PSScriptRoot 'boot-repair.ps1')
Remove-Item Env:MANZOLO_PE_LIB
# In the window nothing is written to a console: what is said is kept for the report.
function Say($m, $color) { $script:Log.Add("$m") }

$Ui = @{ Back = [Drawing.Color]::FromArgb(20, 32, 46); Card = [Drawing.Color]::FromArgb(30, 46, 64); Edge = [Drawing.Color]::FromArgb(52, 76, 100)
        Text = [Drawing.Color]::FromArgb(236, 242, 248); Dim = [Drawing.Color]::FromArgb(160, 178, 196); Accent = [Drawing.Color]::FromArgb(111, 227, 193)
        Red = [Drawing.Color]::FromArgb(255, 112, 112); Yellow = [Drawing.Color]::FromArgb(255, 209, 102); Green = [Drawing.Color]::FromArgb(123, 211, 137)
        Esp = [Drawing.Color]::FromArgb(38, 98, 140); Msr = [Drawing.Color]::FromArgb(70, 80, 92); Rec = [Drawing.Color]::FromArgb(96, 72, 132)
        Win = [Drawing.Color]::FromArgb(36, 120, 78); Data = [Drawing.Color]::FromArgb(58, 74, 94); Bad = [Drawing.Color]::FromArgb(140, 44, 44) }
# WinPE has Segoe UI without its regular face (text comes out italic): Tahoma then.
$UiFont = if (Test-Path "$env:SystemRoot\Fonts\segoeui.ttf") { 'Segoe UI' } else { 'Tahoma' }
$MonoFont = if (Test-Path "$env:SystemRoot\Fonts\consola.ttf") { 'Consolas' } else { 'Lucida Console' }
function Font($size, [switch]$Bold, [switch]$Mono) {
    $style = [Drawing.FontStyle]::Regular; if ($Bold) { $style = [Drawing.FontStyle]::Bold }
    New-Object Drawing.Font -ArgumentList $(if ($Mono) { $MonoFont } else { $UiFont }), ([single]$size), $style
}
$script:Stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$script:Fw = Get-Firmware
$script:Yes = L 'YES' 'SI'
$script:Keys = @{}          # key -> button, for the page shown
$script:Proc = $null        # the command that is running, if any

# ---------------------------------------------------------------- pieces of a page
function Width { [Math]::Max(700, $script:Page.ClientSize.Width - 80) }
function Add-Text($text, $size, $color, [switch]$Bold, [switch]$Mono) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text; $l.AutoSize = $true; $l.MaximumSize = New-Object Drawing.Size -ArgumentList (Width), 0
    $l.Font = Font $size -Bold:$Bold -Mono:$Mono; $l.ForeColor = $(if ($color) { $color } else { $Ui.Text })
    $l.Margin = New-Object Windows.Forms.Padding -ArgumentList 4, 3, 4, 3; $l.UseMnemonic = $false
    $script:Page.Controls.Add($l); $l
}
function New-Button($text, $width, $height, $color) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.Width = $width; $b.Height = $height; $b.FlatStyle = 'Flat'; $b.UseMnemonic = $false
    $b.BackColor = $Ui.Card; $b.ForeColor = $(if ($color) { $color } else { $Ui.Text }); $b.Font = Font 10.5
    $b.FlatAppearance.BorderColor = $(if ($color) { $color } else { $Ui.Edge }); $b.TextAlign = 'MiddleLeft'
    $b.Padding = New-Object Windows.Forms.Padding -ArgumentList 10, 0, 6, 0; $b.Margin = New-Object Windows.Forms.Padding -ArgumentList 4, 4, 4, 4
    $b
}
function Add-Row {
    $r = New-Object Windows.Forms.FlowLayoutPanel
    $r.FlowDirection = 'LeftToRight'; $r.WrapContents = $true; $r.AutoSize = $true; $r.MaximumSize = New-Object Drawing.Size -ArgumentList (Width), 0
    $r.Margin = New-Object Windows.Forms.Padding -ArgumentList 0, 2, 0, 2
    $script:Page.Controls.Add($r); $r
}
function Clear-Page($title) {
    $script:Timer.Stop()
    $script:Form.ActiveControl = $null
    $script:Page.SuspendLayout(); $script:Page.Controls.Clear(); $script:Keys = @{}
    [void](Add-Text $title 15 $Ui.Accent -Bold)
}
function Show-Page { $script:Page.ResumeLayout(); $script:Page.AutoScrollPosition = New-Object Drawing.Point -ArgumentList 0, 0; Set-Focus $null }
# The focus never stays on a control that is off or gone: Windows would stop sending the keyboard to the window.
function Set-Focus($want) {
    foreach ($x in @($want, $script:Keys['1'], $script:Keys['Escape'])) { if ($x -and $x.Enabled -and $x.Visible) { [void]$x.Focus(); return } }
    $script:Form.ActiveControl = $null; [void]$script:Form.Focus()
}
function Guard([scriptblock]$what) {
    try { & $what } catch { [void][Windows.Forms.MessageBox]::Show("$_`n`n$($_.ScriptStackTrace)", 'Manzolo PE', 'OK', 'Error') }
}
# With more than one Windows, or more than one EFI system partition, the user chooses: never the tool.
function Choose($question, $options) {
    $d = New-Object Windows.Forms.Form
    $d.Text = 'Manzolo PE'; $d.StartPosition = 'CenterParent'; $d.BackColor = $Ui.Back; $d.FormBorderStyle = 'FixedDialog'; $d.MinimizeBox = $false; $d.MaximizeBox = $false
    $d.ClientSize = New-Object Drawing.Size -ArgumentList 620, (110 + 54 * $options.Count)
    $q = New-Object Windows.Forms.Label; $q.Text = $question; $q.ForeColor = $Ui.Text; $q.Font = Font 11; $q.SetBounds(20, 16, 580, 60); $d.Controls.Add($q)
    $y = 84
    foreach ($o in $options) {
        $b = New-Button $o.Text 580 46; $b.Location = New-Object Drawing.Point -ArgumentList 20, $y; $b.Tag = $o.Value
        $b.Add_Click({ $this.FindForm().Tag = $this.Tag; $this.FindForm().Close() }); $d.Controls.Add($b); $y += 54
    }
    [void]$d.ShowDialog($script:Form); $d.Tag
}

# ---------------------------------------------------------------- 1. what do you see?
function Show-Symptoms {
    Clear-Page (L 'Windows does not start: let us find out why' 'Windows non parte: cerchiamo perché')
    [void](Add-Text (L 'Looking changes nothing on the disks. A repair runs only if you ask for it, one command at a time, each one explained.' 'Guardare non cambia niente sui dischi. Una riparazione parte solo se la chiedi, un comando alla volta, ognuno spiegato.') 10.5 $Ui.Dim)
    [void](Add-Text (L 'Repairing the boot is dangerous: a wrong command can make things worse. Save the data first (Win+S).' 'Riparare l''avvio è pericoloso: un comando sbagliato può peggiorare le cose. Prima salva i dati (Win+S).') 10.5 $Ui.Yellow)
    [void](Add-Text ' ' 4)
    [void](Add-Text (L 'What do you see when you switch the PC on?' 'Cosa vedi quando accendi il PC?') 13 $Ui.Text -Bold)
    $n = 0
    foreach ($s in (Get-Symptoms)) {
        $n++
        $b = New-Button "$n     $($s.Text)" ([Math]::Min(1100, (Width))) 56; $b.Tag = $s.Id
        $b.Add_Click({ $id = $this.Tag; Guard { $script:Symptom = $id; Show-Diagnosis } })
        $script:Page.Controls.Add($b); $script:Keys["$n"] = $b
    }
    Show-Page
}

# ---------------------------------------------------------------- 2. the map, the diagnosis, the repairs
function Add-Map($pc) {
    $roles = @{ ESP = (L 'EFI system' 'sistema EFI'); MSR = (L 'MSR (reserved)' 'MSR (riservata)'); Recovery = (L 'recovery' 'ripristino'); Data = (L 'data' 'dati'); Linux = (L 'Linux: not for Windows' 'Linux: non per Windows'); Other = (L 'other' 'altro') }
    foreach ($d in $pc.Disks) {
        $how = if ($d.PartitionStyle -eq 'GPT') { L 'GPT: starts in UEFI mode' 'GPT: parte in UEFI' } elseif ($d.PartitionStyle -eq 'MBR') { L 'MBR: starts in BIOS (legacy) mode' 'MBR: parte in BIOS (legacy)' } else { "$($d.PartitionStyle)" }
        [void](Add-Text ((L 'Disk {0}   {1}   {2}   {3}' 'Disco {0}   {1}   {2}   {3}') -f $d.Number, $d.FriendlyName, (Size $d.Size), $how) 10 $Ui.Dim)
        $row = Add-Row
        $parts = @($pc.Parts | Where-Object { $_.Disk -eq $d.Number })
        if (-not $parts) { $x = New-Object Windows.Forms.Label; $x.Text = (L 'no partitions' 'nessuna partizione'); $x.ForeColor = $Ui.Dim; $x.AutoSize = $true; $x.Font = Font 9.5; $row.Controls.Add($x) }
        $room = [Math]::Max(100, (Width) - 150 * $parts.Count - 20)
        foreach ($p in $parts) {
            $win = $pc.Wins | Where-Object { $_.Letter -and $_.Letter -eq $p.Letter }
            $what = if ($win) { "$($win.Name)" } else { $roles[$p.Role] }
            if ($p.Active) { $what += L ', active' ', attiva' }
            if ($p.Locked) { $what += L ', BitLocker: LOCKED' ', BitLocker: BLOCCATA' } elseif ($p.Encrypted) { $what += ', BitLocker' }
            $fs = if ($p.FS) { $p.FS } elseif ($p.Role -eq 'MSR' -or $p.Role -eq 'Linux') { '' } else { L 'UNREADABLE' 'ILLEGGIBILE' }
            $b = New-Object Windows.Forms.Label
            $b.Text = ("{0}   {1}   {2}`n{3}`n{4}" -f $p.Part, $p.Letter, $fs, (Size $p.Size), $what).Trim()
            $b.Width = 142 + [int]($room * [Math]::Min(1.0, [double]$p.Size / [Math]::Max(1.0, [double]$d.Size)) * 0.6); $b.Height = 66
            $b.BackColor = $(if ($win) { $Ui.Win } elseif ($p.Role -eq 'Linux') { $Ui.Data } elseif (-not $p.FS -and $p.Role -ne 'MSR') { $Ui.Bad } elseif ($p.Role -eq 'ESP') { $Ui.Esp } elseif ($p.Role -eq 'MSR') { $Ui.Msr } elseif ($p.Role -eq 'Recovery') { $Ui.Rec } else { $Ui.Data })
            $b.ForeColor = $Ui.Text; $b.Font = Font 9; $b.Padding = New-Object Windows.Forms.Padding -ArgumentList 6, 4, 4, 4; $b.UseMnemonic = $false
            $b.Margin = New-Object Windows.Forms.Padding -ArgumentList 4, 2, 2, 6
            $row.Controls.Add($b)
        }
    }
}
function Add-Bar($buttons) {
    [void](Add-Text ' ' 3)
    $row = Add-Row
    foreach ($x in $buttons) {
        $b = New-Button $x.Text $x.Width 42 $x.Color; $b.TextAlign = 'MiddleCenter'; $b.Add_Click($x.Click)
        $row.Controls.Add($b); if ($x.Key) { $script:Keys[$x.Key] = $b }
    }
}
function Show-Message($title, $text) {
    Clear-Page $title
    if ($script:Pc) { Add-Map $script:Pc }
    [void](Add-Text $text 11 $Ui.Yellow)
    Add-Bar @(@{ Text = (L 'Esc   Back' 'Esc   Indietro'); Width = 190; Key = 'Escape'; Click = { Guard { Show-Symptoms } } },
              @{ Text = (L 'F5   Read the disks again' 'F5   Rileggi i dischi'); Width = 240; Key = 'F5'; Click = { Guard { Show-Diagnosis } } })
    Show-Page
}
function Show-Diagnosis {
    Clear-Page (L 'Reading the disks...' 'Leggo i dischi...'); Show-Page
    $script:Form.Cursor = [Windows.Forms.Cursors]::WaitCursor; [Windows.Forms.Application]::DoEvents()
    try { $script:Pc = Read-Pc } finally { $script:Form.Cursor = [Windows.Forms.Cursors]::Default }
    $pc = $script:Pc
    $script:Log.Clear()
    Say (L 'WINDOWS DOES NOT START: DIAGNOSIS AND GUIDED REPAIR' 'WINDOWS NON PARTE: DIAGNOSI E RIPARAZIONE GUIDATA')
    Say ((L 'Seen at the start: {0}' 'Visto all''avvio: {0}') -f ((Get-Symptoms) | Where-Object { $_.Id -eq $script:Symptom }).Text)
    Say ((L 'This stick was started in {0} mode.' 'Questa chiavetta è partita in modalità {0}.') -f $script:Fw); Say ''
    if (-not $pc.Disks) { Show-Message (L 'No disks found' 'Nessun disco visto') (L 'The disk controller may need a driver, or the disk is dead.' 'Il controller potrebbe volere un driver, o il disco è morto.'); return }
    Show-Disks $pc.Disks $pc.Parts $pc.Wins; Say ''
    if (-not $pc.Wins) {
        $t = L 'No Windows found on these disks. If a partition is missing from the map, TestDisk (Disks menu) can look for it.' 'Nessun Windows trovato su questi dischi. Se nella mappa manca una partizione, TestDisk (menu Dischi) può cercarla.'
        if ($pc.Parts | Where-Object Locked) { $t = (L 'A partition is locked by BitLocker: until it is unlocked its Windows cannot be seen. In a prompt: manage-bde -unlock X: -RecoveryPassword <the 48 digits>, then F5 here.' 'Una partizione è bloccata da BitLocker: finché non si sblocca il suo Windows non si vede. In un prompt: manage-bde -unlock X: -RecoveryPassword <le 48 cifre>, poi F5 qui.') }
        Show-Message (L 'No Windows found' 'Nessun Windows trovato') $t; return
    }
    $win = $pc.Wins[0]
    if ($pc.Wins.Count -gt 1) {
        $win = Choose (L 'More than one Windows. Which one does not start?' 'Più di un Windows. Quale non parte?') @($pc.Wins | ForEach-Object { @{ Text = "$($_.Letter)   $($_.Name) (build $($_.Build)), $(L 'disk' 'disco') $($_.Disk)"; Value = $_ } })
        if (-not $win) { Show-Symptoms; return }
    }
    $sysParts = @(Get-SysParts $pc $win); $sysPart = $null
    if ($sysParts.Count -eq 1) { $sysPart = $sysParts[0] }
    elseif ($sysParts.Count -gt 1) {
        $sysPart = Choose ((L 'Disk {0} has more than one partition a PC can start from. Which one does this PC use?' 'Il disco {0} ha più di una partizione da cui un PC può partire. Quale usa questo PC?') -f $win.Disk) @($sysParts | ForEach-Object { @{ Text = "$(L 'partition' 'partizione') $($_.Part)   $($_.Letter)   $(Size $_.Size)   $($_.Label)"; Value = $_ } })
        if (-not $sysPart) { Show-Symptoms; return }
    }
    $script:Win = $win
    $c = New-Context $pc $win $sysPart $script:Fw; $script:Ctx = $c
    $findings = @(Get-Findings $c)
    $route = Get-Route $script:Symptom $findings @(Get-PlanIds $findings $c) $c
    $script:Plans = @($route.PlanIds | ForEach-Object { Get-Plan $_ $c $script:Stamp })
    $bad = @($findings | Where-Object { $_.Level -eq 'bad' })

    Clear-Page ((L 'Diagnosis of {0} on {1} (disk {2}, partition {3})' 'Diagnosi di {0} su {1} (disco {2}, partizione {3})') -f $win.Name, $win.Letter, $win.Disk, $win.Part)
    Say $script:Page.Controls[0].Text
    Add-Map $pc
    foreach ($x in $findings) {
        $mark = @{ bad = (L 'PROBLEM' 'GUASTO'); warn = (L 'WARNING' 'ATTENTO'); info = (L 'NOTE' 'NOTA') }[$x.Level]
        [void](Add-Text "$mark    $($x.Text)" 10.5 (@{ bad = $Ui.Red; warn = $Ui.Yellow; info = $Ui.Dim }[$x.Level]) -Bold:($x.Level -eq 'bad'))
        Say "  $mark  $($x.Text)"
    }
    if (-not $bad) {
        $t = L 'Everything the boot needs is in its place: boot manager, boot configuration, Windows loader.' 'Tutto quello che serve all''avvio è al suo posto: boot manager, configurazione di avvio, loader di Windows.'
        [void](Add-Text $t 10.5 $Ui.Green -Bold); Say "  $t"
    }
    [void](Add-Text $route.Advice 10.5 $Ui.Text); Say ''; Say $route.Advice
    if ($win.Repaired) { [void](Add-Text ((L 'Windows already tried to repair itself: its notes are in {0}' 'Windows ha già provato a ripararsi da solo: i suoi appunti sono in {0}') -f "$($win.Letter)\Windows\System32\LogFiles\Srt\SrtTrail.txt") 9.5 $Ui.Dim) }
    [void](Add-Text ' ' 3)
    [void](Add-Text $(if ($script:Plans) { if ($bad) { L 'What can be done (the first is where to start from)' 'Cosa si può fare (il primo è da dove cominciare)' } else { L 'What can be tried, in this order' 'Cosa si può provare, in quest''ordine' } } else { L 'Nothing to propose from here: TestDisk (Disks menu) can look for lost partitions.' 'Niente da proporre da qui: TestDisk (menu Dischi) può cercare le partizioni perse.' }) 13 $Ui.Text -Bold)
    $risk = @{ low = (L 'risk: low' 'rischio: basso'); medium = (L 'risk: MEDIUM' 'rischio: MEDIO'); high = (L 'risk: HIGH, it erases or creates partitions' 'rischio: ALTO, cancella o crea partizioni') }
    $n = 0
    foreach ($p in $script:Plans) {
        $n++
        $b = New-Button "$n     $($p.Title)     ($($risk[$p.Risk]))" ([Math]::Min(1100, (Width))) 46 (@{ low = $null; medium = $Ui.Yellow; high = $Ui.Red }[$p.Risk]); $b.Tag = $p
        $b.Add_Click({ $p = $this.Tag; Guard { Show-Repair $p } })
        $script:Page.Controls.Add($b); $script:Keys["$n"] = $b
        Say "$n. $($p.Title) ($($risk[$p.Risk]))"
    }
    Add-Bar @(@{ Text = (L 'Esc   Back' 'Esc   Indietro'); Width = 190; Key = 'Escape'; Click = { Guard { Show-Symptoms } } },
              @{ Text = (L 'F5   Read the disks again' 'F5   Rileggi i dischi'); Width = 240; Key = 'F5'; Click = { Guard { Show-Diagnosis } } },
              @{ Text = (L 'F2   Save this to a text file' 'F2   Salva in un file di testo'); Width = 290; Key = 'F2'; Click = { Guard { Save-Log } } })
    Show-Page
}
function Save-Log {
    $file = "$($script:Win.Letter)\ManzoloPE-boot-repair-$($script:Stamp).txt"
    $script:Log | Set-Content $file -Encoding UTF8
    [void][Windows.Forms.MessageBox]::Show(((L 'Written to {0}' 'Scritto in {0}') -f $file), 'Manzolo PE')
}

# ---------------------------------------------------------------- 3. one repair, step by step
function Show-Repair($plan) {
    $script:Plan = $plan; $script:Step = 0; $script:Rows = @(); $script:Checks = @()
    Clear-Page $plan.Title
    Say ''; Say $plan.Title; Say $plan.Why; Show-Steps $plan
    [void](Add-Text $plan.Why 10.5 $Ui.Text)
    [void](Add-Text ' ' 2)
    [void](Add-Text (L 'Check BEFORE starting (tick each one: the commands stay off until then)' 'Da verificare PRIMA di cominciare (spunta ogni voce: i comandi restano spenti fino ad allora)') 11.5 $Ui.Yellow -Bold)
    foreach ($b in $plan.Before) {
        $k = New-Object Windows.Forms.CheckBox
        $k.Text = $b; $k.ForeColor = $Ui.Text; $k.Font = Font 10.5; $k.UseMnemonic = $false
        # A CheckBox does not wrap by itself: its height is measured from the text.
        $k.AutoSize = $false; $k.Width = (Width); $k.CheckAlign = 'TopLeft'; $k.TextAlign = 'TopLeft'
        $k.Height = [Windows.Forms.TextRenderer]::MeasureText($b, $k.Font, (New-Object Drawing.Size -ArgumentList ((Width) - 28), 0), [Windows.Forms.TextFormatFlags]::WordBreak).Height + 6
        $k.Margin = New-Object Windows.Forms.Padding -ArgumentList 10, 3, 4, 3
        $k.Add_CheckedChanged({ Guard { Update-Steps $true } })
        $script:Page.Controls.Add($k); $script:Checks += $k
    }
    [void](Add-Text ' ' 2)
    [void](Add-Text (L 'The commands, in order. In red: the ones that change the disk.' 'I comandi, in ordine. In rosso: quelli che cambiano il disco.') 11.5 $Ui.Accent -Bold)
    $i = 0
    foreach ($st in $plan.Steps) {
        $i++
        $what = Add-Text "$i.   $($st.What)" 10.5 $Ui.Text
        $cmd = Add-Text $(if ($st.DiskPart) { "> diskpart`n" + (($st.DiskPart | ForEach-Object { "      $_" }) -join "`n") } else { "> $($st.Cmd)" }) 10 $(if ($st.Danger) { $Ui.Red } else { $Ui.Accent }) -Mono
        $cmd.Margin = New-Object Windows.Forms.Padding -ArgumentList 30, 2, 4, 2
        $row = Add-Row; $row.Margin = New-Object Windows.Forms.Padding -ArgumentList 26, 0, 0, 10
        $r = @{ Step = $st; What = $what; Type = $null; Skip = $null; State = $null }
        if ($st.Danger) {
            $t = New-Object Windows.Forms.Label; $t.Text = ((L 'It CHANGES the disk. Type {0} to allow it:' 'CAMBIA il disco. Scrivi {0} per permetterlo:') -f $script:Yes); $t.AutoSize = $true; $t.ForeColor = $Ui.Red; $t.Font = Font 10 -Bold
            $t.Margin = New-Object Windows.Forms.Padding -ArgumentList 4, 12, 4, 0; $row.Controls.Add($t)
            $box = New-Object Windows.Forms.TextBox; $box.Width = 70; $box.Font = Font 11 -Bold; $box.CharacterCasing = 'Upper'; $box.MaxLength = 3
            $box.Margin = New-Object Windows.Forms.Padding -ArgumentList 4, 8, 8, 0
            $box.Add_TextChanged({ Guard { Update-Steps $false } })
            $box.Add_KeyDown({ if ($_.KeyCode -eq 'Return') { $_.SuppressKeyPress = $true; Guard { $r = $script:Rows[$script:Step]; if ($r.Run.Enabled) { Start-Step } } } })
            $row.Controls.Add($box); $r.Type = $box
        }
        $run = New-Button (L 'Run this command' 'Esegui questo comando') 220 38 $(if ($st.Danger) { $Ui.Red } else { $Ui.Accent }); $run.TextAlign = 'MiddleCenter'
        $run.Add_Click({ Guard { Start-Step } }); $row.Controls.Add($run); $r.Run = $run
        if (-not $st.Danger) {
            $skip = New-Button (L 'Skip it' 'Saltalo') 110 38; $skip.TextAlign = 'MiddleCenter'
            $skip.Add_Click({ Guard { Say (L '   Skipped.' '   Saltato.'); $script:Rows[$script:Step].State.Text = (L 'skipped' 'saltato'); $script:Step++; Update-Steps $true } }); $row.Controls.Add($skip); $r.Skip = $skip
        }
        $state = New-Object Windows.Forms.Label; $state.AutoSize = $true; $state.Font = Font 10 -Bold; $state.ForeColor = $Ui.Dim; $state.Margin = New-Object Windows.Forms.Padding -ArgumentList 10, 12, 4, 0
        $row.Controls.Add($state); $r.State = $state
        $script:Rows += $r
    }
    $script:ProgressLabel = Add-Text ' ' 10 $Ui.Yellow -Mono
    $o = New-Object Windows.Forms.TextBox
    $o.Multiline = $true; $o.ReadOnly = $true; $o.ScrollBars = 'Vertical'; $o.WordWrap = $false; $o.Font = Font 9.5 -Mono; $o.BackColor = [Drawing.Color]::FromArgb(12, 18, 26); $o.ForeColor = $Ui.Text
    $o.Width = [Math]::Min(1100, (Width)); $o.Height = 210; $o.BorderStyle = 'FixedSingle'; $o.TabStop = $false
    $script:Page.Controls.Add($o); $script:Out = $o
    $script:End = Add-Text ' ' 11 $Ui.Green -Bold
    Add-Bar @(@{ Text = (L 'Esc   Back to the diagnosis (the disks are read again)' 'Esc   Torna alla diagnosi (i dischi vengono riletti)'); Width = 470; Key = 'Escape'; Click = { Guard { if (-not $script:Proc) { Show-Diagnosis } } } })
    Show-Page
    Update-Steps $true
    $script:Page.AutoScrollPosition = New-Object Drawing.Point -ArgumentList 0, 0
}
# Only the step whose turn it is can be run, and only with every check ticked and its word typed.
function Update-Steps($focus) {
    $ready = -not ($script:Checks | Where-Object { -not $_.Checked }) -and -not $script:Proc
    for ($i = 0; $i -lt $script:Rows.Count; $i++) {
        $r = $script:Rows[$i]; $mine = $ready -and $i -eq $script:Step
        if ($r.Type) { $r.Type.Enabled = $mine }
        if ($r.Skip) { $r.Skip.Enabled = $mine }
        $r.Run.Enabled = $mine -and (-not $r.Type -or $r.Type.Text.Trim() -eq $script:Yes)
    }
    foreach ($k in $script:Checks) { $k.Enabled = -not $script:Proc -and $script:Step -eq 0 }
    if ($script:Step -ge $script:Rows.Count -and $script:Step -lt 900) {
        $script:Step = 900
        $t = L 'All the steps are done. Go back to the diagnosis (Esc): it must come out clean. Then restart the PC without the stick.' 'Tutti i passi sono fatti. Torna alla diagnosi (Esc): deve uscire pulita. Poi riavvia il PC senza la chiavetta.'
        $script:End.Text = $t; Say ''; Say $t
        $script:Page.ScrollControlIntoView($script:End)
    }
    $next = $null
    if ($focus) {
        $next = $script:Checks | Where-Object { -not $_.Checked } | Select-Object -First 1
        if (-not $next -and $script:Step -lt $script:Rows.Count) { $r = $script:Rows[$script:Step]; $next = $(if ($r.Type) { $r.Type } else { $r.Run }) }
    }
    $now = $script:Form.ActiveControl
    if ($next -or -not $now -or -not $now.Enabled) { Set-Focus $next }
    if ($next -and $next.Enabled) { $script:Page.ScrollControlIntoView($next) }
}
# The command runs hidden and writes to a file; a timer shows what arrives, so the window stays alive
# through a chkdsk or a DISM of half an hour.
function Start-Step {
    $r = $script:Rows[$script:Step]; $st = $r.Step
    $outFile = Join-Path $env:TEMP 'manzolo-step.out'; Remove-Item $outFile -ErrorAction SilentlyContinue
    if ($st.DiskPart) {
        $file = Join-Path $env:TEMP 'manzolo-diskpart.txt'; $st.DiskPart | Set-Content $file -Encoding Ascii
        $cmd = "diskpart /s `"$file`""
        Say ''; Say ((L 'Step {0}: ' 'Passo {0}: ') -f ($script:Step + 1) + $st.What); Say '   > diskpart'; foreach ($x in $st.DiskPart) { Say "       $x" }
    } else { $cmd = $st.Cmd; Say ''; Say ((L 'Step {0}: ' 'Passo {0}: ') -f ($script:Step + 1) + $st.What); Say "   > $cmd" }
    $script:Out.AppendText("> $(if ($st.DiskPart) { 'diskpart: ' + ($st.DiskPart -join ' / ') } else { $cmd })`r`n")
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = "$env:SystemRoot\System32\cmd.exe"; $psi.Arguments = "/s /c `"($cmd) > `"$outFile`" 2>&1`""
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $script:OutFile = $outFile; $script:OutPos = [long]0; $script:Rest = ''
    $script:Proc = [Diagnostics.Process]::Start($psi)
    $r.State.ForeColor = $Ui.Yellow; $r.State.Text = (L 'running...' 'in corso...')
    Update-Steps $false
    $script:Timer.Start()
}
function Read-Output($all) {
    if (-not (Test-Path $script:OutFile)) { return }
    $fs = New-Object IO.FileStream -ArgumentList $script:OutFile, 'Open', 'Read', 'ReadWrite'
    try {
        if ($fs.Length -le $script:OutPos) { return }
        [void]$fs.Seek($script:OutPos, 'Begin'); $buf = New-Object byte[] ($fs.Length - $script:OutPos)
        $got = $fs.Read($buf, 0, $buf.Length); $script:OutPos += $got
    } finally { $fs.Close() }
    # The console tools write in the OEM code page; sfc writes UTF-16 (the zero bytes go).
    $oem = 437; try { $oem = [Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage } catch { }
    $text = $script:Rest + [Text.Encoding]::GetEncoding($oem).GetString(@($buf[0..($got - 1)] | Where-Object { $_ -ne 0 }))
    $lines = $text -split "`r`n|`n|`r"
    $script:Rest = $(if ($all) { '' } else { $lines[-1] }); if (-not $all) { $lines = @($lines | Select-Object -SkipLast 1) }
    $show = New-Object Text.StringBuilder
    foreach ($line in $lines) {
        if ($line -match 'ETA:|^\s*\[[= ]*\d+[.,]\d%|^\s*\d+\s*percent|\d+%\s*compl') { $script:ProgressLabel.Text = $line.Trim(); continue }
        if (-not $line.Trim()) { continue }
        Say "    $line"; [void]$show.AppendLine("  $line")
    }
    if ($show.Length) { $script:Out.AppendText($show.ToString()) }
}
function Step-Tick {
    $p = $script:Proc; if (-not $p) { $script:Timer.Stop(); return }
    $ended = $p.HasExited
    Read-Output $ended
    if (-not $ended) { return }
    $script:Timer.Stop(); $rc = $p.ExitCode; $script:Proc = $null; $script:ProgressLabel.Text = ' '
    $r = $script:Rows[$script:Step]
    if ($rc -gt $r.Step.Ok) {
        $t = (L 'The command ended with an error (code {0}): stopped here, nothing else was run.' 'Il comando è finito con un errore (codice {0}): mi fermo qui, non ho eseguito altro.') -f $rc
        if (Test-Path $script:Plan.Backup) { $t += ' ' + ((L 'The copies of before are in {0}' 'Le copie di prima sono in {0}') -f $script:Plan.Backup) }
        $r.State.ForeColor = $Ui.Red; $r.State.Text = (L 'error' 'errore'); $script:End.ForeColor = $Ui.Red; $script:End.Text = $t; Say "   $t"
        $script:Step = 999; Update-Steps $false; $script:Page.ScrollControlIntoView($script:End); return
    }
    $r.State.ForeColor = $Ui.Green; $r.State.Text = (L 'done' 'fatto'); Say (L '   Done.' '   Fatto.')
    $script:Step++; Update-Steps $true
}

# ---------------------------------------------------------------- the window
$script:Form = New-Object Windows.Forms.Form
$Form = $script:Form
$Form.Text = (L 'Manzolo PE - Windows does not start' 'Manzolo PE - Windows non parte'); $Form.BackColor = $Ui.Back; $Form.ForeColor = $Ui.Text
$Form.StartPosition = 'CenterScreen'; $Form.Size = New-Object Drawing.Size -ArgumentList 1080, 720; $Form.MinimumSize = New-Object Drawing.Size -ArgumentList 820, 560
$Form.WindowState = 'Maximized'; $Form.KeyPreview = $true; $Form.Font = Font 10
$script:Page = New-Object Windows.Forms.FlowLayoutPanel
$script:Page.Dock = 'Fill'; $script:Page.FlowDirection = 'TopDown'; $script:Page.WrapContents = $false; $script:Page.AutoScroll = $true
$script:Page.Padding = New-Object Windows.Forms.Padding -ArgumentList 20, 12, 10, 12
$Form.Controls.Add($script:Page)
$script:Timer = New-Object Windows.Forms.Timer; $script:Timer.Interval = 400
$script:Timer.Add_Tick({ Guard { Step-Tick } })
$Form.Add_KeyDown({
    # A key typed in a box belongs to the box.
    if ($Form.ActiveControl -is [Windows.Forms.TextBox] -and -not $Form.ActiveControl.ReadOnly -and $_.KeyCode -ne 'Escape') { return }
    $k = "$($_.KeyCode)" -replace '^(D|NumPad)(\d)$', '$2'
    $b = $script:Keys[$k]
    if ($b -and $b.Enabled) { $_.SuppressKeyPress = $true; $b.PerformClick() }
})
$Form.Add_FormClosing({ if ($script:Proc) { $_.Cancel = $true; [void][Windows.Forms.MessageBox]::Show((L 'A command is still running: wait for it to end.' 'Un comando è ancora in corso: aspetta che finisca.'), 'Manzolo PE') } })
$Form.Add_Shown({ Guard { Show-Symptoms } })
[Windows.Forms.Application]::EnableVisualStyles()
[void]$Form.ShowDialog()
exit 0
