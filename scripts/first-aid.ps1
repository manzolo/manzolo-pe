<#
  Manzolo PE - first aid guide: what you see, why it happens, which commands to type. It reads first-aid.txt.
  On the left the cards, with a search box; on the right the card chosen, with a Copy button next to every command.
  It runs nothing: the commands are copied, and pasted in a prompt by who has read what they do.
  -Text        writes the whole guide in a text file and opens it in Notepad (also when the window cannot be made)
  -Find WORDS  opens with this search already typed
  Keys: type to search, Up and Down choose a card, F2 a prompt, Esc empties the search, then closes.
  Exit: 0 closed by the user, 3 the window cannot be made (no WinForms).
  Saved as UTF-8 with BOM: Windows PowerShell 5.1 reads a file without BOM as ANSI.
#>
param([switch]$Text, [string]$Find = '', [string]$Lang = $env:MANZOLO_PE_LANG)
$ErrorActionPreference = 'Stop'
if (-not $Lang -and (Test-Path 'X:\ManzoloPE\lang.txt')) { $Lang = Get-Content 'X:\ManzoloPE\lang.txt' -TotalCount 1 }
$it = "$Lang" -like 'it*'
function L($en, $itx) { if ($it) { $itx } else { $en } }

# ---------------------------------------------------------------- the guide (pure: the tests load it)
# One card: Category, Id, Tags, Title, Sign, Cause, Parts (Kind: 'step', 'note' or 'cmd'; Text; Mark: '$', '+' or '!').
function Read-Guide($path, $italian) {
    $me = if ($italian) { 'it' } else { 'en' }
    $cards = New-Object Collections.ArrayList; $c = $null; $n = 0
    foreach ($line in [IO.File]::ReadAllLines($path, [Text.Encoding]::UTF8)) {
        $n++
        if (-not $line.Trim() -or $line[0] -eq ';') { continue }
        if ($line -match '^== (\S+) \| (\S+)$') {
            $c = [pscustomobject]@{ Category = $Matches[1]; Id = $Matches[2]; Tags = ''; Title = ''; Sign = ''; Cause = ''; Parts = (New-Object Collections.ArrayList) }
            [void]$cards.Add($c); continue
        }
        if (-not $c) { throw "first-aid.txt, line ${n}: text before the first card" }
        if ($line -match '^tags: (.+)$') { $c.Tags = $Matches[1]; continue }
        if ($line -match '^([$+!]) (.+)$') { [void]$c.Parts.Add([pscustomobject]@{ Kind = 'cmd'; Text = $Matches[2]; Mark = $Matches[1] }); continue }
        if ($line -match '^(en|it)([#:?~-]) (.+)$') {
            if ($Matches[1] -ne $me) { continue }
            $t = $Matches[3]
            switch ($Matches[2]) {
                '#' { $c.Title = $t }
                ':' { $c.Sign = $t }
                '?' { $c.Cause = $t }
                '-' { [void]$c.Parts.Add([pscustomobject]@{ Kind = 'step'; Text = $t; Mark = '' }) }
                '~' { [void]$c.Parts.Add([pscustomobject]@{ Kind = 'note'; Text = $t; Mark = '' }) }
            }
            continue
        }
        throw "first-aid.txt, line ${n}: not understood: $line"
    }
    @($cards)
}
# The letters of this PC in the place of {W} and {S}; {default}, {bootmgr} and the like belong to bcdedit.
function Set-Letters($text, $w, $s) { $text.Replace('{W}', $w).Replace('{S}', $s) }
# Every word typed must be somewhere in the card: title, signs, cause, steps, commands, tags.
function Find-Cards($cards, $words) {
    $list = @("$words".ToLower() -split '\s+' | Where-Object { $_ })
    @($cards | Where-Object {
        $all = ((@($_.Title, $_.Sign, $_.Cause, $_.Tags) + @($_.Parts | ForEach-Object Text)) -join ' ').ToLower()
        -not ($list | Where-Object { -not $all.Contains($_) })
    })
}
function Get-Category($id) {
    switch ($id) {
        'start'   { L 'BEFORE YOU START' 'PRIMA DI COMINCIARE' }
        'boot'    { L 'WINDOWS IS NOT FOUND' 'WINDOWS NON VIENE TROVATO' }
        'windows' { L 'WINDOWS STARTS AND FALLS' 'WINDOWS PARTE E CADE' }
        'disk'    { L 'THE DISK' 'IL DISCO' }
        'data'    { L 'THE DATA' 'I DATI' }
        'network' { L 'THE NETWORK' 'LA RETE' }
        'last'    { L 'LAST RESORT' 'ULTIMA SPIAGGIA' }
        default   { throw "unknown category $id" }
    }
}
function Get-MarkText($mark) {
    switch ($mark) { '$' { L 'only looks' 'guarda soltanto' } '+' { L 'changes something' 'cambia qualcosa' } '!' { L 'NO WAY BACK' 'NON SI TORNA INDIETRO' } }
}
function ConvertTo-Text($cards, $w, $s) {
    $o = New-Object Collections.ArrayList; $cat = ''
    [void]$o.Add((L 'MANZOLO PE - FIRST AID GUIDE' 'MANZOLO PE - PRONTO SOCCORSO'))
    [void]$o.Add((L "  $ only looks    + changes something    ! no way back" "  $ guarda soltanto    + cambia qualcosa    ! non si torna indietro"))
    foreach ($c in $cards) {
        if ($c.Category -ne $cat) { $cat = $c.Category; [void]$o.Add(''); [void]$o.Add('=' * 78); [void]$o.Add((Get-Category $cat)) }
        [void]$o.Add(''); [void]$o.Add('--- ' + $c.Title); [void]$o.Add(''); [void]$o.Add($c.Sign); [void]$o.Add((L 'Why: ' 'Perché: ') + $c.Cause)
        foreach ($p in $c.Parts) {
            switch ($p.Kind) { 'step' { [void]$o.Add(''); [void]$o.Add('- ' + $p.Text) } 'cmd' { [void]$o.Add("    $($p.Mark) $($p.Text)") } 'note' { [void]$o.Add(''); [void]$o.Add((L 'Note: ' 'Attenzione: ') + $p.Text) } }
        }
    }
    @($o | ForEach-Object { Set-Letters $_ $w $s })
}
if ($env:MANZOLO_PE_TEST) { return }

# ---------------------------------------------------------------- the letters of this PC
# Not the stick or the CD of this WinPE, which has an \EFI\Microsoft\Boot of its own: a command would hit the wrong disk.
function Find-Letters($path) {
    @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -ne 'CDRom' } | ForEach-Object { $_.Name.Substring(0, 2) } |
        Where-Object { $_ -ne 'X:' -and (Test-Path "$_$path") -and -not (Test-Path "$_\sources\boot.wim") })
}
$script:FoundW = @(Find-Letters '\Windows\System32\config\SYSTEM')
$script:FoundS = @(Find-Letters '\EFI\Microsoft\Boot')
# No Windows in sight and a drive locked by BitLocker: that is very likely the Windows. Say so instead of "not found".
$script:Locked = $false
if (-not $script:FoundW) { try { $script:Locked = [bool]((& manage-bde.exe -status 2>$null) -match 'Lock Status:\s+Locked') } catch { } }
$script:W = if ($script:FoundW) { $script:FoundW[0] } else { 'C:' }
$script:S = if ($script:FoundS) { $script:FoundS[0] } else { 'S:' }
$Cards = @(Read-Guide (Join-Path $PSScriptRoot 'first-aid.txt') $it)
if ($Text) {
    $f = Join-Path $env:TEMP 'first-aid.txt'
    ConvertTo-Text $Cards $script:W $script:S | Set-Content $f -Encoding UTF8
    Start-Process notepad.exe "`"$f`""; exit 0
}

# ---------------------------------------------------------------- the window
try { Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing } catch { exit 3 }
function Rgb($r, $g, $b) { [Drawing.Color]::FromArgb($r, $g, $b) }
$Ui = @{ Back = Rgb 20 32 46; Card = Rgb 30 46 64; Edge = Rgb 52 76 100; Text = Rgb 236 242 248; Dim = Rgb 160 178 196; Accent = Rgb 111 227 193
         Red = Rgb 255 112 112; Yellow = Rgb 255 209 102; Green = Rgb 123 211 137; Pick = Rgb 38 98 140 }
# WinPE has Segoe UI without its regular face (text comes out italic): Tahoma then.
$UiFont = if (Test-Path "$env:SystemRoot\Fonts\segoeui.ttf") { 'Segoe UI' } else { 'Tahoma' }
$MonoFont = if (Test-Path "$env:SystemRoot\Fonts\consola.ttf") { 'Consolas' } else { 'Lucida Console' }
function Font($size, [switch]$Bold, [switch]$Mono) {
    $style = [Drawing.FontStyle]::Regular; if ($Bold) { $style = [Drawing.FontStyle]::Bold }
    New-Object Drawing.Font -ArgumentList $(if ($Mono) { $MonoFont } else { $UiFont }), ([single]$size), $style
}
function Pad($l, $t, $r, $b) { New-Object Windows.Forms.Padding -ArgumentList $l, $t, $r, $b }
function Guard([scriptblock]$what) {
    try { & $what } catch { [void][Windows.Forms.MessageBox]::Show("$_`n`n$($_.ScriptStackTrace)", 'Manzolo PE', 'OK', 'Error') }
}
function New-Label($text, $size, $color, $width, [switch]$Bold) {
    $x = New-Object Windows.Forms.Label
    $x.Text = $text; $x.UseMnemonic = $false; $x.AutoSize = $true; $x.MaximumSize = New-Object Drawing.Size -ArgumentList $width, 0
    $x.Font = Font $size -Bold:$Bold; $x.ForeColor = $color; $x
}
function New-Button($text, $width, $color) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.Width = $width; $b.Height = 28; $b.FlatStyle = 'Flat'; $b.UseMnemonic = $false; $b.Font = Font 9.5
    $b.BackColor = $Ui.Card; $b.ForeColor = $color; $b.FlatAppearance.BorderColor = $color; $b
}
function Show-Card($c) {
    $script:Shown = $c
    $page = $script:Page
    $page.SuspendLayout()
    foreach ($x in @($page.Controls)) { $x.Dispose() }
    $page.Controls.Clear()
    if ($c) {
        $width = [Math]::Max(420, $page.ClientSize.Width - 60)
        function Add($x, $l, $t, $b) { $x.Margin = Pad $l $t 0 $b; $page.Controls.Add($x) }
        function Fill($t) { Set-Letters $t $script:W $script:S }
        Add (New-Label (Fill $c.Title) 15 $Ui.Accent $width -Bold) 0 0 8
        Add (New-Label (L 'What you see' 'Cosa vedi') 9.5 $Ui.Dim $width -Bold) 0 0 0
        Add (New-Label (Fill $c.Sign) 10.5 $Ui.Text $width) 0 0 8
        Add (New-Label (L 'Why' 'Perché') 9.5 $Ui.Dim $width -Bold) 0 0 0
        Add (New-Label (Fill $c.Cause) 10.5 $Ui.Text $width) 0 0 8
        Add (New-Label (L 'What to do' 'Cosa fare') 9.5 $Ui.Dim $width -Bold) 0 0 0
        $n = 0
        foreach ($p in $c.Parts) {
            if ($p.Kind -eq 'step') { $n++; Add (New-Label "$n.  $(Fill $p.Text)" 10.5 $Ui.Text $width) 0 8 2; continue }
            if ($p.Kind -eq 'note') { Add (New-Label ((L 'Careful: ' 'Attenzione: ') + (Fill $p.Text)) 10 $Ui.Yellow $width) 0 10 0; continue }
            $color = switch ($p.Mark) { '$' { $Ui.Green } '+' { $Ui.Yellow } '!' { $Ui.Red } }
            $row = New-Object Windows.Forms.Panel; $row.Width = $width - 24; $row.BackColor = $Ui.Card
            $side = New-Object Windows.Forms.Panel; $side.SetBounds(0, 0, 4, 10); $side.BackColor = $color; $side.Dock = 'Left'
            # Read-only box and not a label: a part of the command can be selected too.
            $box = New-Object Windows.Forms.TextBox
            $box.ReadOnly = $true; $box.Multiline = $true; $box.BorderStyle = 'None'; $box.BackColor = $Ui.Card; $box.ForeColor = $Ui.Text; $box.TabStop = $false
            $box.Font = Font 10.5 -Mono; $box.Text = Fill $p.Text
            $boxW = $row.Width - 14 - 96
            $flags = [Windows.Forms.TextFormatFlags]'WordBreak, TextBoxControl, NoPrefix'
            $h = [Windows.Forms.TextRenderer]::MeasureText($box.Text, $box.Font, (New-Object Drawing.Size -ArgumentList ($boxW - 8), 0), $flags).Height
            $box.SetBounds(14, 6, $boxW, $h + 4)
            $what = New-Label (Get-MarkText $p.Mark) 8 $color 400; $what.Location = New-Object Drawing.Point -ArgumentList 12, ($h + 11)
            $row.Height = $h + 30
            $copy = New-Button (L 'Copy' 'Copia') 82 $Ui.Accent; $copy.Location = New-Object Drawing.Point -ArgumentList ($row.Width - 90), ([int](($row.Height - 28) / 2))
            $copy.Tag = $box.Text; $copy.TabStop = $false
            $copy.Add_Click({ $b = $this; Guard { [Windows.Forms.Clipboard]::SetText($b.Tag); $script:Status.Text = (L 'Copied. In the prompt, right click to paste it: {0}' 'Copiato. Nel prompt, clic destro per incollarlo: {0}') -f $b.Tag } })
            $row.Controls.AddRange(@($box, $what, $copy, $side))
            Add $row 24 2 2
        }
        Add (New-Label ' ' 10 $Ui.Text $width) 0 0 10
    }
    $page.ResumeLayout(); $page.AutoScrollPosition = New-Object Drawing.Point -ArgumentList 0, 0
}
# The list: a heading for each category (a string), then its cards.
function Update-List {
    $keep = $script:Shown
    $found = @(Find-Cards $Cards $script:Search.Text)
    $script:List.BeginUpdate(); $script:List.Items.Clear(); $cat = ''
    foreach ($c in $found) {
        if ($c.Category -ne $cat) { $cat = $c.Category; [void]$script:List.Items.Add((Get-Category $cat)) }
        [void]$script:List.Items.Add($c)
    }
    $script:List.EndUpdate()
    $script:Status.Text = if ($found) { (L 'Cards: {0}' 'Schede: {0}') -f $found.Count } else { L 'Nothing found: try one word only, or the code of the error.' 'Non trovo niente: prova una parola sola, o il codice dell''errore.' }
    if ($found) { $script:List.SelectedItem = $(if ($keep -and $found -contains $keep) { $keep } else { $found[0] }) } else { Show-Card $null }
}
function Move-List($by) {
    $i = $script:List.SelectedIndex + $by
    while ($i -ge 0 -and $i -lt $script:List.Items.Count -and $script:List.Items[$i] -is [string]) { $i += $by }
    if ($i -ge 0 -and $i -lt $script:List.Items.Count) { $script:List.SelectedIndex = $i }
}
function New-Box($text, $width) {
    $x = New-Object Windows.Forms.TextBox
    $x.Text = $text; $x.Width = $width; $x.Font = Font 11; $x.BackColor = $Ui.Card; $x.ForeColor = $Ui.Text; $x.BorderStyle = 'FixedSingle'; $x
}

$Form = New-Object Windows.Forms.Form
$Form.Text = (L 'Manzolo PE - First aid' 'Manzolo PE - Pronto soccorso'); $Form.BackColor = $Ui.Back; $Form.ForeColor = $Ui.Text; $Form.Font = Font 10
$Form.StartPosition = 'CenterScreen'; $Form.Size = New-Object Drawing.Size -ArgumentList 1080, 720; $Form.MinimumSize = New-Object Drawing.Size -ArgumentList 820, 520
$Form.WindowState = 'Maximized'; $Form.KeyPreview = $true

$left = New-Object Windows.Forms.Panel; $left.Dock = 'Left'; $left.Width = 390; $left.Padding = Pad 12 10 6 8
$script:Search = New-Box $Find 100; $script:Search.Dock = 'Top'
$hint = New-Label (L 'Search: a word or the code of the error' 'Cerca: una parola o il codice dell''errore') 9.5 $Ui.Dim 360; $hint.Dock = 'Top'; $hint.Padding = Pad 0 0 0 4
$gap = New-Object Windows.Forms.Panel; $gap.Dock = 'Top'; $gap.Height = 8
$script:List = New-Object Windows.Forms.ListBox
$script:List.Dock = 'Fill'; $script:List.DrawMode = 'OwnerDrawFixed'; $script:List.ItemHeight = 26; $script:List.IntegralHeight = $false
$script:List.BackColor = $Ui.Back; $script:List.ForeColor = $Ui.Text; $script:List.BorderStyle = 'None'
$ItemFont = Font 10; $HeadFont = Font 8.5 -Bold
$script:List.Add_DrawItem({
    if ($_.Index -lt 0) { return }
    $x = $script:List.Items[$_.Index]; $head = $x -is [string]
    $picked = -not $head -and ($_.State -band [Windows.Forms.DrawItemState]::Selected)
    $brush = New-Object Drawing.SolidBrush -ArgumentList $(if ($picked) { $Ui.Pick } else { $Ui.Back })
    $_.Graphics.FillRectangle($brush, $_.Bounds); $brush.Dispose()
    $r = $_.Bounds; $in = if ($head) { 2 } else { 12 }; $r.X += $in; $r.Width -= $in
    [Windows.Forms.TextRenderer]::DrawText($_.Graphics, $(if ($head) { $x } else { $x.Title }), $(if ($head) { $HeadFont } else { $ItemFont }), $r, $(if ($head) { $Ui.Accent } else { $Ui.Text }),
        [Windows.Forms.TextFormatFlags]'VerticalCenter, EndEllipsis, NoPrefix, SingleLine')
})
$script:List.Add_SelectedIndexChanged({ Guard {
    $x = $script:List.SelectedItem
    if ($x -is [string]) { Move-List 1; return }
    if ($x -and $x -ne $script:Shown) { Show-Card $x }
} })
$left.Controls.AddRange(@($script:List, $gap, $script:Search, $hint))

$top = New-Object Windows.Forms.FlowLayoutPanel; $top.Dock = 'Top'; $top.Height = 44; $top.Padding = Pad 14 8 0 0; $top.WrapContents = $false
$bw = New-Box $script:W 44; $bs = New-Box $script:S 44
foreach ($b in $bw, $bs) { $b.MaxLength = 2; $b.CharacterCasing = 'Upper'; $b.TabStop = $false }
$lw = New-Label (L 'Windows is on' 'Windows è su') 10 $Ui.Dim 300; $ls = New-Label (L 'EFI / active partition' 'Partizione EFI / attiva') 10 $Ui.Dim 300
$lw.Margin = Pad 0 5 4 0; $ls.Margin = Pad 16 5 4 0
$sure = $script:FoundW.Count -eq 1 -and $script:FoundS.Count -eq 1
$note = if ($sure) { L '(found on this PC)' '(trovate su questo PC)' }
        elseif ($script:Locked) { L 'A drive is locked by BitLocker: search "bitlocker"' 'Un disco è bloccato da BitLocker: cerca «bitlocker»' }
        elseif (-not $script:FoundW) { L 'Windows NOT found: see the first card' 'Windows NON trovato: vedi la prima scheda' }
        elseif ($script:FoundW.Count -gt 1 -or $script:FoundS.Count -gt 1) { (L 'More than one, choose: {0}' 'Più di una, scegli tu: {0}') -f ((@($script:FoundW) + @($script:FoundS)) -join ' ') }
        else { L 'EFI has no letter yet: see the first card' 'EFI ancora senza lettera: vedi la prima scheda' }
$ln = New-Label $note 9.5 $(if ($sure) { $Ui.Dim } else { $Ui.Yellow }) 400; $ln.Margin = Pad 10 6 10 0
$prompt = New-Button (L 'F2  Open a prompt' 'F2  Apri un prompt') 160 $Ui.Accent
$prompt.TabStop = $false; $prompt.Add_Click({ Guard { Start-Process cmd.exe '/k cd /d X:\' } })
$top.Controls.AddRange(@($lw, $bw, $ls, $bs, $ln, $prompt))
$letters = {
    Guard {
        if ($bw.Text -match '^[A-Z]:?$') { $script:W = $bw.Text.Substring(0, 1) + ':' }
        if ($bs.Text -match '^[A-Z]:?$') { $script:S = $bs.Text.Substring(0, 1) + ':' }
        Show-Card $script:Shown
    }
}
$bw.Add_TextChanged($letters); $bs.Add_TextChanged($letters)

$script:Status = New-Object Windows.Forms.Label; $script:Status.Dock = 'Bottom'; $script:Status.Height = 26; $script:Status.ForeColor = $Ui.Dim; $script:Status.UseMnemonic = $false
$script:Status.TextAlign = 'MiddleLeft'; $script:Status.Padding = Pad 14 0 0 0; $script:Status.AutoEllipsis = $true
$script:Page = New-Object Windows.Forms.FlowLayoutPanel
$script:Page.Dock = 'Fill'; $script:Page.FlowDirection = 'TopDown'; $script:Page.WrapContents = $false; $script:Page.AutoScroll = $true; $script:Page.Padding = Pad 14 6 6 6
$right = New-Object Windows.Forms.Panel; $right.Dock = 'Fill'
$right.Controls.AddRange(@($script:Page, $script:Status, $top))
$Form.Controls.AddRange(@($right, $left))

$script:Search.Add_TextChanged({ Guard { Update-List } })
$Form.Add_KeyDown({
    $k = "$($_.KeyCode)"
    if ($k -eq 'F2') { $_.SuppressKeyPress = $true; $prompt.PerformClick() }
    elseif ($k -eq 'Escape') { $_.SuppressKeyPress = $true; if ($script:Search.Text) { $script:Search.Text = '' } else { $Form.Close() } }
    elseif ($k -eq 'Up' -or $k -eq 'Down') { $_.SuppressKeyPress = $true; Move-List $(if ($k -eq 'Up') { -1 } else { 1 }) }
    elseif ($k -eq 'PageDown' -or $k -eq 'Next' -or $k -eq 'PageUp' -or $k -eq 'Prior') {
        $_.SuppressKeyPress = $true
        $y = -$script:Page.AutoScrollPosition.Y + $(if ($k -eq 'PageUp' -or $k -eq 'Prior') { -400 } else { 400 })
        $script:Page.AutoScrollPosition = New-Object Drawing.Point -ArgumentList 0, ([Math]::Max(0, $y))
    }
})
$Form.Add_ResizeEnd({ Guard { Show-Card $script:Shown } })
$Form.Add_Shown({ Guard { Update-List; [void]$script:Search.Focus() } })
[Windows.Forms.Application]::EnableVisualStyles()
[void]$Form.ShowDialog()
exit 0
