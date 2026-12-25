# Guided installer for the Everyone firmware on a Quansheng UV-K5, UV-K5(8) or UV-K6.
# Backs up the radio, flashes it, then loads the channels and settings from SETTINGS.txt.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$inv = [Globalization.CultureInfo]::InvariantCulture
$FirmwareSha = 'b6ffb7ea1addec37586a2e91652f8aaa97a10b2c636e19811145c2fa009af6f6'
$key = [byte[]](0x16,0x6C,0x14,0xE6,0x2E,0x91,0x0D,0x40,0x21,0x35,0xD5,0x40,0x13,0x03,0xE9,0x80)
$stamp = [byte[]](0x6A,0x39,0x57,0x64)
$fwKey = [byte[]](
    0x47,0x22,0xC0,0x52,0x5D,0x57,0x48,0x94,0xB1,0x60,0x60,0xDB,0x6F,0xE3,0x4C,0x7C,0xD8,0x4A,0xD6,0x8B,0x30,0xEC,0x25,0xE0,0x4C,0xD9,0x00,0x7F,0xBF,0xE3,0x54,0x05,
    0xE9,0x3A,0x97,0x6B,0xB0,0x6E,0x0C,0xFB,0xB1,0x1A,0xE2,0xC9,0xC1,0x56,0x47,0xE9,0xBA,0xF1,0x42,0xB6,0x67,0x5F,0x0F,0x96,0xF7,0xC9,0x3C,0x84,0x1B,0x26,0xE1,0x4E,
    0x3B,0x6F,0x66,0xE6,0xA0,0x6A,0xB0,0xBF,0xC6,0xA5,0x70,0x3A,0xBA,0x18,0x9E,0x27,0x1A,0x53,0x5B,0x71,0xB1,0x94,0x1E,0x18,0xF2,0xD6,0x81,0x02,0x22,0xFD,0x5A,0x28,
    0x91,0xDB,0xBA,0x5D,0x64,0xC6,0xFE,0x86,0x83,0x9C,0x50,0x1C,0x73,0x03,0x11,0xD6,0xAF,0x30,0xF4,0x2C,0x77,0xB2,0x7D,0xBB,0x3F,0x29,0x28,0x57,0x22,0xD6,0x92,0x8B)


# ---------- settings ----------
$Defaults = [ordered]@{
    NAME = ''; SECOND_LINE = ''; START_SCREEN = $true; TRANSMIT_HAM = $false; HIGH_POWER = $false
    HAM = $true; SPACE_STATION = $true; HF = $true; CB = $true; GMRS_FRS = $true; MURS = $true; MARINE = $true
    AIRCRAFT = $true; WEATHER = $true; POLICE_FIRE = $true; KEEP_MY_CHANNELS = $false
    SHOW_NAMES = $true; SCAN_SPEED = 'FAST'; LOGIN = $false; LOGIN_CODE = ''
}
function Read-Settings([string]$path) {
    $cfg = [ordered]@{}; foreach ($k in $Defaults.Keys) { $cfg[$k] = $Defaults[$k] }
    $n = 0
    foreach ($line in [IO.File]::ReadAllLines($path)) {
        $n++; $line = $line.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        $p = $line.IndexOf('=')
        if ($p -lt 1) { throw "SETTINGS.txt line ${n}: '$line' needs an = sign." }
        $k = $line.Substring(0, $p).Trim().ToUpper(); $v = $line.Substring($p + 1).Trim()
        if (-not $Defaults.Contains($k)) { throw "SETTINGS.txt line ${n}: '$k' is not a setting." }
        if ($Defaults[$k] -is [bool]) {
            if ($v -notin 'true', 'false') { throw "SETTINGS.txt line ${n}: $k must be true or false, not '$v'." }
            $cfg[$k] = $v -eq 'true'
        } else { $cfg[$k] = $v }
    }
    if ($cfg.NAME -notmatch '^[ -~]{0,8}$') { throw 'SETTINGS.txt: NAME can have up to 8 plain letters, numbers or spaces.' }
    if ($cfg.SECOND_LINE -notmatch '^[ -~]{0,12}$') { throw 'SETTINGS.txt: SECOND_LINE can have up to 12 plain letters, numbers or spaces.' }
    $cfg.SCAN_SPEED = $cfg.SCAN_SPEED.ToUpper()
    if ($cfg.SCAN_SPEED -notin 'NORMAL', 'FAST', 'TURBO') { throw 'SETTINGS.txt: SCAN_SPEED must be NORMAL, FAST or TURBO.' }
    if ($cfg.LOGIN -and $cfg.LOGIN_CODE -notmatch '^[0-9]{6}$') { throw 'SETTINGS.txt: LOGIN is true, so LOGIN_CODE needs exactly 6 digits.' }
    return $cfg
}

# ---------- channels ----------
function Get-Group($r) {
    switch -Regex ($r.Name) {
        '^ISS ' { return 'SPACE_STATION' } '^NOAA ' { return 'WEATHER' } '^(AIR|MIL) ' { if ($r.Comment -notlike 'Public safety*') { return 'AIRCRAFT' } }
        '^MAR ' { return 'MARINE' } '^MURS ' { return 'MURS' } '^FRS ' { return 'GMRS_FRS' } '^CB \d+$' { return 'CB' }
    }
    if ($r.Comment -like 'Public safety*') { return 'POLICE_FIRE' }
    if ($r.Comment -match '^Listen only; (HF|10 m|time signal)') { return 'HF' }
    return 'HAM'
}
# returns the 8 KB image plus the number of channels and the first channel
function New-ChannelImage([string]$csv, $cfg) {
    $img = New-Object byte[] 0x2000
    foreach ($a in $ChannelAreas) { for ($i = $a[0]; $i -lt $a[0] + $a[1]; $i++) { $img[$i] = 0xFF } }
    $steps = @{ '2.50' = 0; '5.00' = 1; '6.25' = 2; '12.50' = 4 }
    $mods = @{ 'FM' = @(0,0); 'NFM' = @(0,1); 'AM' = @(1,0); 'USB' = @(2,1) }
    $tones = @{ '67.0' = 0; '88.5' = 8 }   # entries in CTCSS_Options
    $count = 0; $first = -1
    foreach ($r in @(Import-Csv $csv)) {
        $g = Get-Group $r
        if (-not $cfg[$g]) { continue }
        $c = [int]$r.Location - 1
        if ($c -lt 0 -or $c -gt 199 -or $r.Name.Length -gt 10 -or -not $steps.ContainsKey($r.TStep) -or -not $mods.ContainsKey($r.Mode)) { throw "Channel list row $($r.Location) is wrong." }
        $f = [uint32][Math]::Round([decimal]::Parse($r.Frequency, $inv) * 100000)
        $o = [uint32][Math]::Round([decimal]::Parse($r.Offset, $inv) * 100000)
        $dir = switch ($r.Duplex) { '' { 0 } '+' { 1 } '-' { 2 } default { throw "Channel list row $($r.Location) is wrong." } }
        $tone = $r.Tone -eq 'Tone'
        if ($tone -and -not $tones.ContainsKey($r.rToneFreq)) { throw "Channel list row $($r.Location) is wrong." }
        $p = $c * 16; $m = $mods[$r.Mode]
        [Array]::Copy([BitConverter]::GetBytes($f), 0, $img, $p, 4)
        [Array]::Copy([BitConverter]::GetBytes($o), 0, $img, $p + 4, 4)
        $img[$p + 8] = 0
        $img[$p + 9] = if ($tone) { $tones[$r.rToneFreq] } else { 0 }
        $img[$p + 10] = if ($tone) { 0x10 } else { 0 }
        $img[$p + 11] = ($m[0] * 16) -bor $dir
        $pwr = if (-not $r.Power -or -not $cfg.TRANSMIT_HAM) { 1 } elseif ($cfg.HIGH_POWER) { 7 } else { 5 }
        $img[$p + 12] = 0x40 -bor ($pwr * 4) -bor ($m[1] * 2)
        $img[$p + 13] = 0; $img[$p + 14] = $steps[$r.TStep]; $img[$p + 15] = 0
        $band = if ($f -lt 10800000) { 0 } elseif ($f -lt 13700000) { 1 } elseif ($f -lt 17400000) { 2 } elseif ($f -lt 35000000) { 3 } elseif ($f -lt 40000000) { 4 } elseif ($f -lt 47000000) { 5 } else { 6 }
        # scan lists: 1 = ham and space station, 2 = police, fire, aircraft, marine, 3 = the rest; weather never stops, so it is in none
        $scan = switch ($g) { 'WEATHER' { 0 } 'SPACE_STATION' { 0x20 } 'HAM' { if ($r.Power) { 0x20 } else { 0x80 } } 'POLICE_FIRE' { 0x40 } 'AIRCRAFT' { 0x40 } 'MARINE' { 0x40 } default { 0x80 } }
        $img[0x0D60 + $c] = $band -bor $scan
        for ($i = 0; $i -lt 16; $i++) { $img[0x0F50 + $p + $i] = 0 }
        $nm = [Text.Encoding]::ASCII.GetBytes($r.Name); [Array]::Copy($nm, 0, $img, 0x0F50 + $p, $nm.Length)
        $count++; if ($first -lt 0 -or $c -lt $first) { $first = $c }
    }
    if (-not $count) { throw 'SETTINGS.txt: turn on at least one channel group, or set KEEP_MY_CHANNELS = true.' }
    return @{ Image = $img; Count = $count; First = $first }
}
# channels, channel attributes, channel names. Nothing here is ever at 1E00 or above, where the calibration is.
$ChannelAreas = @(@(0x0000,0x0C80), @(0x0D60,0x00C8), @(0x0F50,0x0C80))

# ---------- cable ----------
$crcTab = New-Object int[] 256
for ($n = 0; $n -lt 256; $n++) { $c = $n * 256; for ($j = 0; $j -lt 8; $j++) { if ($c -band 0x8000) { $c = (($c * 2) -bxor 0x1021) -band 0xFFFF } else { $c = ($c * 2) -band 0xFFFF } }; $crcTab[$n] = $c }
function Get-Crc([byte[]]$d, [int]$len) { $c = 0; for ($i = 0; $i -lt $len; $i++) { $c = $crcTab[($c -shr 8) -bxor $d[$i]] -bxor (($c -band 0xFF) * 256) }; return $c }
function New-Packet([byte[]]$payload) {
    $n = $payload.Length; $crc = Get-Crc $payload $n
    $pkt = New-Object byte[] ($n + 8)
    $pkt[0] = 0xAB; $pkt[1] = 0xCD; $pkt[2] = $n -band 0xFF; $pkt[3] = $n -shr 8
    [Array]::Copy($payload, 0, $pkt, 4, $n)
    $pkt[4 + $n] = $crc -band 0xFF; $pkt[5 + $n] = $crc -shr 8
    for ($i = 0; $i -lt $n + 2; $i++) { $pkt[4 + $i] = $pkt[4 + $i] -bxor $key[$i % 16] }
    $pkt[6 + $n] = 0xDC; $pkt[7 + $n] = 0xBA
    return ,$pkt
}
function Send-Packet([byte[]]$payload) { $p = New-Packet $payload; $sp.Write($p, 0, $p.Length) }
function Read-Exact([int]$n) { $buf = New-Object byte[] $n; $got = 0; while ($got -lt $n) { $got += $sp.Read($buf, $got, $n - $got) }; return ,$buf }
# waits for a packet with one of these command bytes and skips the others
function Wait-Packet([int[]]$ids, [int]$ms) {
    $t = [Diagnostics.Stopwatch]::StartNew(); $prev = 0
    while ($t.ElapsedMilliseconds -lt $ms) {
        try {
            $b = $sp.ReadByte()
            if ($prev -eq 0xAB -and $b -eq 0xCD) {
                $prev = 0
                $h = Read-Exact 2; $size = $h[0] + 256 * $h[1]
                if ($size -lt 4 -or $size -gt 300) { continue }
                $body = Read-Exact ($size + 4)
                if ($body[$size + 2] -ne 0xDC -or $body[$size + 3] -ne 0xBA) { continue }
                $out = New-Object byte[] $size
                for ($i = 0; $i -lt $size; $i++) { $out[$i] = $body[$i] -bxor $key[$i % 16] }
                if ($out[1] -eq 5 -and $ids -contains $out[0]) { return ,$out }
            } else { $prev = $b }
        } catch [TimeoutException] { $prev = 0 }
    }
    return $null
}
function Get-Text([byte[]]$d, [int]$at, [int]$len) { if ($d.Length -le $at) { return '' }; return ([Text.Encoding]::ASCII.GetString($d, $at, [Math]::Min($len, $d.Length - $at)) -replace '[^\x20-\x7E].*$', '') }
# 'flash' = flashing mode, 'normal' = running, 'none' = no answer
function Get-RadioState {
    $sp.DiscardInBuffer()
    $b = Wait-Packet 0x18 900
    if ($b) { return @{ Mode = 'flash'; Version = (Get-Text $b 0x14 12) } }
    Send-Packet ([byte[]](0x14,0x05,0x04,0x00) + $stamp)
    $r = Wait-Packet 0x15 900
    if ($r) { return @{ Mode = 'normal'; Version = (Get-Text $r 4 16); Locked = ($r.Length -gt 20 -and $r[20] -ne 0) } }
    return @{ Mode = 'none'; Version = '' }
}
function Request([byte[]]$d, [int]$id, [int]$off) {
    for ($try = 1; $try -le 4; $try++) {
        $sp.DiscardInBuffer(); Send-Packet $d
        $r = Wait-Packet $id 1500
        if ($r -and ($r[4] + 256 * $r[5]) -eq $off) { return ,$r }
    }
    throw 'The radio stopped answering. Check that the cable is pushed in all the way, then run INSTALL again.'
}
function Read-Radio([int]$off, [int]$n) {
    $r = Request ([byte[]](0x1B,0x05,0x08,0x00,[byte]($off -band 0xFF),[byte]($off -shr 8),[byte]$n,0x00) + $stamp) 0x1C $off
    if ($r.Length -lt 8 + $n) { throw 'The radio sent an incomplete answer.' }
    return ,([byte[]]$r[8..(7 + $n)])
}
function Read-All { $all = New-Object byte[] 0x2000; for ($o = 0; $o -lt 0x2000; $o += 128) { [Array]::Copy((Read-Radio $o 128), 0, $all, $o, 128) }; return ,$all }
function Write-Radio([int]$off, [byte[]]$data) {
    if ($off % 8 -or $data.Length % 8 -or $data.Length -gt 128 -or $off + $data.Length -gt 0x1BD0) { throw 'Refusing to write outside the settings area.' }
    $len = $data.Length + 8
    [void](Request ([byte[]](0x1D,0x05,[byte]($len -band 0xFF),[byte]($len -shr 8),[byte]($off -band 0xFF),[byte]($off -shr 8),[byte]$data.Length,0x01) + $stamp + $data) 0x1E $off)
}
function Test-Same([byte[]]$a, [byte[]]$b) { return [Convert]::ToBase64String($a) -eq [Convert]::ToBase64String($b) }

# ---------- screen and port (replaced in tests) ----------
function Say([string]$t, [string]$color = 'Gray') { Write-Host $t -ForegroundColor $color }
function Ask([string]$t) { Write-Host ''; return (Read-Host $t) }
function Open-Port([string]$name) {
    $p = New-Object System.IO.Ports.SerialPort $name, 38400, 'None', 8, 'One'
    $p.ReadTimeout = 300; $p.WriteTimeout = 2000; $p.Open(); return $p
}
function Get-UsbPorts {
    @(Get-CimInstance Win32_PnPEntity -Filter "Name LIKE '%(COM%'" | Where-Object { $_.PNPDeviceID -match '^(USB|FTDIBUS)' -and $_.Name -match '\((COM\d+)\)' } |
        ForEach-Object { [pscustomobject]@{ Port = ([regex]::Match($_.Name, '\((COM\d+)\)').Groups[1].Value); Name = $_.Name } })
}
function Find-Port {
    while ($true) {
        $ports = @(Get-UsbPorts)
        if ($ports.Count -eq 1) { return $ports[0].Port }
        if ($ports.Count -gt 1) {
            Say 'I found more than one USB cable:' Yellow
            $ports | ForEach-Object { Say "  $($_.Port)  $($_.Name)" }
            $a = (Ask 'Type the one for the radio, for example COM3').Trim().ToUpper()
            if ($ports.Port -contains $a) { return $a }
            continue
        }
        Say "I can't find the programming cable." Yellow
        Say '  - Plug the USB end into the computer, or try another USB port.'
        Say '  - If it still is not found, the cable driver is missing. See "Cable not found" in READ ME.'
        [void](Ask 'Press Enter to look again')
    }
}
function Wait-Radio([string]$mode, [string[]]$steps) {
    while ($true) {
        Say ''; $i = 1; foreach ($s in $steps) { Say "  $i. $s" White; $i++ }
        [void](Ask 'Press Enter when you have done this')
        for ($k = 0; $k -lt 5; $k++) {
            $st = Get-RadioState
            if ($st.Mode -eq $mode) { return $st }
        }
        if ($st.Mode -eq 'flash') { Say 'The radio is in flashing mode (blank screen). Turn it off, then on again WITHOUT holding the talk button.' Yellow }
        elseif ($st.Mode -eq 'normal') { Say 'The radio is on normally, not in flashing mode. Hold the talk button WHILE you turn it on.' Yellow }
        else { Say 'The radio is not answering. Push the plug in firmly until it clicks; it is usually not in all the way.' Yellow }
        Say "Let's try that again."
    }
}

# ---------- steps ----------
function Get-Firmware([string]$file) {
    $enc = [IO.File]::ReadAllBytes($file); $n = $enc.Length - 2
    if ((Get-Crc $enc $n) -ne ($enc[$n] + 256 * $enc[$n + 1])) { throw 'The firmware file is damaged. Get a fresh copy of the zip.' }
    $dec = New-Object byte[] $n
    for ($i = 0; $i -lt $n; $i++) { $dec[$i] = $enc[$i] -bxor $fwKey[$i % 128] }
    $fw = New-Object byte[] ($n - 16)
    [Array]::Copy($dec, 0, $fw, 0, 0x2000); [Array]::Copy($dec, 0x2010, $fw, 0x2000, $n - 0x2010)
    $sha = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($fw)).Replace('-', '').ToLower()
    if ($sha -ne $FirmwareSha -or $fw.Length -gt 0xEFFF) { throw 'The firmware file is not the expected one. Get a fresh copy of the zip.' }
    $final = ($fw.Length + 0xFF) -band 0xFF00
    $packets = New-Object System.Collections.Generic.List[byte[]]
    for ($a = 0; $a -lt $fw.Length; $a += 0x100) {
        $cmd = New-Object byte[] 0x110
        [Array]::Copy([byte[]](0x19,0x05,0x0C,0x01,0x8A,0x8D,0x9F,0x1D,($a -shr 8),0,($final -shr 8),0,0x01,0,0,0), $cmd, 16)
        [Array]::Copy($fw, $a, $cmd, 16, [Math]::Min(0x100, $fw.Length - $a))
        $packets.Add((New-Packet $cmd))
    }
    return @{ Version = [byte[]]$dec[0x2000..0x200F]; Packets = $packets }
}
function Save-Backup {
    Say 'Saving a backup of your radio...'
    $a = Read-All; $b = Read-All
    if (-not (Test-Same $a $b)) { throw 'The backup did not read the same twice. Push the cable in firmly and run INSTALL again. Nothing was changed.' }
    $dir = Join-Path $root 'backups'; [void](New-Item -ItemType Directory -Force $dir)
    $file = Join-Path $dir ('radio-backup-{0:yyyyMMdd-HHmmss}.bin' -f (Get-Date))
    [IO.File]::WriteAllBytes($file, $a)
    Say "Backup saved: $file" Green
    return ,$a
}
function Install-Firmware($fw, [string]$bootVersion) {
    # 7.x and others belong to newer radios (UV-K5 V3, UV-K1) with a different chip
    if ($bootVersion -notmatch '^[2-5]\.\d\d\.') { throw "This radio reports loader version '$bootVersion'. It is not a model this firmware is made for, so nothing was changed." }
    Say 'Installing. Do NOT touch the radio or the cable.' Yellow
    Send-Packet ([byte[]](0x30,0x05,0x10,0x00) + $fw.Version)
    if (-not (Wait-Packet 0x18 2000)) { throw 'The radio stopped answering before anything was changed. Run INSTALL again.' }
    $total = $fw.Packets.Count
    for ($k = 0; $k -lt $total; $k++) {
        $r = $null
        for ($try = 1; $try -le 3 -and -not $r; $try++) { $sp.DiscardInBuffer(); $sp.Write($fw.Packets[$k], 0, $fw.Packets[$k].Length); $r = Wait-Packet 0x1A 3000 }
        if (-not $r) { throw 'The installation stopped part way. The radio is not broken: run INSTALL again and choose 2.' }
        Write-Progress -Activity 'Installing firmware' -Status "$($k + 1) of $total" -PercentComplete (100 * ($k + 1) / $total)
    }
    Write-Progress -Activity 'Installing firmware' -Completed
    Say 'Firmware installed.' Green
}
function Set-Bytes([int]$off, [hashtable]$changes) { $b = Read-Radio $off 8; foreach ($i in $changes.Keys) { $b[$i] = $changes[$i] }; Write-Radio $off $b; $expected[$off] = $b }
function Install-Settings($cfg, $ch) {
    $calibration = Read-Radio 0x1E00 128; $calibration += Read-Radio 0x1E80 128; $calibration += Read-Radio 0x1F00 128; $calibration += Read-Radio 0x1F80 112
    $script:expected = @{}
    # the transmit limit goes first: 0 = US ham bands only, 6 = transmit off (6 is off in every version of this firmware)
    Set-Bytes 0x0F40 @{ 0 = $(if ($cfg.TRANSMIT_HAM) { 0 } else { 6 }) }
    if ($ch) {
        Say 'Loading channels...'
        foreach ($a in $ChannelAreas) {
            for ($o = $a[0]; $o -lt $a[0] + $a[1]; $o += 128) {
                $n = [Math]::Min(128, $a[0] + $a[1] - $o); $d = [byte[]]$ch.Image[$o..($o + $n - 1)]
                Write-Radio $o $d; $expected[$o] = $d
            }
        }
        Set-Bytes 0x0E80 @{ 0 = $ch.First; 1 = $ch.First; 3 = $ch.First; 4 = $ch.First }   # start on the first channel
    }
    Say 'Loading settings...'
    $speed = @{ NORMAL = 0; FAST = 1; TURBO = 2 }[$cfg.SCAN_SPEED]
    $old = (Read-Radio 0x0E78 8)[6]
    Set-Bytes 0x0E78 @{ 1 = $(if ($cfg.SHOW_NAMES) { 2 } else { 3 }); 6 = (($old -band 0xE7) -bor ($speed * 8)) }
    Set-Bytes 0x0E90 @{ 7 = $(if ($cfg.START_SCREEN) { 0 } else { 5 }) }
    $txt = New-Object byte[] 32
    $l = [Text.Encoding]::ASCII.GetBytes($cfg.NAME); [Array]::Copy($l, 0, $txt, 0, $l.Length)
    $l = [Text.Encoding]::ASCII.GetBytes($cfg.SECOND_LINE); [Array]::Copy($l, 0, $txt, 16, $l.Length)
    Write-Radio 0x0EB0 $txt; $expected[0x0EB0] = $txt
    $code = [byte[]](0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF,0xFF)
    if ($cfg.LOGIN) { [Array]::Copy([BitConverter]::GetBytes([uint32]$cfg.LOGIN_CODE), $code, 4) }
    Write-Radio 0x0E98 $code; $expected[0x0E98] = $code

    Say 'Checking everything...'
    foreach ($o in $expected.Keys) { if (-not (Test-Same (Read-Radio $o $expected[$o].Length) $expected[$o])) { throw 'A check did not match. Run INSTALL again and choose 3.' } }
    $after = Read-Radio 0x1E00 128; $after += Read-Radio 0x1E80 128; $after += Read-Radio 0x1F00 128; $after += Read-Radio 0x1F80 112
    if (-not (Test-Same $calibration $after)) { throw 'The calibration changed. Stop here and send the backups folder to the person who gave you this.' }
    Send-Packet ([byte[]](0xDD,0x05,0x00,0x00))   # restart the radio
}

function Invoke-Install {
    Say '=== UV-K5 / UV-K6 installer ===' Cyan
    $cfg = Read-Settings (Join-Path $root 'SETTINGS.txt')
    $ch = if ($cfg.KEEP_MY_CHANNELS) { $null } else { New-ChannelImage (Join-Path $root 'files\channels.csv') $cfg }
    $fw = Get-Firmware (Join-Path $root 'files\firmware.bin')
    Say "Name: $($cfg.NAME)"
    Say ('Transmit: ' + $(if ($cfg.TRANSMIT_HAM) { 'ON, ham bands 144-148 and 420-450 MHz only, ' + $(if ($cfg.HIGH_POWER) { '5 watts' } else { 'about 1 watt' }) } else { 'OFF, listen only' }))
    Say ('Channels: ' + $(if ($ch) { "$($ch.Count)  (these replace the channels on the radio)" } else { 'keep the ones on the radio' }))
    Say ('Login code: ' + $(if ($cfg.LOGIN) { 'ON, ' + $cfg.LOGIN_CODE } else { 'off' }))
    Say ''; Say 'Not right? Close this window, change SETTINGS.txt, and start again.'
    Say 'Only for the Quansheng UV-K5, UV-K5(8) and UV-K6. NOT for the UV-K5 V3 or the UV-K1.' Yellow
    Say ''; Say '  1 = Install everything (first time)' White
    Say '  2 = Try again after an installation that stopped (blank screen)' White
    Say '  3 = Only change settings, name and channels' White
    do { $choice = (Ask 'Type 1, 2 or 3 and press Enter').Trim() } until ($choice -in '1', '2', '3')
    if ($cfg.TRANSMIT_HAM -and (Ask 'Transmit is on. Do you have a ham licence? Type yes or no').Trim() -notin 'yes', 'y') {
        Say 'No problem. Set TRANSMIT_HAM = false in SETTINGS.txt and start again. Nothing was changed.' Yellow; return
    }
    $script:sp = Open-Port (Find-Port)
    try {
        $on = @('Turn the radio ON normally. If a start screen shows, press any button.', 'Push the cable into the side of the radio, all the way in.')
        if ($choice -ne '2') {
            $st = Wait-Radio 'normal' $on
            Say "Radio found: $($st.Version)" Green
            if ($st.Locked) { throw 'This radio is locked with its own key, so it cannot be backed up. Nothing was changed.' }
            if ($choice -eq '3' -and $st.Version -notlike 'F4HWN*') { throw 'This radio does not have the new firmware yet. Start again and choose 1.' }
            [void](Save-Backup)
        }
        if ($choice -ne '3') {
            $st = Wait-Radio 'flash' @('Turn the radio OFF.', 'Hold the big talk button and keep holding it while you turn the radio ON.', 'Let go. The light is on and the screen is blank. That is right!', 'Check that the cable is still in all the way.')
            Install-Firmware $fw $st.Version
            $st = Wait-Radio 'normal' @('Turn the radio OFF, then ON again without holding anything.', 'If a start screen shows, press any button.', 'Check that the cable is still in all the way.')
            if ($st.Version -notlike 'F4HWN*') { throw 'The new firmware did not start. Run INSTALL again and choose 2.' }
        }
        Install-Settings $cfg $ch
        Say ''; Say 'ALL DONE! Turn the radio off, unplug the cable, and turn it on.' Green
        Say 'Press any button to close the start screen. READ ME explains the buttons.'
    } finally { $sp.Close() }
}

if ($MyInvocation.InvocationName -ne '.') {
    try { Invoke-Install } catch { Say ''; Say "STOPPED: $($_.Exception.Message)" Red; exit 1 }
}
