$ErrorActionPreference='Stop'
$out=Join-Path $PSScriptRoot 'out';[void](New-Item -ItemType Directory -Force $out)
$data=Join-Path $env:LOCALAPPDATA 'DiversionMonitor';[void](New-Item -ItemType Directory -Force $data)
# Nicht erreichbare Testadresse: das Programm muss auch ohne Router sauber laufen
'{"Router":"192.0.2.1","User":"test"}' | Set-Content (Join-Path $data 'Router.json') -Encoding ASCII
$setup=Join-Path $PSScriptRoot '..\installer\Output\Diversion-Live-Monitor-Setup.exe'
$p=Start-Process $setup '/VERYSILENT /SUPPRESSMSGBOXES' -Wait -PassThru;if($p.ExitCode){throw "Setup Code $($p.ExitCode)"}
$app=Join-Path $env:LOCALAPPDATA 'Programs\Diversion Live Monitor'
foreach($f in 'DiversionLiveMonitor.exe','Monitor.ps1','PortWatch.cs','Telemetry.ps1','router\dnswgc-engine.sh'){if(!(Test-Path (Join-Path $app $f))){throw "Fehlt nach Installation: $f"}}
'OK installiert'
Start-Process (Join-Path $app 'DiversionLiveMonitor.exe')
$log=Join-Path $data 'SelfTest.log';$window=$null
for($i=0;$i -lt 60 -and !$window;$i++){Start-Sleep 1;$window=Get-Process powershell -ErrorAction SilentlyContinue | Where-Object MainWindowTitle -like 'Diversion Live Monitor*'}
Start-Sleep 20
try{
 Add-Type -AssemblyName System.Windows.Forms,System.Drawing;$b=[Windows.Forms.Screen]::PrimaryScreen.Bounds;$bmp=New-Object Drawing.Bitmap $b.Width,$b.Height
 [Drawing.Graphics]::FromImage($bmp).CopyFromScreen(0,0,0,0,$bmp.Size);$bmp.Save((Join-Path $out 'Fenster.png'))
}catch{"Kein Bildschirmfoto: $($_.Exception.Message)"}
Copy-Item (Join-Path $data '*.log') $out -ErrorAction SilentlyContinue
if(!$window){throw 'Fenster nicht erschienen'};$window.Refresh();if($window.HasExited){throw 'Programm wurde beendet'}
"OK Fenster: $($window.MainWindowTitle)"
if(!(Test-Path $log) -or !(Select-String -Path $log -Pattern 'MONITOR START VERSION' -Quiet)){throw 'Startmeldung fehlt'}
Get-Content $log | Select-Object -First 3
$err=Join-Path $data 'Monitor-Fehler.log';if(Test-Path $err){Get-Content $err -TotalCount 20;throw 'Programm meldet Fehler'}
'OK keine Programmfehler'
[void]$window.CloseMainWindow();if(!$window.WaitForExit(20000)){Stop-Process $window -Force;'Hinweis: Fenster musste beendet werden'}
$u=Start-Process (Join-Path $app 'unins000.exe') '/VERYSILENT /SUPPRESSMSGBOXES' -Wait -PassThru;if($u.ExitCode){throw "Deinstallation Code $($u.ExitCode)"}
'OK deinstalliert'
