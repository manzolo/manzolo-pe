# Manzolo PE: no network? Load the network drivers of the Windows installed on this PC.
# WinPE carries few drivers. The ones this PC needs are already on its disk, in the driver store of its Windows
# (Windows\System32\DriverStore\FileRepository): this loads the network ones into WinPE, in RAM. Nothing is
# written on the disk. A folder of .inf drivers (a stick, a download) works too: -From D:\drivers
# Wi-Fi: the driver loads, but WinPE has no Wi-Fi service: only a cable (or a USB Ethernet adapter) gives a network.
param([string]$From, [string]$Lang = $env:MANZOLO_PE_LANG)
$ErrorActionPreference = 'Continue'
if (-not $Lang -and (Test-Path 'X:\ManzoloPE\lang.txt')) { $Lang = (Get-Content 'X:\ManzoloPE\lang.txt' -TotalCount 1) }
$it = "$Lang" -like 'it*'
function L($en, $itx) { if ($it) { $itx } else { $en } }
function Say($m, $color) { if ($color) { Write-Host $m -ForegroundColor $color } else { Write-Host $m } }
function Get-Adapters { @(Get-CimInstance Win32_NetworkAdapter | Where-Object { $_.PhysicalAdapter -or $_.NetConnectionID }) }

Say (L 'NETWORK DRIVERS FROM THE WINDOWS OF THIS PC' 'DRIVER DI RETE DAL WINDOWS DI QUESTO PC') Cyan
Say ''
$mount = Join-Path $PSScriptRoot 'mount-data.ps1'
if (Test-Path $mount) { & $mount -Quiet }

$stores = @()
if ($From) { $stores = @($From) }
else {
    foreach ($d in @(Get-CimInstance Win32_LogicalDisk | Where-Object { $_.DeviceID -ne 'X:' -and $_.Size } | ForEach-Object DeviceID)) {
        $s = "$d\Windows\System32\DriverStore\FileRepository"
        if (Test-Path $s) { $stores += $s }
    }
}
if (-not $stores) {
    Say (L 'No Windows found on the disks of this PC (a BitLocker drive must be unlocked first).' 'Nessun Windows trovato sui dischi di questo PC (un disco BitLocker va prima sbloccato).') Yellow
    Say (L 'With a folder of drivers on a stick:  load-network-drivers.cmd D:\drivers' 'Con una cartella di driver su una chiavetta:  load-network-drivers.cmd D:\drivers')
    exit 2
}
$before = @(Get-Adapters)
$infs = @()
foreach ($s in $stores) {
    Say ((L 'Looking in {0} ...' 'Cerco in {0} ...') -f $s)
    foreach ($f in @(Get-ChildItem $s -Recurse -Filter *.inf -ErrorAction SilentlyContinue)) {
        # Only the network class: {4d36e972-e325-11ce-bfc1-08002be10318}. Not the virtual ones (VPN, Hyper-V, VirtualBox).
        $head = Get-Content $f.FullName -TotalCount 60 -ErrorAction SilentlyContinue
        if (-not ($head -match '4d36e972-e325-11ce-bfc1-08002be10318')) { continue }
        if ($f.Name -match '^(net(vsc|vf|sstp|pptp|l2tp|ike|pppoe|rasa|tun|loop|avpn|vwifi|vwwan|wlan92de)|vbox|vmnet|tap|wintun|wireguard|ndisimplat|rtcx21)') { continue }
        $infs += $f
    }
}
if (-not $infs) { Say (L 'No network drivers found there.' 'Nessun driver di rete trovato.') Yellow; exit 2 }
Say ((L '{0} network drivers found: loading them (those that are not for this PC are simply ignored).' '{0} driver di rete trovati: li carico (quelli che non sono per questo PC vengono ignorati).') -f $infs.Count)
$ok = 0
foreach ($f in $infs) {
    $out = & drvload.exe $f.FullName 2>&1
    if ($LASTEXITCODE -eq 0) { $ok++ }
    Write-Host ("`r  {0,-60}" -f $f.Name) -NoNewline
}
Write-Host ''
Say ((L '{0} of {1} loaded.' '{0} su {1} caricati.') -f $ok, $infs.Count)
Say (L 'Starting the network ...' 'Avvio la rete ...')
& wpeutil.exe InitializeNetwork | Out-Null
Start-Sleep -Seconds 8
$after = @(Get-Adapters)
Say ''
if (-not $after) { Say (L 'Still no network adapter. The driver of this card is not in that Windows either.' 'Ancora nessuna scheda di rete. Il driver di questa scheda non c''è nemmeno in quel Windows.') Red; exit 1 }
foreach ($a in $after) {
    $cfg = Get-CimInstance Win32_NetworkAdapterConfiguration | Where-Object { $_.Index -eq $a.Index }
    $ip = @($cfg.IPAddress | Where-Object { $_ -match '^\d+\.' -and $_ -notmatch '^169\.254\.' }) -join ', '
    $new = if ($before | Where-Object { $_.PNPDeviceID -eq $a.PNPDeviceID }) { '' } else { L ' (new)' ' (nuova)' }
    $wifi = $a.Name -match 'Wi-?Fi|Wireless|WLAN|802\.11'
    $state = if ($ip) { $ip } elseif ($wifi) { L 'Wi-Fi: WinPE cannot connect to a wireless network' 'Wi-Fi: WinPE non sa collegarsi a una rete senza fili' } else { L 'no address: is the cable plugged in?' 'nessun indirizzo: il cavo è collegato?' }
    Say ("  {0}{1}: {2}" -f $a.Name, $new, $state) $(if ($ip) { 'Green' } elseif ($wifi) { 'DarkGray' } else { 'Yellow' })
}
if (@($after | Where-Object { $_ }) -and -not (Get-CimInstance Win32_NetworkAdapterConfiguration | Where-Object { $_.IPAddress -match '^(?!169\.254\.)\d+\.' })) { exit 1 }
exit 0
