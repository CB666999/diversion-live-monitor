param([Parameter(Mandatory=$true)][ValidateSet('Pruefen','Installieren','Status','Entfernen')][string]$Aktion)
# Diversion Live Monitor v8.6 - Router-Teil einrichten (WGC1 bis WGC5)
$settingsFile=Join-Path $env:LOCALAPPDATA 'DiversionMonitor\Router.json'
if(-not (Test-Path -LiteralPath $settingsFile)){Write-Host 'Router-Zugang fehlt. Bitte zuerst den Diversion Live Monitor starten.';exit 1}
$settings=Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json;$router=[string]$settings.Router
if($router -notmatch '^[a-zA-Z0-9][a-zA-Z0-9.-]*$' -or [string]$settings.User -notmatch '^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$'){Write-Host 'Router-Zugang ist ungueltig.';exit 1}
$dest="$($settings.User)@$router"
$opt=@('-o','BatchMode=yes','-o','ConnectTimeout=5','-o','ServerAliveInterval=10','-o','ServerAliveCountMax=6')
$cmd=@{Pruefen='check';Installieren='install';Status='status';Entfernen='remove'}
function Invoke-Setup([string]$what){& ssh.exe -p 22 @opt $dest "sh /tmp/dnswgc-setup/dnswgc-setup.sh $what" | Out-Host;return $LASTEXITCODE}
function Test-Dns {
 for($i=0;$i -lt 5;$i++){
  $a=@(Resolve-DnsName -Name 'www.iana.org' -Server $router -Type A -DnsOnly -NoHostsFile -ErrorAction SilentlyContinue | Where-Object {$_.IPAddress})
  if($a.Count){return $true};Start-Sleep -Seconds 2
 }
 return $false
}
Write-Host 'Router-Teil Version 8.6.4'
$src=Join-Path $PSScriptRoot 'router'
$files=@('dnswgc-engine.sh','dnswgc-apply.sh','dnswgc-setup.sh') | ForEach-Object {Join-Path $src $_}
foreach($file in $files){if(-not (Test-Path -LiteralPath $file)){Write-Host "Datei fehlt: $file. ZIP bitte vollstaendig entpacken.";exit 1}}
if($Aktion -eq 'Installieren' -and -not (Test-Dns)){Write-Host 'DNS funktioniert schon vor der Installation nicht. Abbruch, nichts geaendert.';exit 1}
& ssh.exe -p 22 @opt $dest 'mkdir -p /tmp/dnswgc-setup'
if($LASTEXITCODE -ne 0){Write-Host 'Router per SSH nicht erreichbar. Nichts geaendert.';exit 1}
& scp.exe -O -P 22 -o BatchMode=yes -o ConnectTimeout=5 @files "${dest}:/tmp/dnswgc-setup/"
if($LASTEXITCODE -ne 0){Write-Host 'Kopieren fehlgeschlagen. Nichts geaendert.';exit 1}
$rc=Invoke-Setup $cmd[$Aktion]
if($Aktion -eq 'Installieren' -and $rc -eq 0){
 if(Test-Dns){Write-Host 'FERTIG: DNS-Kontrolle von diesem PC erfolgreich.'}
 else{Write-Host 'DNS antwortet diesem PC nicht. Rueckbau startet ...';[void](Invoke-Setup 'remove');$rc=1}
}elseif($rc -ne 0){Write-Host "Nicht erfolgreich (Code $rc). Bitte Ausgabe schicken."}
exit $rc
