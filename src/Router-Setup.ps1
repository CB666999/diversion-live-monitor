param([Parameter(Mandatory=$true)][ValidateSet('Pruefen','Installieren','Status','Entfernen')][string]$Aktion)
# Diversion Live Monitor v8.6 - Router-Teil einrichten (WGC1 bis WGC5)
$settingsFile=Join-Path $env:LOCALAPPDATA 'DiversionMonitor\Router.json'
if(-not (Test-Path -LiteralPath $settingsFile)){Write-Host 'Router-Zugang fehlt. Bitte zuerst den Diversion Live Monitor starten.';exit 1}
$settings=Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json;$router=[string]$settings.Router
if($router -notmatch '^[a-zA-Z0-9][a-zA-Z0-9.-]*$' -or [string]$settings.User -notmatch '^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$'){Write-Host 'Router-Zugang ist ungueltig.';exit 1}
$dest="$($settings.User)@$router"
$opt=@('-o','BatchMode=yes','-o','ConnectTimeout=5','-o','ServerAliveInterval=10','-o','ServerAliveCountMax=6')
$sessionId=[guid]::NewGuid().ToString('N')
$cmd=@{Pruefen='check';Installieren='install';Status='status';Entfernen='remove'}
function Invoke-Setup([string]$what){& ssh.exe -p 22 @opt $dest "/bin/sh /tmp/dnswgc-setup-$sessionId/dnswgc-setup.sh $what" | Out-Host;return $LASTEXITCODE}
function Test-Dns {
 for($i=0;$i -lt 5;$i++){
  $a=@(Resolve-DnsName -Name 'www.iana.org' -Server $router -Type A -DnsOnly -NoHostsFile -ErrorAction SilentlyContinue | Where-Object {$_.IPAddress})
  if($a.Count){return $true};Start-Sleep -Seconds 2
 }
 return $false
}
Write-Host 'Router-Teil Version 8.9'
if($Aktion -eq 'Status'){
 $statusCommand=@'
for n in 1 2 3 4 5; do
 tunnel=getrennt
 [ ! -e "/sys/class/net/wgc$n" ] || tunnel=vorhanden
 state=nicht_installiert
 if [ -f /jffs/dnswgc/enabled ] && [ -x /jffs/dnswgc/dnswgc-engine.sh ]; then
  state=$(/jffs/dnswgc/dnswgc-engine.sh status "$n") || exit 1
 fi
 echo "WGC$n Interface=$tunnel DNS=$state"
done
'@
 $encoded=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($statusCommand.Replace("`r",'')))
 & ssh.exe -p 22 @opt $dest "printf '%s' '$encoded' | base64 -d | /bin/sh"
 exit $LASTEXITCODE
}
$src=Join-Path $PSScriptRoot 'router'
$files=@('dnswgc-engine.sh','dnswgc-apply.sh','dnswgc-setup.sh') | ForEach-Object {Join-Path $src $_}
foreach($file in $files){if(-not (Test-Path -LiteralPath $file)){Write-Host "Datei fehlt: $file. ZIP bitte vollstaendig entpacken.";exit 1}}
if($Aktion -eq 'Installieren' -and -not (Test-Dns)){Write-Host 'DNS funktioniert schon vor der Installation nicht. Abbruch, nichts geaendert.';exit 1}
& ssh.exe -p 22 @opt $dest "mkdir -m 700 /tmp/dnswgc-setup-$sessionId"
if($LASTEXITCODE -ne 0){Write-Host 'Router per SSH nicht erreichbar. Nichts geaendert.';exit 1}
& scp.exe -O -P 22 -o BatchMode=yes -o ConnectTimeout=5 @files "${dest}:/tmp/dnswgc-setup-$sessionId/"
if($LASTEXITCODE -ne 0){Write-Host 'Kopieren fehlgeschlagen. Nichts geaendert.';exit 1}
$rc=Invoke-Setup $cmd[$Aktion]
if($Aktion -eq 'Installieren' -and $rc -eq 0){
 if(Test-Dns){Write-Host 'FERTIG: DNS-Kontrolle von diesem PC erfolgreich.'}
 else{Write-Host 'DNS antwortet diesem PC nicht. Rueckbau startet ...';if((Invoke-Setup 'remove') -ne 0){Write-Host 'RUECKBAU FEHLGESCHLAGEN'};$rc=1}
}elseif($rc -ne 0){Write-Host "Nicht erfolgreich (Code $rc). Bitte Ausgabe schicken."}
exit $rc
