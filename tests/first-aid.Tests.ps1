<#
  Tests of the first aid guide (scripts\first-aid.txt and first-aid.ps1). No disk is read, no window is opened.
  Good input gives what is expected; faults put in on purpose (a broken line, a command WinPE does not have) are found.
  Run: powershell -NoProfile -File tests\first-aid.Tests.ps1. Exit 1 if a check fails.
#>
$ErrorActionPreference = 'Stop'
$env:MANZOLO_PE_TEST = '1'
$dir = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts'
. (Join-Path $dir 'first-aid.ps1') -Lang en
$script:failed = 0; $script:checks = 0
function Check($name, $cond) { $script:checks++; if (-not $cond) { $script:failed++; Write-Host "FAIL  $name" -ForegroundColor Red } }
$file = Join-Path $dir 'first-aid.txt'
$en = @(Read-Guide $file $false); $ita = @(Read-Guide $file $true)

# The programs of this WinPE (looked up in boot.wim), the words of diskpart, cmd's own commands.
# bootrec, findstr, reagentc, wmic, rstrui are NOT in WinPE: many guides suggest them, this one must not.
$known = 'attrib bcdboot bcdedit bootsect chkdsk dism diskpart drvload fsutil ipconfig manage-bde net notepad ping robocopy sfc wpeutil smartctl',
         'copy del dir echo for mkdir ren rmdir', 'list select detail assign active format exit' -split ' '
function Get-Program($cmd) { (($cmd -replace '^\(', '') -split ' ')[0].ToLower() }
function Unknown($cards) { @($cards | ForEach-Object { $_.Parts } | Where-Object { $_.Kind -eq 'cmd' } | ForEach-Object { Get-Program $_.Text } | Where-Object { $known -notcontains $_ -and $_ -notlike 'x:\manzolope\scripts\*' }) }

Check 'there are cards' ($en.Count -ge 20)
Check 'same cards in the two languages' ((@($en | ForEach-Object Id) -join ' ') -eq (@($ita | ForEach-Object Id) -join ' '))
Check 'no card twice' (@($en | ForEach-Object Id | Sort-Object -Unique).Count -eq $en.Count)
for ($i = 0; $i -lt $en.Count; $i++) {
    $a = $en[$i]; $b = $ita[$i]
    foreach ($c in $a, $b) { Check "$($a.Id): title, sign, cause, tags" ($c.Title -and $c.Sign -and $c.Cause -and $c.Tags) }
    Check "$($a.Id): the two languages have the same steps in the same order" ((@($a.Parts | ForEach-Object Kind) -join ' ') -eq (@($b.Parts | ForEach-Object Kind) -join ' '))
    Check "$($a.Id): really translated" ($a.Sign -ne $b.Sign -and $a.Cause -ne $b.Cause)
    Check "$($a.Id): starts with a step" ($a.Parts.Count -and $a.Parts[0].Kind -eq 'step')
    Check "$($a.Id): the category is known" (Get-Category $a.Category)
}
Check 'only programs that WinPE has' (-not (Unknown $en))
foreach ($c in $en) { foreach ($p in $c.Parts) {
    if ($p.Kind -ne 'cmd') { continue }
    # What erases must be marked so.
    if ($p.Text -match '^(del|rmdir|format|clean|bootsect)\b' -or $p.Text -match '^copy /y') { Check "$($c.Id): '$($p.Text)' is marked !" ($p.Mark -eq '!') }
    # What is marked as only looking must be on the list of what only looks.
    if ($p.Mark -eq '$') { Check "$($c.Id): '$($p.Text)' only looks" ($p.Text -match '^(dir|notepad|ping|smartctl|diskpart$|list|select|detail|exit|ipconfig /all$|echo list|\(echo (list|rescan)|fsutil (volume diskfree|dirty query)|chkdsk \S+$|bcdedit .*/enum|manage-bde (-status|-protectors -get)|dism .*/(get-|cleanup-image /scanhealth))') }
} }

# Letters: {W} and {S} are replaced, the names of bcdedit stay.
Check 'letters' ((Set-Letters 'bcdedit /store {S}\BCD /set {default} x {W}\Windows' 'D:' 'T:') -eq 'bcdedit /store T:\BCD /set {default} x D:\Windows')
$txt = ConvertTo-Text $en 'D:' 'T:'
Check 'text: no placeholder left' (-not ($txt | Where-Object { $_ -match '\{[WS]\}' }))
Check 'text: every card is in' (@($txt | Where-Object { $_ -like '--- *' }).Count -eq $en.Count)

# Search: from what one reads on the screen to the right card.
function Hits($cards, $w) { @(Find-Cards $cards $w | ForEach-Object Id) }
foreach ($q in @('0xc000000e', 'bcd'), @('bootmgr missing', 'bootmgr'), @('0x7b', 'inaccessible'), @('48', 'bitlocker'), @('RAW', 'raw'), @('0x800f081f', 'system-files'), @('bootrec', 'bcd'), @('bsod', 'blue-screen'), @('grub', 'order')) {
    foreach ($g in $en, $ita) { Check "search '$($q[0])' finds $($q[1])" ((Hits $g $q[0]) -contains $q[1]) }
}
Check 'search: Italian words' ((Hits $ita 'rotella') -contains 'black-screen' -and (Hits $ita 'schermo blu') -contains 'blue-screen')
Check 'search: every word counts' (-not (Hits $en 'bootmgr zzzz'))
Check 'search: empty shows all' ((Hits $en '').Count -eq $en.Count)

# Faults put in on purpose.
$tmp = [IO.Path]::GetTempFileName(); $good = [IO.File]::ReadAllText($file)
[IO.File]::WriteAllText($tmp, $good)
Check 'an identical copy is read like the original' (@(Read-Guide $tmp $false).Count -eq $en.Count)
[IO.File]::WriteAllText($tmp, $good + "`nde- ein Schritt`n")
$e = ''; try { [void](Read-Guide $tmp $false) } catch { $e = "$_" }
Check 'a line that is not understood stops with its number' ($e -match 'line \d+: not understood')
[IO.File]::WriteAllText($tmp, $good + "`n+ bootrec /fixmbr`n")
Check 'a program WinPE does not have is found' ((Unknown @(Read-Guide $tmp $false)) -contains 'bootrec')
Remove-Item $tmp

$err = $null; [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $dir 'first-aid.ps1'), [ref]$null, [ref]$err)
Check 'first-aid.ps1 parses' (-not $err)
$b = [IO.File]::ReadAllBytes((Join-Path $dir 'first-aid.ps1'))
Check 'first-aid.ps1 has the BOM' ($b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)

Write-Host "$($script:checks - $script:failed) of $($script:checks) checks passed"
if ($script:failed) { exit 1 }
