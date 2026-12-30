# Manzolo PE: gives a drive letter to the large NTFS partitions that WinPE left without one.
# Without a letter nothing sees them: not the file manager, not "Where is Windows?", not the repair tools.
# The letter lasts for this session only: it is kept in the registry of WinPE (in RAM), nothing is written on the disk.
# Called by startnet.cmd at every start and by find-windows.cmd; -Quiet prints only what it did.
param([switch]$Quiet)
$ErrorActionPreference = 'SilentlyContinue'
$used = @(Get-CimInstance Win32_LogicalDisk | ForEach-Object { $_.DeviceID })
$free = @('C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P', 'Q', 'R', 'U', 'V', 'W', 'Y', 'Z' | Where-Object { $used -notcontains "${_}:" })
$n = 0
foreach ($v in @(Get-CimInstance Win32_Volume | Where-Object { -not $_.DriveLetter -and $_.DriveType -eq 3 -and $_.FileSystem -eq 'NTFS' -and $_.Capacity -ge 16GB } | Sort-Object DeviceID)) {
    if ($n -ge $free.Count) { break }
    $l = "$($free[$n]):"
    cmd.exe /c "mountvol $l $($v.DeviceID)" | Out-Null
    if ($LASTEXITCODE -eq 0) { $n++; Write-Host ("  {0}  {1:N0} GB NTFS {2}: had no drive letter, now it has one (for this session only)" -f $l, ($v.Capacity / 1GB), $v.Label) }
}
if (-not $n -and -not $Quiet) { Write-Host '  Every large NTFS partition already has a drive letter.' }
