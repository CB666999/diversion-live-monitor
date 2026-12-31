$ErrorActionPreference='Stop';"PowerShell $($PSVersionTable.PSVersion)"
$p=@{Bus='File Backed Virtual';AltMaxGB=0.1;NeuMinGB=0.2;NeuMaxGB=0.4;Ordner='C:\stick';Test=$true};$k=Join-Path $PSScriptRoot 'Stick-Klonen.ps1'
$x=[IO.File]::OpenRead((Join-Path $PSScriptRoot 'alt.img.gz'));$g=New-Object IO.Compression.GZipStream($x,[IO.Compression.CompressionMode]::Decompress);$m=New-Object IO.MemoryStream;$g.CopyTo($m);$b=$m.ToArray();[IO.File]::WriteAllBytes('C:\alt.img',$b)
[void](New-Item -ItemType Directory -Force C:\fake);Add-Type -OutputType ConsoleApplication -OutputAssembly C:\fake\ssh.exe -TypeDefinition @'
using System;using System.IO;using System.Security.Cryptography;
class P{static int Main(string[] a){string s=Console.In.ReadToEnd();byte[] b=File.ReadAllBytes(@"C:\alt.img");string l=a[a.Length-1];
 if(!s.StartsWith("main() {\n")||s.Contains("\r")||!s.EndsWith("</dev/null\n")||a[a.Length-2]!="test@192.0.2.1"){Console.Error.WriteLine("Skript falsch angekommen");return 1;}
 if(l=="sh -s info"){Console.Error.WriteLine("GROESSE "+b.Length);return 0;}
 if(l!="sh -s lesen")return 1;
 string mode=File.Exists(@"C:\abbruch")?"x":"";int n=mode=="x"?b.Length/2:b.Length;var o=Console.OpenStandardOutput();for(int i=0;i<n;i+=70000)o.Write(b,i,Math.Min(70000,n-i));o.Flush();
 if(mode=="")Console.Error.WriteLine("MD5 "+BitConverter.ToString(MD5.Create().ComputeHash(b)).Replace("-","").ToLower()+"\nFREIGEGEBEN");return 0;}}
'@
$env:PATH='C:\fake;'+$env:PATH
[IO.File]::WriteAllText('C:\neu.txt',"create vdisk file=C:\neu.vhd maximum=300 type=fixed`nselect vdisk file=C:\neu.vhd`nattach vdisk`ncreate partition primary`nformat fs=ntfs quick label=Voll`nassign letter=X`n");diskpart /s C:\neu.txt | Out-Null;Start-Sleep 3;'Testdatei' | Set-Content X:\wichtig.txt
$r=@{VomRouter=$true;Router='192.0.2.1';Benutzer='test'}
'-- Verbindung bricht ab';[void](New-Item C:\abbruch);try{& $k @p @r;throw 'nicht erkannt'}catch{if($_.Exception.Message -notmatch 'unvollstaendig'){throw};"OK $($_.Exception.Message)"};if((Get-Content X:\wichtig.txt) -ne 'Testdatei'){throw 'Ziel veraendert'};'OK Ziel unveraendert';Remove-Item C:\abbruch
'-- klonen';& $k @p @r
$n=Get-Disk | Where-Object {[string]$_.BusType -eq $p.Bus};$w=New-Object RawDisk([int]$n.Number,$false);$q=$w.Read(1MB,$b.Length-1MB);$w.Dispose();$c=New-Object byte[] $q.Length;[Array]::Copy($b,1MB,$c,0,$c.Length);if(![RawDisk]::Same($q,$c)){throw 'Klon weicht ab'};'OK Klon identisch'

'-- mit Rueckfrage: falsche Eingabe';$p.Test=$false;$global:antwort='nein';function global:Read-Host($x){"[Frage] $x -> $($global:antwort)" | Out-Host;$global:antwort}
Remove-Item C:\stick\* -Force;& $k @p @r;if(Test-Path C:\stick\Swap.img){throw 'trotz Nein kopiert'};'OK nichts passiert'
'-- mit Rueckfrage: LOESCHEN';$global:antwort='LOESCHEN';& $k @p @r
