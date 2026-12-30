param([string]$Server,[string]$Domain,[string]$StopFile)
$ErrorActionPreference='Stop'
$clock=[Diagnostics.Stopwatch]::StartNew();$okCount=0;$failCount=0;$run=0;$maxRun=0;$ready=$false;$failSince=$null;$maxOut=0
while(-not (Test-Path -LiteralPath $StopFile) -and $clock.Elapsed.TotalMinutes -lt 15){
 $sw=[Diagnostics.Stopwatch]::StartNew();$udp=$null;$ok=$false
 try {
  $id=Get-Random -Minimum 1 -Maximum 65536
  $q=New-Object 'System.Collections.Generic.List[byte]'
  $q.AddRange([byte[]]@(($id -shr 8),($id -band 255),1,0,0,1,0,0,0,0,0,0))
  foreach($label in $Domain.Split('.')){$q.Add([byte]$label.Length);$q.AddRange([Text.Encoding]::ASCII.GetBytes($label))}
  $q.AddRange([byte[]]@(0,0,1,0,1));$b=$q.ToArray()
  $udp=New-Object Net.Sockets.UdpClient;$udp.Client.ReceiveTimeout=1000;$udp.Connect($Server,53)
  [void]$udp.Send($b,$b.Length);$ep=New-Object Net.IPEndPoint ([Net.IPAddress]::Any),0;$r=$udp.Receive([ref]$ep)
  if($r.Length -ge $b.Length -and $r[0] -eq $b[0] -and $r[1] -eq $b[1] -and ($r[2] -band 128) -and -not ($r[2] -band 2) -and ($r[3] -band 15) -eq 0 -and ($r[6] -or $r[7])){
   $same=$true;for($j=12;$j -lt $b.Length;$j++){if($r[$j] -ne $b[$j]){$same=$false;break}}
   if($same){$p=$b.Length;$count=256*[int]$r[6]+[int]$r[7];for($k=0;$k -lt $count;$k++){
    while($p -lt $r.Length -and $r[$p] -ne 0){if(($r[$p] -band 192) -eq 192){$p++;break};$p+=1+[int]$r[$p]};$p++;if($p+10 -gt $r.Length){break}
    $typ=256*[int]$r[$p]+[int]$r[$p+1];$len=256*[int]$r[$p+8]+[int]$r[$p+9];$p+=10;if($p+$len -gt $r.Length){break}
    if($typ -eq 1 -and $len -eq 4 -and ($r[$p] -or $r[$p+1] -or $r[$p+2] -or $r[$p+3])){$ok=$true;break};$p+=$len
   }}
  }
 }catch{}finally{if($udp){$udp.Close()}}
 $began=$clock.ElapsedMilliseconds-$sw.ElapsedMilliseconds
 if($ok){$okCount++;$run++;$state='OK';if($null -ne $failSince){$maxOut=[Math]::Max($maxOut,$clock.ElapsedMilliseconds-$failSince);$failSince=$null}}else{$failCount++;$run=0;$ready=$false;$state='FAIL';if($null -eq $failSince){$failSince=$began}}
 if($run -gt $maxRun){$maxRun=$run}
 "HEALTH_SAMPLE $([DateTime]::UtcNow.Ticks) $state $($sw.ElapsedMilliseconds) $Domain"
 if(-not $ready -and $run -ge 10){$ready=$true;'HEALTH_READY'}
 Start-Sleep -Milliseconds 250
}
if($null -ne $failSince){$maxOut=[Math]::Max($maxOut,$clock.ElapsedMilliseconds-$failSince)}
"HEALTH_SUMMARY domain=$Domain ok=$okCount failed=$failCount maxConsecutiveOK=$maxRun maxOutageMs=$maxOut"
