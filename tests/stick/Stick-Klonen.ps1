param([string]$Bus='USB',[double]$AltMaxGB=10,[double]$NeuMinGB=30,[double]$NeuMaxGB=140,[string]$Ordner=(Join-Path $env:USERPROFILE 'Router-Stick'),[switch]$VomRouter,[string]$Router='192.168.50.1',[string]$Benutzer='',[switch]$Test)
# Klont den Router-Stick (ext, Name Swap) 1:1 auf einen groesseren USB-Stick. Version 2.2
# -VomRouter: alter Stick bleibt im Router und wird uebers Netz kopiert.
# Der alte Stick wird nur gelesen. Ueberschrieben wird nur ein USB-Stick passender Groesse nach Bestaetigung.
$ErrorActionPreference='Stop'
if($VomRouter -and ($Router -notmatch '^[0-9.]+$' -or $Benutzer -notmatch '^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$')){throw 'Bitte -Router und -Benutzer angeben'}
$admin=(New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if(-not $admin){
 Write-Host 'Starte als Administrator neu ...'
 Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile','-NoExit','-ExecutionPolicy','Bypass','-File',"`"$PSCommandPath`"",$(if($VomRouter){"-VomRouter -Router $Router -Benutzer $Benutzer"}else{'-Ordner';"`"$Ordner`""});return
}
if(-not ('RawDisk' -as [type])){Add-Type -TypeDefinition @'
using System;using System.ComponentModel;using System.IO;using System.Runtime.InteropServices;using Microsoft.Win32.SafeHandles;
public sealed class RawDisk:IDisposable{
 [DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)] static extern SafeFileHandle CreateFile(string n,uint a,uint s,IntPtr p,uint c,uint f,IntPtr t);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool ReadFile(SafeFileHandle h,byte[] b,int n,out int r,IntPtr o);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool WriteFile(SafeFileHandle h,byte[] b,int n,out int r,IntPtr o);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool SetFilePointerEx(SafeFileHandle h,long d,out long p,uint m);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool FlushFileBuffers(SafeFileHandle h);
 readonly SafeFileHandle h;
 public RawDisk(int number,bool write){
  h=CreateFile(@"\\.\PhysicalDrive"+number,write?0xC0000000u:0x80000000u,3,IntPtr.Zero,3,write?0x80000000u:0,IntPtr.Zero);
  if(h.IsInvalid)throw new Win32Exception(Marshal.GetLastWin32Error());
 }
 void Seek(long o){long p;if(!SetFilePointerEx(h,o,out p,0))throw new Win32Exception(Marshal.GetLastWin32Error());}
 public byte[] Read(long offset,int count){
  Seek(offset);var b=new byte[count];int r;
  if(!ReadFile(h,b,count,out r,IntPtr.Zero))throw new Win32Exception(Marshal.GetLastWin32Error());
  if(r!=count)throw new IOException("Unvollstaendig gelesen bei "+offset);return b;
 }
 public void Write(long offset,byte[] b){
  Seek(offset);int r;
  if(!WriteFile(h,b,b.Length,out r,IntPtr.Zero))throw new Win32Exception(Marshal.GetLastWin32Error());
  if(r!=b.Length)throw new IOException("Unvollstaendig geschrieben bei "+offset);
 }
 public void Flush(){FlushFileBuffers(h);}
 public static bool Same(byte[] a,byte[] b){if(a.Length!=b.Length)return false;for(int i=0;i<a.Length;i++)if(a[i]!=b[i])return false;return true;}
 public void Dispose(){h.Dispose();}
}
'@}
$MB=1048576;$block=4*$MB
function Get-Sticks {@(Get-Disk | Where-Object {[string]$_.BusType -eq $Bus -and -not $_.IsBoot -and -not $_.IsSystem -and $_.Size -gt 0})}
function Show-Disk($d){'Datentraeger {0}: {1}, {2:N1} GB' -f $d.Number,$d.FriendlyName,($d.Size/1e9)}
function Get-Layout([byte[]]$s){ # erste Partition aus dem MBR
 if($s[510] -ne 0x55 -or $s[511] -ne 0xAA){return $null}
 $used=@(0..3 | Where-Object {$s[446+16*$_+4] -ne 0})
 if(-not $used.Count){return $null}
 $p=446+16*$used[0]
 [pscustomobject]@{Entry=$p;Count=$used.Count;Type=$s[$p+4];Start=[long][BitConverter]::ToUInt32($s,$p+8);Sectors=[long][BitConverter]::ToUInt32($s,$p+12)}
}
function Get-RouterLabel($d){ # Name des ext-Dateisystems auf der ersten Partition, sonst leer
 $r=$null
 try{
  $r=New-Object RawDisk([int]$d.Number,$false);$l=Get-Layout ($r.Read(0,4096));if(-not $l){return ''}
  $start=$l.Start;if($l.Type -eq 0xEE){$g=$r.Read(0,4096);$start=[long][BitConverter]::ToUInt64($g,1024+32)}
  if($start*512+4096 -gt $d.Size){return ''}
  $x=$r.Read($start*512,4096);if($x[1080] -ne 0x53 -or $x[1081] -ne 0xEF){return ''}
  return 'ext:'+[Text.Encoding]::ASCII.GetString($x,1144,16).Trim([char]0)
 }catch{return ''}finally{if($r){$r.Dispose()}}
}
function Find-Old {@(Get-Sticks | Where-Object {$_.Size -lt $AltMaxGB*1e9 -and (Get-RouterLabel $_) -eq 'ext:Swap'})}
function Find-New {@(Get-Sticks | Where-Object {$_.Size -ge $NeuMinGB*1e9 -and $_.Size -le $NeuMaxGB*1e9})}
function Step([string]$t,[long]$done,[long]$all){Write-Progress -Activity $t -Status ('{0:N0} von {1:N0} MB' -f ($done/$MB),($all/$MB)) -PercentComplete ([Math]::Min(100,100*$done/$all))}

[void](New-Item -ItemType Directory -Force $Ordner);$img=Join-Path $Ordner 'Swap.img';$ok=Join-Path $Ordner 'Swap.ok'
Write-Host 'Fragt Windows zwischendurch, ob formatiert werden soll: immer ABBRECHEN.' -ForegroundColor Yellow
'';'Gefundene USB-Datentraeger:';foreach($d in @(Get-Sticks)){"  $(Show-Disk $d)  $(if((Get-RouterLabel $d) -eq 'ext:Swap'){'<- Router-Stick'})"}

function Select-New([long]$need){
 $new=@(Find-New)
 while($new.Count -ne 1){
  if($Test){throw "Ziel nicht eindeutig: $($new.Count)"}
  Write-Host '';if($new.Count -gt 1){Write-Host 'Es stecken mehrere passende USB-Datentraeger. Bitte nur den neuen 64-GB-Stick stecken lassen.'}else{Write-Host 'Bitte nur den NEUEN 64-GB-Stick in den Laptop stecken.'}
  if((Read-Host 'Danach Enter druecken (oder E fuer Ende)') -eq 'E'){return $null};Start-Sleep 3;$new=@(Find-New)
 }
 $t=$new[0];Write-Host '';Write-Host "$(Show-Disk $t) wird KOMPLETT GELOESCHT." -ForegroundColor Yellow
 foreach($p in @(Get-Partition -DiskNumber $t.Number -ErrorAction SilentlyContinue)){$v=$p | Get-Volume -ErrorAction SilentlyContinue;if($v -and $v.DriveLetter){Write-Host "  Laufwerk $($v.DriveLetter): $($v.FileSystemLabel), belegt $([Math]::Round(($v.Size-$v.SizeRemaining)/1e9,1)) GB"}}
 if($t.Size -lt $need){throw 'Der neue Stick ist zu klein.'}
 if(-not $Test -and (Read-Host 'Zum Loeschen und Beschreiben LOESCHEN eintippen') -cne 'LOESCHEN'){Write-Host 'Abgebrochen, nichts veraendert.';return $null}
 return $t
}
$t=$null
$leser=@'
main() {
PATH=/usr/sbin:/usr/bin:/sbin:/bin; export PATH
M=${M:-/tmp/mnt/Swap}; H=/tmp/halt.$$; F=/tmp/halt.sum.$$
say() { echo "$*" >&2; }
P=$(awk -v m="$M" '$2==m && $3=="ext4"{print $1}' /proc/mounts); P=${P#/dev/}
[ -n "$P" ] && [ -d "/sys/class/block/$P" ] || { say "FEHLER Stick nicht gefunden"; exit 1; }
D=$(readlink -f "/sys/class/block/$P/.."); D=${D##*/}
[ -b "/dev/$D" ] && [ -r "/sys/class/block/$D/size" ] || { say "FEHLER Datentraeger unklar"; exit 1; }
[ ! -e /tmp/diversion.lock ] || { say "FEHLER Diversion arbeitet gerade, spaeter wiederholen"; exit 1; }
say "GROESSE $(($(cat /sys/class/block/$D/size)*512))"
[ "$1" != info ] || exit 0
echo "f0VMRgIBAQAAAAAAAAAAAAIAtwABAAAAsABAAAAAAABAAAAAAAAAAJACAAAAAAAAAAAAAEAAOAACAEAABQAEAAEAAAAHAAAAsAAAAAAAAACwAEAAAAAAALAAQAAAAAAAjAEAAAAAAACMAQAAAAAAAAgAAAAAAAAAUeV0ZAYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAADgAwCRAQAAFOUDAKoAAED5HwgA8SwBAFTAAoDSqAuA0gAcQJIBAIDSAgCA0gMAgNIBAADUAAAAFKEMQPkIB4DSYAyAkgIAgNIDAIDSAQAA1OQDAKpgAPi24AMAy/D//xegCED5AABAOR/IAXGhBQBUoQBA+T8QAPFBBQBU/0MC0UMBgNKhEED5/wcA+SAAQDkAwABRAhwAEl8kAHEJAgBU4AMEquFDAJGIBYDSAgCA0gMAgNIBAADU4AEAtOADAMuoC4DSABxAkgEAgNICAIDSAwCA0gEAANQAAAAU4gdA+QB8QJMhBACRQAADm+AHAPnn//8X4AdA+eIjAJHhD0D5qAOA0gAIwZoBwozSAQGo8uAHAPngAwSqAQAA1Oj//xcfmAFxgQ6AUgQQQXph9/9UH5gBceEOi9LgAwSqqAOA0oEAuPICAIDSIQSBmgMAgNIBAADU4AMAy7H//xcAAAAAEAAAAAAAAAABelIABHgeARsMHwAUAAAAGAAAAIz+//9UAQAAAF4OkAFoDgBHQ0M6IChVYnVudHUgMTMuMy4wLTZ1YnVudHUyfjI0LjA0LjIpIDEzLjMuMAAALnNoc3RydGFiAC50ZXh0AC5laF9mcmFtZQAuY29tbWVudAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACwAAAAEAAAAHAAAAAAAAALAAQAAAAAAAsAAAAAAAAABcAQAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAABEAAAABAAAAAgAAAAAAAAAQAkAAAAAAABACAAAAAAAALAAAAAAAAAAAAAAAAAAAAAgAAAAAAAAAAAAAAAAAAAAbAAAAAQAAADAAAAAAAAAAAAAAAAAAAAA8AgAAAAAAAC0AAAAAAAAAAAAAAAAAAAABAAAAAAAAAAEAAAAAAAAAAQAAAAMAAAAAAAAAAAAAAAAAAAAAAAAAaQIAAAAAAAAkAAAAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAA==" | base64 -d > $H && chmod 700 $H || { say "FEHLER Hilfsprogramm"; exit 1; }
# Startskript fuer Erweiterung und Swap mitgeben; auf dem alten kleinen Stick bleibt es wirkungslos
I=$M/entware/etc/init.d
[ -d $I ] && echo "IyEvYmluL3NoCiMgRXJ3ZWl0ZXJ0IGRlbiBSb3V0ZXItU3RpY2sgYXVmIHZvbGxlIEdyb2Vzc2UgdW5kIGxlZ3QgNCBHQiBTd2FwIGFuLiBBdWYga2xlaW5lbiBTdGlja3MgcGFzc2llcnQgbmljaHRzLgpQQVRIPS91c3Ivc2JpbjovdXNyL2Jpbjovc2JpbjovYmluOyBleHBvcnQgUEFUSApNPSR7TTotJChyZWFkbGluayAtZiAvb3B0KX07IE09JHtNJS9lbnR3YXJlKn07IEY9JE0vbXlzd2FwLnN3cDsgTD0kTS9zcGVpY2hlci5sb2cKTUI9JHtTV0FQTUI6LTQwOTZ9OyBNSU49JHtNSU5HQjotMjB9CnNheSgpIHsgZWNobyAiJChkYXRlICcrJUYgJVQnKSAkKiIgPj4gJEw7IGxvZ2dlciAtdCBTcGVpY2hlciAiJCoiIDI+L2Rldi9udWxsOyB9CmFuKCkgewogZ3JlcCAtcSAiXiRGICIgL3Byb2Mvc3dhcHMgJiYgcmV0dXJuIDAKIGVjaG8gMTAgPiAvcHJvYy9zeXMvdm0vc3dhcHBpbmVzcyAjIEZpbHRlciBibGVpYmVuIG1vZWdsaWNoc3QgaW0gQXJiZWl0c3NwZWljaGVyCiBzd2Fwb24gJEYKfQphcmJlaXQoKSB7CiBta2RpciAvdG1wL3NwZWljaGVyLmxvY2sgMj4vZGV2L251bGwgfHwgcmV0dXJuIDAKIHRyYXAgJ3JtIC1yZiAvdG1wL3NwZWljaGVyLmxvY2snIEVYSVQKIHNsZWVwICR7V0FSVEU6LTMwMH0gIyBlcnN0IEROUyB1bmQgRmlsdGVyIHN0YXJ0ZW4gbGFzc2VuCiBQPSQoYXdrIC12IG09IiRNIiAnJDI9PW0gJiYgJDM9PSJleHQ0IntwcmludCAkMX0nIC9wcm9jL21vdW50cyk7IFA9JHtQIy9kZXYvfQogWyAtbiAiJFAiIF0gJiYgWyAtciAvc3lzL2NsYXNzL2Jsb2NrLyRQL3NpemUgXSB8fCB7IHNheSAiRkVITEVSIFN0aWNrIG5pY2h0IGVya2FubnQiOyByZXR1cm4gMTsgfQogVD0kKCgkKGNhdCAvc3lzL2NsYXNzL2Jsb2NrLyRQL3NpemUpLzIwNDgpKQogWyAkVCAtZ2UgJCgoTUlOKjEwMjQpKSBdIHx8IHJldHVybiAwCiBHPSQoZGYgLVBtICIkTSIgfCBhd2sgJ05SPT0ye3ByaW50ICQyfScpCiBpZiBbICRHIC1sdCAkKChUKjkvMTApKSBdOyB0aGVuCiAgc2F5ICJFcndlaXRlcmUgdm9uICRHIE1CIGF1ZiAkVCBNQiIKICBIPS90bXAvaGFsdC5zcDsgZWNobyAiZjBWTVJnSUJBUUFBQUFBQUFBQUFBQUlBdHdBQkFBQUFzQUJBQUFBQUFBQkFBQUFBQUFBQUFKQUNBQUFBQUFBQUFBQUFBRUFBT0FBQ0FFQUFCUUFFQUFFQUFBQUhBQUFBc0FBQUFBQUFBQUN3QUVBQUFBQUFBTEFBUUFBQUFBQUFqQUVBQUFBQUFBQ01BUUFBQUFBQUFBZ0FBQUFBQUFBQVVlVjBaQVlBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFFQUFBQUFBQUFBRGdBd0NSQVFBQUZPVURBS29BQUVENUh3Z0E4U3dCQUZUQUFvRFNxQXVBMGdBY1FKSUJBSURTQWdDQTBnTUFnTklCQUFEVUFBQUFGS0VNUVBrSUI0RFNZQXlBa2dJQWdOSURBSURTQVFBQTFPUURBS3BnQVBpMjRBTUF5L0QvL3hlZ0NFRDVBQUJBT1IvSUFYR2hCUUJVb1FCQStUOFFBUEZCQlFCVS8wTUMwVU1CZ05LaEVFRDUvd2NBK1NBQVFEa0F3QUJSQWh3QUVsOGtBSEVKQWdCVTRBTUVxdUZEQUpHSUJZRFNBZ0NBMGdNQWdOSUJBQURVNEFFQXRPQURBTXVvQzREU0FCeEFrZ0VBZ05JQ0FJRFNBd0NBMGdFQUFOUUFBQUFVNGdkQStRQjhRSk1oQkFDUlFBQURtK0FIQVBubi8vOFg0QWRBK2VJakFKSGhEMEQ1cUFPQTBnQUl3Wm9Cd296U0FRR284dUFIQVBuZ0F3U3FBUUFBMU9qLy94Y2ZtQUZ4Z1E2QVVnUVFRWHBoOS85VUg1Z0JjZUVPaTlMZ0F3U3FxQU9BMG9FQXVQSUNBSURTSVFTQm1nTUFnTklCQUFEVTRBTUF5N0gvL3hjQUFBQUFFQUFBQUFBQUFBQUJlbElBQkhnZUFSc01Id0FVQUFBQUdBQUFBSXorLy85VUFRQUFBRjRPa0FGb0RnQkhRME02SUNoVlluVnVkSFVnTVRNdU15NHdMVFoxWW5WdWRIVXlmakkwTGpBMExqSXBJREV6TGpNdU1BQUFMbk5vYzNSeWRHRmlBQzUwWlhoMEFDNWxhRjltY21GdFpRQXVZMjl0YldWdWRBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQ3dBQUFBRUFBQUFIQUFBQUFBQUFBTEFBUUFBQUFBQUFzQUFBQUFBQUFBQmNBUUFBQUFBQUFBQUFBQUFBQUFBQUJBQUFBQUFBQUFBQUFBQUFBQUFBQUJFQUFBQUJBQUFBQWdBQUFBQUFBQUFRQWtBQUFBQUFBQkFDQUFBQUFBQUFMQUFBQUFBQUFBQUFBQUFBQUFBQUFBZ0FBQUFBQUFBQUFBQUFBQUFBQUFBYkFBQUFBUUFBQURBQUFBQUFBQUFBQUFBQUFBQUFBQUE4QWdBQUFBQUFBQzBBQUFBQUFBQUFBQUFBQUFBQUFBQUJBQUFBQUFBQUFBRUFBQUFBQUFBQUFRQUFBQU1BQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBYVFJQUFBQUFBQUFrQUFBQUFBQUFBQUFBQUFBQUFBQUFBUUFBQUFBQUFBQUFBQUFBQUFBQUFBPT0iIHwgYmFzZTY0IC1kID4gJEg7IGNobW9kIDcwMCAkSAogICRIIHIgIiRNIiAkKChUKjEwNDg1NzYpKTsgcmM9JD87IHJtIC1mICRICiAgRz0kKGRmIC1QbSAiJE0iIHwgYXdrICdOUj09MntwcmludCAkMn0nKTsgc2F5ICJFcndlaXRlcnVuZyBDb2RlICRyYywgamV0enQgJEcgTUIiCiBmaQogaWYgWyAhIC1mICRGIF07IHRoZW4KICBbICQoZGYgLVBtICIkTSIgfCBhd2sgJ05SPT0ye3ByaW50ICQ0fScpIC1nZSAkKChNQioyKSkgXSB8fCB7IHNheSAiRkVITEVSIHp1IHdlbmlnIFBsYXR6IGZ1ZXIgU3dhcCI7IHJldHVybiAxOyB9CiAgc2F5ICJMZWdlICRNQiBNQiBTd2FwIGFuIjsgcm0gLWYgJEYubmV1OyBpPTA7IDogPiAkRi5uZXU7IGNobW9kIDYwMCAkRi5uZXUKICAjIEluIGtsZWluZW4gU3R1ZWNrZW4gbWl0IFBhdXNlbiwgZGFtaXQgRE5TIG5pY2h0IGF1c2dlYnJlbXN0IHdpcmQKICB3aGlsZSBbICRpIC1sdCAkTUIgXTsgZG8gZGQgaWY9L2Rldi96ZXJvIGJzPTFNIGNvdW50PTE2ID4+ICRGLm5ldSAyPi9kZXYvbnVsbCB8fCB7IHJtIC1mICRGLm5ldTsgc2F5ICJGRUhMRVIgYmVpbSBTY2hyZWliZW4iOyByZXR1cm4gMTsgfTsgc3luYzsgaT0kKChpKzE2KSk7IHNsZWVwICR7UEFVU0U6LTF9OyBkb25lCiAgbWtzd2FwICRGLm5ldSA+L2Rldi9udWxsICYmIG12ICRGLm5ldSAkRiB8fCB7IHNheSAiRkVITEVSIG1rc3dhcCI7IHJldHVybiAxOyB9CiBmaQogYW4gJiYgc2F5ICJPSyBTd2FwIGFrdGl2OiAkKGF3ayAnL15Td2FwVG90YWwve3ByaW50IGludCgkMi8xMDI0KX0nIC9wcm9jL21lbWluZm8pIE1CLCBTdGljayAkRyBNQiIgfHwgc2F5ICJGRUhMRVIgc3dhcG9uIgp9CmNhc2UgIiQxIiBpbgogc3RhcnQpIFsgLWYgJEYgXSAmJiBhbjsgYXJiZWl0IDwvZGV2L251bGwgPi9kZXYvbnVsbCAyPiYxICYgOzsKIHN0b3ApIGdyZXAgLXEgIl4kRiAiIC9wcm9jL3N3YXBzICYmIHN3YXBvZmYgJEYgOzsKIHN0YXR1cykgY2F0ICRMIDI+L2Rldi9udWxsOyBjYXQgL3Byb2Mvc3dhcHM7IGRmIC1oICIkTSIgOzsKZXNhYwo=" | base64 -d > $I/speicher.neu && chmod 755 $I/speicher.neu && mv $I/speicher.neu $I/S02speicher || { say "FEHLER Startskript nicht ablegbar"; exit 1; }
mkfifo $F || exit 1
ich=$$
frei() { $H t "$M"; rc=$?; [ $rc = 0 ] || [ $rc = 22 ] || echo j > /proc/sysrq-trigger; }
# Sicherung: gibt den Stick auch frei, wenn dieses Skript abbricht oder zu lange dauert
( trap '' HUP INT TERM PIPE; i=0; while [ $i -lt ${MAXSEK:-1800} ] && kill -0 $ich 2>/dev/null; do sleep 1; i=$((i+1)); done
  frei; rm -f $H $F ) >/dev/null 2>&1 </dev/null &
trap 'frei; rm -f $F' EXIT
trap 'exit 1' HUP INT TERM PIPE
sync
$H f "$M" || { say "FEHLER Anhalten nicht moeglich ($?)"; exit 1; }
echo 3 > /proc/sys/vm/drop_caches
md5sum < $F > $F.md5 & s=$!
{ dd if=/dev/$D bs=1M 2>/dev/null; echo $? > $F.rc; } | tee $F
wait $s
# War der Stick bis zuletzt angehalten? Sonst ist das Abbild nicht verlaesslich.
$H t "$M" && z=0 || z=1
[ $z = 0 ] || say "FEHLER Zeit ueberschritten, bitte mit LAN-Kabel wiederholen"
[ $z = 0 ] && [ "$(cat $F.rc)" = 0 ] && say "MD5 $(cut -c1-32 $F.md5)" || say "FEHLER Abbild ungueltig"
rm -f $F.rc $F.md5
say FREIGEGEBEN
}
main "$@" </dev/null
'@
function Start-Router([string]$arg){
 $i=New-Object Diagnostics.ProcessStartInfo;$i.FileName='ssh.exe';$i.Arguments="-T -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 $Benutzer@$Router `"sh -s $arg`""
 $i.UseShellExecute=$false;$i.RedirectStandardInput=$true;$i.RedirectStandardOutput=$true;$i.RedirectStandardError=$true
 $p=[Diagnostics.Process]::Start($i);$b=[Text.Encoding]::ASCII.GetBytes($leser.Replace("`r",'')+"`n");$p.StandardInput.BaseStream.Write($b,0,$b.Length);$p.StandardInput.BaseStream.Flush();$p.StandardInput.BaseStream.Close();return $p
}
function Save-FromRouter{
 $p=Start-Router 'info';$e=$p.StandardError.ReadToEnd();$p.WaitForExit()
 if($e -notmatch 'GROESSE (\d+)'){throw "Router: $e"};$size=[long]$matches[1]
 '';"SCHRITT 1: Kopiere den Stick aus dem Router ($([Math]::Round($size/1e9,1)) GB) nach $img"
 'Dauert etwa 4 bis 10 Minuten. Der Router haelt solange nur das Schreiben auf den Stick an.'
 Remove-Item $ok -ErrorAction SilentlyContinue
 $free=(New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($img))).AvailableFreeSpace;if(Test-Path $img){$free+=(Get-Item $img).Length}
 if($free -lt $size+200*$MB){throw "Zu wenig Platz auf dem Laptop, benoetigt werden $([int]($size/1e9)+1) GB"}
 $md5=[Security.Cryptography.MD5]::Create();$f=[IO.File]::Create($img);$p=Start-Router 'lesen';$b=New-Object byte[] $MB;$o=0L;$n=0;$err=$p.StandardError.ReadToEndAsync()
 try{while(($k=$p.StandardOutput.BaseStream.Read($b,0,$b.Length)) -gt 0){$f.Write($b,0,$k);[void]$md5.TransformBlock($b,0,$k,$null,0);$o+=$k;$n++;if($n%64 -eq 0){Step 'Stick aus dem Router kopieren' $o $size}}}
 finally{$f.Close();if(-not $p.WaitForExit(30000)){$p.Kill()}}
 [void]$md5.TransformFinalBlock($b,0,0);$sum=([BitConverter]::ToString($md5.Hash) -replace '-','').ToLower();$e=$err.Result
 Write-Progress -Activity 'x' -Completed
 if($o -ne $size -or $e -notmatch 'MD5 ([0-9a-f]{32})' -or $matches[1] -ne $sum){throw "Kopie unvollstaendig ($o von $size Bytes), bitte wiederholen. Router: $e"}
 [string]$size | Set-Content $ok -Encoding ASCII
 if($e -notmatch 'FREIGEGEBEN'){Write-Host 'Hinweis: Freigabe nicht bestaetigt, der Router gibt den Stick spaetestens nach 30 Minuten selbst frei.' -ForegroundColor Yellow}
 Write-Host 'OK Kopie ist vollstaendig, Pruefsumme stimmt.' -ForegroundColor Green
}
# 1. Alten Stick sichern (nur lesen)
if($VomRouter){
 # Alles gleich am Anfang klaeren, danach laeuft es ohne weitere Fragen durch
 $t=Select-New 0;if(-not $t){return}
 Save-FromRouter
 Write-Host '';Write-Host 'Der Rest laeuft von selbst.'
}
$old=@(if(-not $VomRouter){Find-Old})
if($old.Count -gt 1){throw 'Mehrere Router-Sticks gefunden. Bitte nur einen anstecken.'}
if($old.Count -eq 1){
 $d=$old[0];$size=[long]$d.Size;'';"SCHRITT 1: Sichere $(Show-Disk $d) nach $img"
 Remove-Item $ok -ErrorAction SilentlyContinue
 $free=(New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($img))).AvailableFreeSpace;if(Test-Path $img){$free+=(Get-Item $img).Length}
 if($free -lt $size+200*$MB){throw "Zu wenig Platz auf dem Laptop, benoetigt werden $([int]($size/1e9)+1) GB"}
 $r=New-Object RawDisk([int]$d.Number,$false);$f=[IO.File]::Create($img)
 try{for($o=0L;$o -lt $size;$o+=$block){$n=[int][Math]::Min($block,$size-$o);$b=$r.Read($o,$n);$f.Write($b,0,$n);Step 'Stick sichern' $o $size}}finally{$f.Close()}
 $f=[IO.File]::OpenRead($img)
 try{for($o=0L;$o -lt $size;$o+=$block){$n=[int][Math]::Min($block,$size-$o);$b=New-Object byte[] $n;$q=0;while($q -lt $n){$k=$f.Read($b,$q,$n-$q);if($k -le 0){throw 'Abbild unvollstaendig'};$q+=$k}
  if(-not [RawDisk]::Same($b,$r.Read($o,$n))){throw "Abbild weicht ab bei $o"};Step 'Sicherung vergleichen' $o $size}}finally{$f.Close();$r.Dispose()}
 Write-Progress -Activity 'x' -Completed;[string]$size | Set-Content $ok -Encoding ASCII
 Write-Host 'OK Sicherung ist vollstaendig und mit dem Stick identisch.' -ForegroundColor Green
}elseif((Test-Path $ok) -and (Test-Path $img) -and (Get-Item $img).Length -eq [long](Get-Content $ok)){"";"Vorhandene Sicherung vom $((Get-Item $ok).LastWriteTime) wird benutzt."}
else{Write-Host 'Der ALTE Router-Stick steckt nicht im Laptop, oder er ist nicht lesbar. Bitte den alten Stick anstecken und neu starten. Es wurde nichts veraendert.' -ForegroundColor Red;return}

# 2. Neuen Stick beschreiben
$size=(Get-Item $img).Length
if(-not $t){$t=Select-New $size};if(-not $t){return}
'';"SCHRITT 2: Schreibe auf $(Show-Disk $t)"
$now=Get-Disk -Number $t.Number;if($now.Size -lt $size){throw 'Der neue Stick ist zu klein.'};if($now.Size -ne $t.Size -or $now.UniqueId -ne $t.UniqueId -or [string]$now.BusType -ne $Bus){throw 'Datentraeger hat gewechselt, abgebrochen.'}
if([string]$t.PartitionStyle -ne 'RAW'){Clear-Disk -Number $t.Number -RemoveData -RemoveOEM -Confirm:$false;Start-Sleep 2}
$f=[IO.File]::OpenRead($img);$w=$null
function Read-Image([long]$o,[int]$n){$f.Position=$o;$b=New-Object byte[] $n;$q=0;while($q -lt $n){$k=$f.Read($b,$q,$n-$q);if($k -le 0){throw 'Abbild unvollstaendig'};$q+=$k};return ,$b}
try{
 # Partition auf die Groesse des neuen Sticks erweitern; das Dateisystem waechst spaeter im Router
 $first=Read-Image 0 $MB;$l=Get-Layout $first;$grown=$false
 if($l -and $l.Count -eq 1 -and $l.Type -eq 0x83){
  $sec=[long][Math]::Floor(($t.Size/512-2048-$l.Start)/2048)*2048
  if($sec -gt $l.Sectors -and $sec -lt 4294967295L){[Array]::Copy([BitConverter]::GetBytes([uint32]$sec),0,$first,$l.Entry+12,4);$grown=$true}
 }
 $w=New-Object RawDisk([int]$t.Number,$true)
 $w.Write([long]$t.Size-$MB,(New-Object byte[] $MB)) # alte Partitionsreste am Ende entfernen
 for($o=[long]$MB;$o -lt $size;$o+=$block){$n=[int][Math]::Min($block,$size-$o);$w.Write($o,(Read-Image $o $n));Step 'Neuen Stick schreiben' $o $size}
 $w.Write(0,$first);$w.Flush() # Partitionstabelle zuletzt, damit Windows nicht dazwischenfunkt
 if(-not [RawDisk]::Same($first,$w.Read(0,$MB))){throw 'Vergleich fehlgeschlagen am Anfang'}
 for($o=[long]$MB;$o -lt $size;$o+=$block){$n=[int][Math]::Min($block,$size-$o);if(-not [RawDisk]::Same((Read-Image $o $n),$w.Read($o,$n))){throw "Vergleich fehlgeschlagen bei $o, Stick nicht benutzen"};Step 'Neuen Stick vergleichen' $o $size}
}finally{$f.Close();if($w){$w.Dispose()}}
Write-Progress -Activity 'x' -Completed
Write-Host "OK Der neue Stick ist fertig und geprueft. Platz fuer Erweiterung: $(if($grown){'vorbereitet'}else{'nicht vorbereitet'})" -ForegroundColor Green
'Stick abziehen (Formatieren immer ABBRECHEN), Router ausschalten, Sticks tauschen, Router einschalten.'
if($VomRouter){'Erweiterung auf volle Groesse und 4 GB Swap erledigt der Router danach selbst, etwa 20 Minuten nach dem Start.'}
'KLONEN ENDE'
