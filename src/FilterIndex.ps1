param($Exe,$Dest,$Cache,$SourceFile,$ScpExe)
$ErrorActionPreference='Stop'
$base=@('-p','22','-o','BatchMode=yes','-o','ConnectTimeout=5','-o','ServerAliveInterval=5','-o','ServerAliveCountMax=2',$Dest)
function Remote($cmd){$r=@(& $Exe @base $cmd);if($LASTEXITCODE -ne 0){throw "SSH Fehler ($LASTEXITCODE): $cmd"};return $r}
function Guard { $r=Remote 'if [ -e /tmp/diversion.lock ]; then p=$(sed -n "2p" /tmp/diversion.lock); t=$(sed -n "3p" /tmp/diversion.lock); case "$p:$t" in *[!0-9:]*|:*|*:) exit 3;; esac; [ ! -d /proc/$p ] || exit 3; [ $(($(date +%s)-t)) -ge 60 ] || exit 3; fi; echo OK';if($r -notcontains 'OK'){throw 'Diversion Update aktiv'}}
function HashRemote($path){$r=Remote "md5sum '$path'";if(($r -join '') -notmatch '^([a-fA-F0-9]{32})\s'){throw "Pruefsumme fehlt: $path"};return $Matches[1].ToLowerInvariant()}
# A new source is listed before Diversion has downloaded it: skip it instead of stopping the whole index.
function HashSource($path){$r=Remote "if [ -s '$path' ]; then md5sum '$path'; else echo MISSING; fi";if(($r -join '') -eq 'MISSING'){return 'MISSING'};if(($r -join '') -notmatch '^([a-fA-F0-9]{32})\s'){throw "Pruefsumme fehlt: $path"};return $Matches[1].ToLowerInvariant()}
function HashAll($paths){for($i=0;$i -lt $paths.Count;$i++){if($i -lt 3){HashRemote $paths[$i]}else{HashSource $paths[$i]}}}
function Log($message){try{Add-Content -LiteralPath (Join-Path $Cache 'Filter-Sync.log') -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss')+' '+$message)}catch{}}
function Fetch($path,$hash){
 $file=Join-Path $Cache "$hash.raw"
 if((Test-Path -LiteralPath $file) -and (Get-FileHash -LiteralPath $file -Algorithm MD5).Hash -eq $hash){return $file}
 if($path -notmatch '^/[a-zA-Z0-9_./:@+%~,-]+$' -or $Dest -notmatch '^[a-zA-Z0-9_.-]+@[a-zA-Z0-9_.-]+$'){throw 'Unsicherer SCP-Pfad'}
 $tmp="$file.$PID.tmp"; $p=New-Object Diagnostics.Process
 $p.StartInfo.FileName=$ScpExe
 $p.StartInfo.Arguments='-O -P 22 -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 "'+$Dest+':'+$path+'" "'+$tmp+'"'
 $p.StartInfo.UseShellExecute=$false;$p.StartInfo.RedirectStandardOutput=$true;$p.StartInfo.RedirectStandardError=$true;$p.StartInfo.CreateNoWindow=$true
 Log "SCP START $path"
 try {
  [void]$p.Start();$out=$p.StandardOutput.ReadToEndAsync();$err=$p.StandardError.ReadToEndAsync()
  if(-not $p.WaitForExit(60000)){try{$p.Kill()}catch{};throw "SCP Zeitlimit: $path"}
  if(-not $err.Wait(2000) -or -not $out.Wait(2000)){throw "SCP Ausgabe Zeitlimit: $path"}
  if($p.ExitCode -ne 0){throw "SCP Fehler $($p.ExitCode): $($err.Result)"}
  if((Get-FileHash -LiteralPath $tmp -Algorithm MD5).Hash -ne $hash){throw "MD5 falsch: $path"}
  Move-Item -LiteralPath $tmp -Destination $file -Force
  Log "SCP OK $path"
 } finally {$p.Dispose();if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force}}
 return $file
}
$mutex=$null;$ownsMutex=$false
try {
 New-Item -ItemType Directory -Force $Cache | Out-Null
 $mutex=New-Object System.Threading.Mutex($false,'Local\DiversionMonitor-FilterIndex60')
 try {$ownsMutex=$mutex.WaitOne(0)} catch [System.Threading.AbandonedMutexException] {$ownsMutex=$true}
 if(-not $ownsMutex){Log 'Synchronisierung bereits aktiv';return 'BUSY'}
 Log "Synchronisierung gestartet"
 foreach($v in @($Exe,$Cache,$SourceFile,$ScpExe)){if([string]::IsNullOrWhiteSpace($v)){throw "Leerer Startpfad im Filterjob"}}
 foreach($v in @($Exe,$SourceFile,$ScpExe)){if(!(Test-Path -LiteralPath $v -PathType Leaf)){throw "Startdatei fehlt: $v"}}
 Guard
 $root='/opt/share/diversion';$hosts="$root/list/hostslist";$rules="$root/list/blockinglist.conf"
 $hh=HashRemote $hosts;$hf=Fetch $hosts $hh
 $urls=@(Get-Content $hf | ForEach-Object {($_ -replace '#.*$','').Trim() -split '\s+'} | Where-Object {$_} | Sort-Object -Unique)
 $paths=@($hosts,$rules,"$root/list/allowlist.conf")
 foreach($url in $urls){$name=$url -replace '^https?://','' -replace '[/\?]','-' -replace '=.*$','';if($name -notmatch '^[a-zA-Z0-9_.:@+%~,-]+$'){throw "Unbekannter Dateiname: $name"};$paths+= "$root/backup/hostsfile_$name"}
 $hashes=@(HashAll $paths);if($hashes[0] -ne $hh){throw 'Quellenliste geaendert'}
 $stamp=($hashes -join ',');$pointer=Join-Path $Cache 'current.txt'
 if(Test-Path $pointer){$old=(Get-Content $pointer -Raw).Trim();$dir=Join-Path $Cache $old;if((Test-Path "$dir\stamp.txt") -and (Get-Content "$dir\stamp.txt" -Raw).Trim() -eq $stamp -and (Test-Path "$dir\index.tsv") -and (Test-Path "$dir\names.txt") -and (Get-FileHash "$dir\index.tsv").Hash -eq (Get-Content "$dir\index.sha" -Raw).Trim() -and (Get-FileHash "$dir\names.txt").Hash -eq (Get-Content "$dir\names.sha" -Raw).Trim()){Log 'Index unveraendert';return 'UNCHANGED'}}
 Log "C# START $SourceFile"; Add-Type -Path $SourceFile;$builder=New-Object DiversionFilterIndex
 $rf=Fetch $rules $hashes[1]
 for($i=0;$i -lt $urls.Count;$i++){if($hashes[$i+3] -eq 'MISSING'){Log "Quelle noch nicht geladen, uebersprungen: $($urls[$i])";continue};$file=Fetch $paths[$i+3] $hashes[$i+3];$builder.AddSource($file,$i)}
 $gen='gen-'+[guid]::NewGuid().ToString('N');$dir=Join-Path $Cache $gen;New-Item -ItemType Directory $dir | Out-Null
 $missing=$builder.Save($rf,"$dir\index.tsv");$urls | Set-Content -Encoding UTF8 "$dir\names.txt";if(!$urls.Count){[IO.File]::WriteAllText("$dir\names.txt",'')}
 (Get-FileHash "$dir\index.tsv").Hash | Set-Content "$dir\index.sha";(Get-FileHash "$dir\names.txt").Hash | Set-Content "$dir\names.sha"
 Guard;$after=@(HashAll $paths);Guard;if(($after -join ',') -ne $stamp){throw 'Dateien waehrend Synchronisierung geaendert'}
 Log "Index erstellt; nicht zugeordnet: $missing"
 $stamp | Set-Content "$dir\stamp.txt";$tmp="$pointer.$PID.tmp";[IO.File]::WriteAllText($tmp,$gen);if(Test-Path $pointer){[IO.File]::Replace($tmp,$pointer,($pointer+'.'+[guid]::NewGuid().ToString('N')+'.bak'))}else{[IO.File]::Move($tmp,$pointer)}
 try {
  $keep=@($gen)+@(Get-ChildItem -LiteralPath $Cache -Directory -Filter 'gen-*' | Where-Object {$_.Name -ne $gen} | Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty Name)
  Get-ChildItem -LiteralPath $Cache -Directory -Filter 'gen-*' | Where-Object {$_.Name -match '^gen-[0-9a-f]{32}$' -and $_.Name -notin $keep -and $_.LastWriteTime -lt (Get-Date).AddDays(-1)} | ForEach-Object {Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop;Log ('CACHE_PRUNED '+$_.Name)}
 } catch {Log ('CACHE_CLEANUP_ERROR '+$_.Exception.Message)}
 Log "READY"; "READY";"Nicht zugeordnet: $missing"
} catch { Log (($_ | Out-String) + $_.ScriptStackTrace); "ERROR: $($_.Exception.Message) | Zeile $($_.InvocationInfo.ScriptLineNumber)" }

finally {if($ownsMutex){$mutex.ReleaseMutex()};if($mutex){$mutex.Dispose()}}
