<#
  Manzolo PE start-up menu (runs inside WinPE, from startnet.cmd).
  Big buttons for the tools already inside WinPE, Explorer++ as file manager, and every portable
  program found in a ManzoloPE\Tools folder on any drive (drop a tool there, no rebuild needed).
  Keyboard: the number or letter shown on each button. Closing the menu leaves the command prompt;
  type `menu` to open it again. Errors go to X:\ManzoloPE\menu.log.
  Saved as UTF-8 with BOM: Windows PowerShell 5.1 reads a file without BOM as ANSI (accents break).
#>
$ErrorActionPreference = 'Stop'
$Home_ = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogFile = Join-Path $Home_ 'menu.log'
function Log($m) { Add-Content $LogFile ("{0:HH:mm:ss} {1}" -f (Get-Date), $m) }

try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
} catch { Log "WinForms not available: $_"; Write-Host "Manzolo PE: the menu needs WinPE-NetFX ($_)"; exit 1 }

$it = (Test-Path (Join-Path $Home_ 'lang.txt')) -and ((Get-Content (Join-Path $Home_ 'lang.txt') -Raw).Trim() -like 'it*')
function L($en, $itx) { if ($it) { $itx } else { $en } }

function Start-Tool($file, $arguments) {
    try {
        if ($arguments) { Start-Process -FilePath $file -ArgumentList $arguments } else { Start-Process -FilePath $file }
    } catch { Log "start $file failed: $_"; [Windows.Forms.MessageBox]::Show("$file`n$_", 'Manzolo PE') | Out-Null }
}

function Format-Size($b) { if (-not $b) { '' } elseif ($b -ge 1GB) { '{0:N0} GB' -f ($b / 1GB) } else { '{0:N0} MB' -f ($b / 1MB) } }

function Get-DriveSummary {
    $lines = foreach ($v in Get-CimInstance Win32_LogicalDisk | Where-Object { $_.DeviceID -ne 'X:' -and $_.Size }) {
        $label = if ($v.VolumeName) { $v.VolumeName } else { '-' }
        $size = Format-Size $v.Size
        $free = if ($v.FreeSpace) { (L 'free ' 'liberi ') + (Format-Size $v.FreeSpace) } else { '' }
        "$($v.DeviceID)  $label  $size  $free"
    }
    if (-not $lines) { $lines = @(L 'No drives found (missing storage driver?)' 'Nessun disco visto (manca il driver del controller?)') }
    $lines -join "`r`n"
}

function Get-IpSummary {
    $ips = Get-CimInstance Win32_NetworkAdapterConfiguration | Where-Object IPEnabled | ForEach-Object { $_.IPAddress } |
        Where-Object { $_ -match '^\d+\.' -and $_ -notlike '169.254.*' }
    if ($ips) { (L 'Network: ' 'Rete: ') + ($ips -join ', ') } else { L 'Network: not connected' 'Rete: non collegata' }
}

# Portable tools: <drive>:\ManzoloPE\Tools\<name>.exe|.cmd|.bat or <drive>:\ManzoloPE\Tools\<folder>\<folder>.exe
# (or the only .exe in the folder); X:\ManzoloPE\Tools holds the ones built in (Explorer++).
function Get-Tools {
    # Win32_LogicalDisk, not Get-PSDrive: PowerShell's drive list is fixed when it starts, and the stick
    # may be mounted after the menu.
    $roots = @(Join-Path $Home_ 'Tools') + (Get-CimInstance Win32_LogicalDisk | ForEach-Object { "$($_.DeviceID)\ManzoloPE\Tools" })
    $found = @{}
    foreach ($r in $roots | Select-Object -Unique) {
        if (-not (Test-Path $r)) { continue }
        Get-ChildItem -Path "$r\*" -File -Include *.exe, *.cmd, *.bat -ErrorAction SilentlyContinue | ForEach-Object { $found[$_.BaseName] = $_.FullName }
        Get-ChildItem $r -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            $exe = @(Get-ChildItem -Path "$($_.FullName)\*" -Include *.exe, *.cmd, *.bat -File -ErrorAction SilentlyContinue)
            $main = $exe | Where-Object { $_.BaseName -eq $_.Directory.Name } | Select-Object -First 1
            if (-not $main -and $exe.Count -eq 1) { $main = $exe[0] }
            if ($main) { $found[$_.Name] = $main.FullName }
        }
    }
    $found.GetEnumerator() | Sort-Object Name
}

$sys = "$env:SystemRoot\System32"
$builtin = @(
    @{ Key = '1'; Text = (L 'Files' 'File');                 Run = { $e = Get-ChildItem (Join-Path $Home_ 'Tools') -Recurse -Filter 'Explorer++.exe' -ErrorAction SilentlyContinue | Select-Object -First 1; if ($e) { Start-Tool $e.FullName } else { [Windows.Forms.MessageBox]::Show((L 'Explorer++ is not in this build.' 'Explorer++ non c''è in questa build.'), 'Manzolo PE') | Out-Null } } }
    @{ Key = '2'; Text = (L 'Command prompt' 'Prompt');       Run = { Start-Tool "$sys\cmd.exe" '/k cd /d X:\' } }
    @{ Key = '3'; Text = 'PowerShell';                        Run = { Start-Tool "$sys\WindowsPowerShell\v1.0\powershell.exe" '-NoExit -NoLogo' } }
    @{ Key = '4'; Text = (L 'Notepad' 'Blocco note');         Run = { Start-Tool "$sys\notepad.exe" } }
    @{ Key = '5'; Text = (L 'Registry' 'Registro');           Run = { Start-Tool "$env:SystemRoot\regedit.exe" } }
    @{ Key = '6'; Text = (L 'Task manager' 'Gestione attività'); Run = { Start-Tool "$sys\taskmgr.exe" } }
    @{ Key = '7'; Text = (L 'Disks (DiskPart)' 'Dischi (DiskPart)'); Run = { Start-Tool "$sys\cmd.exe" '/k echo list disk ^| list volume: & diskpart' } }
    @{ Key = '8'; Text = (L 'Network' 'Rete');                Run = { Start-Tool "$sys\cmd.exe" '/k wpeutil InitializeNetwork & ipconfig /all' } }
)

# WinPE has Segoe UI without its regular face (segoeui.ttf): asking for it gives italic text. Tahoma is there.
$face = if (Test-Path "$env:SystemRoot\Fonts\segoeui.ttf") { 'Segoe UI' } else { 'Tahoma' }
$form = New-Object Windows.Forms.Form
$form.Text = 'Manzolo PE'
$form.StartPosition = 'CenterScreen'
$form.Size = New-Object Drawing.Size(900, 640)
$form.BackColor = [Drawing.Color]::FromArgb(24, 28, 36)
$form.ForeColor = [Drawing.Color]::White
$form.Font = New-Object Drawing.Font($face, 11)
$form.KeyPreview = $true

$title = New-Object Windows.Forms.Label
$title.Text = 'Manzolo PE'; $title.Font = New-Object Drawing.Font($face, 22, [Drawing.FontStyle]::Bold)
$title.AutoSize = $true; $title.Location = New-Object Drawing.Point(24, 14); $form.Controls.Add($title)

$info = New-Object Windows.Forms.Label
$info.Location = New-Object Drawing.Point(28, 62); $info.Size = New-Object Drawing.Size(840, 92)
$info.ForeColor = [Drawing.Color]::FromArgb(190, 200, 215); $info.Font = New-Object Drawing.Font('Consolas', 10)
$form.Controls.Add($info)

$panel = New-Object Windows.Forms.FlowLayoutPanel
$panel.Location = New-Object Drawing.Point(20, 160); $panel.Size = New-Object Drawing.Size(850, 360); $panel.AutoScroll = $true
$form.Controls.Add($panel)

$actions = @{}
function Add-Button($key, $text, $run, $color) {
    $b = New-Object Windows.Forms.Button
    $b.Text = "$key   $text"; $b.TextAlign = 'MiddleLeft'; $b.Size = New-Object Drawing.Size(200, 64); $b.Margin = New-Object Windows.Forms.Padding(6)
    $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0; $b.BackColor = $color; $b.ForeColor = [Drawing.Color]::White
    $b.Add_Click($run.GetNewClosure()); $panel.Controls.Add($b)
    if ($key) { $actions[[string]$key] = $run }
}

function Fill {
    $panel.Controls.Clear(); $actions.Clear()
    $info.Text = (Get-DriveSummary) + "`r`n" + (Get-IpSummary)
    foreach ($t in $builtin) { Add-Button $t.Key $t.Text $t.Run ([Drawing.Color]::FromArgb(40, 90, 160)) }
    $letters = 'ABCDEFGHIJKLMNOPQSTUVWYZ'   # R and X are taken (refresh, shut down)
    $i = 0
    foreach ($t in Get-Tools) {
        if ($t.Value -like '*\Explorer++*') { continue }
        $k = if ($i -lt $letters.Length) { $letters[$i] } else { '' }; $i++
        $path = $t.Value
        Add-Button $k $t.Name ({ Start-Tool $path }.GetNewClosure()) ([Drawing.Color]::FromArgb(50, 120, 80))
    }
}

$bottom = New-Object Windows.Forms.FlowLayoutPanel
$bottom.Location = New-Object Drawing.Point(20, 530); $bottom.Size = New-Object Drawing.Size(850, 60)
$form.Controls.Add($bottom)
foreach ($x in @(
        @('R', (L 'Refresh' 'Aggiorna'), { Fill }, [Drawing.Color]::FromArgb(70, 75, 90)),
        @('0', (L 'Reboot' 'Riavvia'), { Start-Process "$sys\wpeutil.exe" 'reboot' }, [Drawing.Color]::FromArgb(150, 90, 30)),
        @('X', (L 'Shut down' 'Spegni'), { Start-Process "$sys\wpeutil.exe" 'shutdown' }, [Drawing.Color]::FromArgb(160, 40, 40)))) {
    $b = New-Object Windows.Forms.Button
    $b.Text = "$($x[0])   $($x[1])"; $b.Size = New-Object Drawing.Size(200, 48); $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0
    $b.BackColor = $x[3]; $b.ForeColor = [Drawing.Color]::White; $b.Margin = New-Object Windows.Forms.Padding(6)
    $b.Add_Click($x[2]); $bottom.Controls.Add($b); $actions[$x[0]] = $x[2]
}

$form.Add_KeyDown({
    $k = [string]$_.KeyCode
    if ($k -match '^D(\d)$' -or $k -match '^NumPad(\d)$') { $k = $Matches[1] }
    if ($actions.ContainsKey($k)) { & $actions[$k]; $_.Handled = $true }
})
$form.Add_Shown({ $form.Activate() })
Fill
Log 'menu shown'
[void]$form.ShowDialog()
