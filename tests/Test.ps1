$ErrorActionPreference='Stop'
"PowerShell $($PSVersionTable.PSVersion)"
$src=Join-Path $PSScriptRoot '..\src'
foreach($f in Get-ChildItem $src -Filter *.ps1){$e=$null;[void][Management.Automation.Language.Parser]::ParseFile($f.FullName,[ref]$null,[ref]$e);if($e.Count){$e | Out-String;throw "Syntaxfehler in $($f.Name)"};"OK $($f.Name)"}
Add-Type -Path (Join-Path $src 'FilterIndex.cs')
Add-Type -Path (Join-Path $src 'PortWatch.cs')
Add-Type -TypeDefinition @'
using System;using System.Net;using System.Net.Sockets;using System.Threading;
public static class FakeDns{
 public static volatile bool Mute;
 public static void Start(int port){
  var u=new UdpClient(new IPEndPoint(IPAddress.Loopback,port));
  new Thread(()=>{while(true){try{IPEndPoint p=null;byte[] q=u.Receive(ref p);if(Mute&&port==5312)continue;
   bool block=System.Text.Encoding.ASCII.GetString(q).Contains("example");
   byte[] r=new byte[q.Length+(block?0:16)];Array.Copy(q,r,q.Length);r[2]=129;r[3]=(byte)(block?131:128);
   if(!block){r[7]=1;byte[] a={192,12,0,1,0,1,0,0,0,60,0,4,1,2,3,4};Array.Copy(a,0,r,q.Length,16);}
   u.Send(r,r.Length,p);}catch(SocketException){}}}){IsBackground=true}.Start();
 }
}
'@
function Assert([bool]$ok,[string]$text){if(!$ok){throw "FEHLER: $text"};"OK $text"}
# Doppelte Regeln, auch nur in Gross-/Kleinschreibung verschieden, duerfen den Index nicht stoppen
$t=Join-Path ([IO.Path]::GetTempPath()) 'diversion-test';[void](New-Item -ItemType Directory -Force $t)
[IO.File]::WriteAllText("$t\a.txt","local=/ads.test/`nlocal=/Ads.test/`n");[IO.File]::WriteAllText("$t\b.txt","0.0.0.0 ads.test`n")
$x=New-Object DiversionFilterIndex;$x.AddSource("$t\a.txt",0);$x.AddSource("$t\b.txt",1);[void]$x.Save("$t\a.txt","$t\index.tsv")
$y=New-Object DiversionFilterIndex;$y.Load("$t\index.tsv");Assert (($y.Match('www.ads.test') -join ',') -eq '0,1') 'Filterindex mit doppelten Regeln'
foreach($p in 5310,5311,5312){[FakeDns]::Start($p)}
$w=[PortWatch]::new('127.0.0.1',[int[]]@(5310,5311,5312,5313))
$w.SetTunnels([int[]]@(1,2));$w.Begin('example.com');Start-Sleep 5
Assert ($w.Stable -and $w.Clean -and $w.Ready) 'alle verbundenen Ports erreichbar'
Assert (($w.Ports -join ',') -eq '5310,5311,5312') 'getrennter Tunnel wird ausgelassen'
$w.Verify();Start-Sleep 2
Assert ($w.Verified -and $w.Matches($true)) 'gesperrte Domain erkannt'
[FakeDns]::Mute=$true;Start-Sleep 3
Assert (!$w.Ready -and !$w.Clean -and $w.LostTotal -gt 0) 'Ausfall eines Tunnels erkannt'
[FakeDns]::Mute=$false;Start-Sleep 5
Assert ($w.Ready -and $w.Stable -and $w.WorstMs -ge 2000 -and $w.WorstMs -lt 5000) "Erholung erkannt, Ausfall $($w.WorstMs) ms"
$w.Close()
