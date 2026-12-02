# Boot iOS 27.2 on the Pixel 4a from Windows (HakiOS). Nothing is flashed: a reboot gives the phone back to Android.
#
#   .\boot.ps1 ["extra boot-args"]      an extra argument replaces the default of the same name
#
# Phone in its bootloader (hold volume down + power), connected by USB. Lock screen about 90 s later.
# To boot again: hold power until the phone is off, start it into the bootloader, run this again.
# The kernel's log, any time: .\platform-tools\fastboot -s xnuloader oem log; .\platform-tools\fastboot -s xnuloader get_staged log.txt
param([string]$Extra = "")
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$fb = Join-Path $here "platform-tools\fastboot.exe"
foreach ($f in "kernel", "dsuboot.apfs", "boot26.img", "bootargs.txt") {
    if (-not (Test-Path (Join-Path $here $f))) { throw "boot.ps1: $f is missing" }
}
# (fastboot writes to stderr: under "Stop", Windows PowerShell 5.1 would make that an error)
function Fb { param([string[]]$a) $ErrorActionPreference = "Continue"; $o = & $fb @a 2>&1 | ForEach-Object { "$_" } | Out-String; return $o }
function Devices { (Fb @("devices")) -split "`r?`n" | Where-Object { $_ -match "\tfastboot" } | ForEach-Object { ($_ -split "\t")[0] } }

$args1 = ((Get-Content (Join-Path $here "bootargs.txt") -Raw) -replace "\s+", " ").Trim()
foreach ($e in ($Extra -split " " | Where-Object { $_ })) {
    $name = ($e -split "=")[0]
    $args1 = ((" $args1 ") -replace " $([regex]::Escape($name))=[^ ]*", "").Trim()
}

$devs = @(Devices)
if ($devs -notcontains "xnuloader") {
    Write-Host "waiting for the phone's bootloader (volume down + power)..."
    while (@(Devices | Where-Object { $_ -ne "xnuloader" }).Count -lt 1) { Start-Sleep 1 }
    $phones = @(Devices | Where-Object { $_ -ne "xnuloader" })
    if ($phones.Count -ne 1) { throw "boot.ps1: more than one phone in fastboot" }
    $phone = $phones[0]
    if ((Fb @("-s", $phone, "getvar", "product")) -notmatch "product:\s*sunfish") { throw "boot.ps1: that is not a Pixel 4a" }
    # every `fastboot boot` spends one of the active slot's boot tries: setting the same slot active refills them
    if ((Fb @("-s", $phone, "getvar", "current-slot")) -match "current-slot:\s*(\S+)") { Fb @("-s", $phone, "set_active", $Matches[1]) | Out-Null }
    Write-Host "starting the loader (U-Boot + HakiOS loader, from RAM)..."
    & $fb -s $phone boot (Join-Path $here "boot26.img")
    for ($i = 0; $i -lt 30 -and (@(Devices) -notcontains "xnuloader"); $i++) { Start-Sleep 2 }
    if (@(Devices) -notcontains "xnuloader") {
        throw "boot.ps1: the loader did not show up on USB. If Device Manager shows an unknown 'USB download gadget', install a driver for it (README.txt), then hold power to restart the phone and try again"
    }
} elseif ((Fb @("-s", "xnuloader", "getvar", "result")) -notmatch "result: (returned|none|\r?\n)") {
    # a loader whose kernel is still running: stop it first
    Fb @("-s", "xnuloader", "oem", "stop") | Out-Null
    for ($i = 0; $i -lt 30; $i++) { if ((Fb @("-s", "xnuloader", "getvar", "result")) -match "returned") { break }; Start-Sleep 2 }
}

# the payload (the loader's "XNUP" format, as mkpayload.py writes it): kernel, RAM disk, boot arguments, "usb"
$up = 20
$secsFile = Join-Path $here ".stage_secs"
if (Test-Path $secsFile) { $up = [int](Get-Content $secsFile) }
$epoch = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + $up + 2
$cmdline = "$args1 $Extra epoch=$epoch"
$ms = New-Object System.IO.MemoryStream
$bw = New-Object System.IO.BinaryWriter($ms)
function Add-Entry([string]$name, [byte[]]$data) {
    $n = New-Object byte[] 16
    $nb = [Text.Encoding]::ASCII.GetBytes($name); [Array]::Copy($nb, $n, $nb.Length)
    $bw.Write($n); $bw.Write([uint32]$data.Length); $bw.Write([uint32]0); $bw.Write($data)
    $pad = (16 - ($data.Length % 16)) % 16
    if ($pad) { $bw.Write((New-Object byte[] $pad)) }
}
Add-Entry "kernel" ([IO.File]::ReadAllBytes((Join-Path $here "kernel")))
Add-Entry "ramdisk" ([IO.File]::ReadAllBytes((Join-Path $here "dsuboot.apfs")))
Add-Entry "cmdline" ([Text.Encoding]::ASCII.GetBytes($cmdline + [char]0))
Add-Entry "usb" ([Text.Encoding]::ASCII.GetBytes("1" + [char]0))
$bw.Write((New-Object byte[] 24)); $bw.Flush()
$body = $ms.ToArray()
$payload = Join-Path $here "payload.bin"
$fs = [IO.File]::Create($payload)
$hw = New-Object System.IO.BinaryWriter($fs)
$hw.Write([uint32]0x50554E58); $hw.Write([uint32]$body.Length); $hw.Write($body); $hw.Close()

$t0 = Get-Date
& $fb -s xnuloader stage $payload | Out-Null
[int]((Get-Date) - $t0).TotalSeconds | Set-Content $secsFile
& $fb -s xnuloader oem run | Out-Null
Write-Host "iOS 27 is starting ($(Get-Date -Format T)): lock screen in about 90 s"
Write-Host "the kernel's log, any time: .\platform-tools\fastboot -s xnuloader oem log; .\platform-tools\fastboot -s xnuloader get_staged log.txt"
