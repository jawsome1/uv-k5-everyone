# Runs package/files/install.ps1 against a simulated radio. Never opens a real port.
param([string]$Backup, [string]$Only = '')
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic;
public class FakeRadio {
  static byte[] K={0x16,0x6C,0x14,0xE6,0x2E,0x91,0x0D,0x40,0x21,0x35,0xD5,0x40,0x13,0x03,0xE9,0x80};
  public byte[] Mem; public string Mode="normal", Version="2.01.39", Boot="2.00.06"; public byte[] Flash=new byte[0x10000];
  public int Blocks=0, Writes=0, StopAt=-1, LowestCal=0; public bool Reset=false, Dead=false, CalWrite=false;
  Queue<byte> q=new Queue<byte>();
  static int Crc(byte[] d,int n){int c=0;for(int i=0;i<n;i++){c^=d[i]<<8;for(int j=0;j<8;j++)c=(c&0x8000)!=0?((c<<1)^0x1021)&0xFFFF:(c<<1)&0xFFFF;}return c;}
  void Reply(byte[] p){q.Enqueue(0xAB);q.Enqueue(0xCD);q.Enqueue((byte)p.Length);q.Enqueue((byte)(p.Length>>8));for(int i=0;i<p.Length+2;i++)q.Enqueue((byte)((i<p.Length?p[i]:(byte)0xFF)^K[i%16]));q.Enqueue(0xDC);q.Enqueue(0xBA);}
  void Beacon(){var p=new byte[36];p[0]=0x18;p[1]=5;p[2]=32;for(int i=0;i<Boot.Length;i++)p[0x14+i]=(byte)Boot[i];Reply(p);}
  public void DiscardInBuffer(){q.Clear();} public void Close(){}
  public int ReadByte(){ if(q.Count==0&&Mode=="flash"&&!Dead)Beacon(); if(q.Count==0){System.Threading.Thread.Sleep(20);throw new TimeoutException();} return q.Dequeue(); }
  public int Read(byte[] b,int o,int n){ if(q.Count==0)throw new TimeoutException(); int g=0; while(g<n&&q.Count>0)b[o+g++]=q.Dequeue(); return g; }
  public void Write(byte[] b,int o,int n){
    if(Dead||Mode=="off")return; int len=b[2]+256*b[3]; var d=new byte[len+2]; for(int i=0;i<len+2;i++)d[i]=(byte)(b[4+i]^K[i%16]);
    if(n!=len+8||b[n-2]!=0xDC||b[n-1]!=0xBA||Crc(d,len)!=d[len]+256*d[len+1])throw new Exception("bad packet from installer");
    int id=d[0]+256*d[1];
    if(Mode=="flash"){ if(id==0x519){int a=d[8]*256+d[9]; if(a/256==StopAt){Dead=true;return;} Array.Copy(d,16,Flash,a,256);Blocks++;Reply(new byte[]{0x1A,5,8,0,0x8A,0x8D,0x9F,0x1D,d[8],d[9],0,0});} return; }
    if(id==0x514){var p=new byte[40];p[0]=0x15;p[1]=5;p[2]=36;for(int i=0;i<Version.Length;i++)p[4+i]=(byte)Version[i];Reply(p);}
    else if(id==0x51B){int off=d[4]+256*d[5],s=d[6];var p=new byte[8+s];p[0]=0x1C;p[1]=5;p[4]=d[4];p[5]=d[5];p[6]=d[6];Array.Copy(Mem,off,p,8,s);Reply(p);}
    else if(id==0x51D){int off=d[4]+256*d[5],s=d[6];if(off+s>0x1BD0)CalWrite=true;Array.Copy(d,12,Mem,off,s);Writes++;Reply(new byte[]{0x1E,5,2,0,d[4],d[5]});}
    else if(id==0x5DD)Reset=true; }
}
'@
$pkg = Join-Path (Split-Path $PSScriptRoot -Parent) 'package'
. (Join-Path $pkg 'files\install.ps1')
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('k5test-' + [guid]::NewGuid()); [void](New-Item -ItemType Directory "$tmp\files")
Copy-Item "$pkg\files\channels.csv", "$pkg\files\firmware.bin" "$tmp\files"
$root = $tmp
$blocks = (Get-Firmware "$tmp\files\firmware.bin").Packets.Count
$size = [IO.File]::ReadAllBytes("$tmp\files\firmware.bin").Length - 18   # 16 bytes of version text and a checksum
$base = if ($Backup) { [IO.File]::ReadAllBytes($Backup) } else { $r = New-Object byte[] 0x2000; (New-Object Random 5).NextBytes($r); $r }
$raw = [IO.File]::ReadAllText("$pkg\SETTINGS.txt")
$script:fails = 0; $script:log = ''
function Say([string]$t, [string]$c) { $script:log += "$t`n" }
function Write-Progress {}
function Find-Port { 'FAKE' }
function Open-Port($n) { $script:radio }
function Check([string]$what, [bool]$ok) { if ($ok) { "  pass  $what" } else { $script:fails++; "  FAIL  $what" } }
# answers questions; "do this" prompts move the simulated radio to the mode the step asks for
function Ask([string]$t) {
    if ($t -like 'Type 1*') { return $script:choice }
    if ($t -like '*ham licence*') { return $script:licence }
    if ($script:log -match '(?s).*Hold the big talk button' -and $script:log.LastIndexOf('Hold the big talk') -gt $script:log.LastIndexOf('Firmware installed')) { if ($script:stubborn -gt 0) { $script:stubborn-- } else { $script:radio.Mode = 'flash' } }
    else { $script:radio.Mode = 'normal'; if ($script:radio.Blocks -eq $blocks) { $script:radio.Version = 'F4HWN v4.3' } }
    if (++$script:asks -gt 12) { throw 'test: stuck in a loop' }
    return ''
}
function Run([hashtable]$set, [string]$ch = '1', [string]$lic = 'yes', [scriptblock]$prep = {}) {
    $txt = $raw; foreach ($k in $set.Keys) { $txt = $txt -replace "(?m)^$k =[^\r\n]*", "$k = $($set[$k])" }
    [IO.File]::WriteAllText("$tmp\SETTINGS.txt", $txt)
    $script:radio = New-Object FakeRadio; $script:radio.Mem = [byte[]]$base.Clone(); $script:choice = $ch; $script:licence = $lic; $script:asks = 0; $script:stubborn = 0; $script:log = ''
    & $prep
    try { Invoke-Install; return '' } catch { return $_.Exception.Message }
}
function U32($m, $o) { [BitConverter]::ToUInt32($m, $o) }
function Txt($m, $o, $n) { [Text.Encoding]::ASCII.GetString($m, $o, $n).Trim([char]0) }

if ($Only -in '', 'install') {
'full install, transmit on, high power, login'
$e = Run @{ NAME = 'DAD'; TRANSMIT_HAM = 'true'; HIGH_POWER = 'true'; LOGIN = 'true'; LOGIN_CODE = '012345'; SCAN_SPEED = 'turbo' } '1' 'yes' { $script:stubborn = 1 }
$m = $radio.Mem
Check "finished ($e)" ($e -eq '' -and $log -match 'ALL DONE')
Check "all $blocks blocks flashed" ($radio.Blocks -eq $blocks)
$fwBytes = New-Object byte[] $size; [Array]::Copy($radio.Flash, $fwBytes, $size)
Check 'flashed bytes match the build' ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($fwBytes)).Replace('-', '').ToLower() -eq $FirmwareSha)
Check 'calibration untouched' (-not $radio.CalWrite -and (Test-Same $m[0x1E00..0x1FFF] $base[0x1E00..0x1FFF]))
Check 'name, login, ham limit' ((Txt $m 0xEB0 16) -eq 'DAD' -and (U32 $m 0xE98) -eq 12345 -and $m[0xF40] -eq 0)
Check 'turbo, names only, start screen' ((($m[0xE7E] -shr 3) -band 3) -eq 2 -and $m[0xE79] -eq 2 -and $m[0xE97] -eq 0)
Check 'channel 1 at high power, 59 is NOAA 1' ((Txt $m 0xF50 10) -eq 'TARC 145.1' -and (($m[12] -shr 2) -band 7) -eq 7 -and (Txt $m (0xF50 + 58 * 16) 10) -eq 'NOAA 1')
Check 'retried when radio was not in flashing mode' ($log -match 'not in flashing mode')
Check 'backup saved and correct' (Test-Same ([IO.File]::ReadAllBytes((Get-ChildItem "$tmp\backups\*.bin" | Select-Object -Last 1).FullName)) $base)
Check 'radio restarted' $radio.Reset
if ($Backup) { $x = 0; for ($i = 0; $i -lt 0xC80; $i++) { if ($m[$i] -ne $base[$i]) { $x++ } }; for ($i = 0xF50; $i -lt 0x1BD0; $i++) { if ($m[$i] -ne $base[$i]) { $x++ } }; for ($i = 0xD60; $i -lt 0xE28; $i++) { if ($m[$i] -ne $base[$i]) { $x++ } }; Check "same channel data as the real radio ($x differ)" ($x -eq 0) }
}
if ($Only -in '', 'settings') {
'listen only, some groups off'
$e = Run @{ CB = 'false'; POLICE_FIRE = 'FALSE' } '3' 'no' { $script:radio.Version = 'F4HWN v4.3' }; $m = $radio.Mem
Check "finished ($e)" ($e -eq '' -and $log -match 'ALL DONE')
Check 'transmit off, nothing flashed' ($m[0xF40] -eq 6 -and $radio.Blocks -eq 0)
Check 'CB and police gone, GMRS and marine there' ($m[0xD60 + 105] -eq 255 -and $m[0xD60 + 135] -eq 255 -and $m[0xD60 + 65] -ne 255 -and $m[0xD60 + 47] -ne 255)
Check 'no channel above lowest power' (@(0..199 | Where-Object { $m[0xD60 + $_] -ne 255 -and (($m[$_ * 16 + 12] -shr 2) -band 7) -ne 1 }).Count -eq 0)
Check 'login off' ((U32 $m 0xE98) -eq [uint32]::MaxValue)
'keep my channels'
$e = Run @{ KEEP_MY_CHANNELS = 'true' } '3' 'no' { $script:radio.Version = 'F4HWN v4.3' }
Check "channels unchanged ($e)" ($e -eq '' -and (Test-Same $radio.Mem[0..0xC7F] $base[0..0xC7F]) -and (Test-Same $radio.Mem[0xF50..0x1BCF] $base[0xF50..0x1BCF]))
}
if ($Only -in '', 'errors') {
'things that must stop before changing anything'
$cases = @(
 @('typo in true/false', @{ CB = 'ture' }, '1', 'yes', {}, 'must be true or false'), @('login without code', @{ LOGIN = 'true' }, '1', 'yes', {}, 'exactly 6 digits'),
 @('name too long', @{ NAME = 'GRANDFATHER' }, '1', 'yes', {}, 'up to 8'), @('no licence', @{ TRANSMIT_HAM = 'true' }, '1', 'no', {}, ''),
 @('newer radio (loader 7)', @{}, '1', 'yes', { $script:radio.Boot = '7.00.07' }, 'not a model'), @('settings only on stock firmware', @{}, '3', 'yes', {}, 'does not have the new firmware'))
foreach ($c in $cases) { $e = Run $c[1] $c[2] $c[3] $c[4]; Check "$($c[0]): $e" ($(if ($c[5]) { $e -match $c[5] } else { $e -eq '' -and $log -match 'Nothing was changed' }) -and $radio.Writes -eq 0 -and $radio.Blocks -eq 0) }
'extra transmit switch is refused'
[IO.File]::WriteAllText("$tmp\x.txt", "TRANSMIT_CB = true"); $e = try { [void](Read-Settings "$tmp\x.txt"); '' } catch { $_.Exception.Message }; Check $e ($e -match 'is not a setting')
'stops part way, then repaired with option 2'
$e = Run @{} '1' 'yes' { $script:radio.StopAt = 100 }; Check $e ($e -match 'choose 2' -and $radio.Writes -eq 0)
$e = Run @{} '2'; Check "repair finished ($e)" ($e -eq '' -and $radio.Blocks -eq $blocks)
}
Remove-Item -Recurse -Force $tmp
"failures: $fails"; exit $fails
