# Prueft alle Skripte, die auf dem Router laufen, auch die in PowerShell eingebetteten.
$ErrorActionPreference='Stop'
$src=Join-Path $PSScriptRoot '../src';$tmp=[IO.Path]::GetTempPath();$files=@(Get-ChildItem (Join-Path $src 'router') -Filter *.sh | ForEach-Object FullName)
function Cut-Script($file,$marker,$name){
 $t=[IO.File]::ReadAllText((Join-Path $src $file)).Replace("`r",'');$i=$t.IndexOf($marker);if($i -lt 0){throw "Marke fehlt in $file"}
 $i=$t.IndexOf("@'`n",$i)+3;$x=$t.Substring($i,$t.IndexOf("`n'@",$i)-$i)
 $x=$x.Replace('ACTION','AddBL').Replace('DOMAIN','example.com').Replace('#INSERT_APPLY',[IO.File]::ReadAllText((Join-Path $src 'router/dnswgc-apply.sh')))
 $p=Join-Path $tmp $name;[IO.File]::WriteAllText($p,$x);return $p
}
$files+=Cut-Script 'Monitor.ps1' "`$remote=@'" 'listenaktion.sh'
$files+=Cut-Script 'Telemetry.ps1' "metricsCommand=@'" 'telemetrie.sh'
foreach($f in $files){
 foreach($sh in @(@('busybox','ash'),@('dash'))){
  $a=@($sh | Select-Object -Skip 1)+@('-n',$f);& $sh[0] @a;if($LASTEXITCODE){throw "$($sh -join ' '): Fehler in $f"}
 }
 "OK $(Split-Path $f -Leaf)"
}
