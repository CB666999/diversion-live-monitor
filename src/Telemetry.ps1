Add-Type -Path (Join-Path $PSScriptRoot 'PortWatch.cs')
$script:watch=[PortWatch]::new($router,[int[]]@(53,5311,5312,5313,5314,5315))
# Routine values go to Telemetry.log; SelfTest.log only gets them while an action or F9 is running.
function Write-Telemetry([string]$line){
 Add-LogText 'Telemetry.log' ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff')+' '+$line)
 if($script:selfTest -or $script:mutation){Write-SelfTest $line}
}
$script:metricRetry=$script:metricLast=$script:nextReport=[datetime]::MinValue
$script:ramPeak=-1
$script:metricsCommand=@'
busy_now() {
 [ -e /tmp/diversion.lock ] || ps w | grep -q '[u]pdate-bl[.]div' && return 0
 b=$(cat /tmp/diversion-monitor.busy 2>/dev/null) && [ -n "$b" ] && kill -0 "$b" 2>/dev/null
}
# The PC may be routed to a WGC instance on port 53, so the main DNS is measured on the router, only while lists change.
( down=0
while kill -0 $$ 2>/dev/null; do
 if [ "$down" != 0 ] || busy_now; then
  s=$(date +%s)
  if nslookup www.iana.org 127.0.0.1 2>/dev/null | awk '/^Name:/{f=1;next} f&&/^Address/{ok=1} END{exit !ok}'; then
   [ "$down" = 0 ] || echo "MAINDNS $((s-down))"
   down=0
  elif [ "$down" = 0 ]; then down=$s; fi
 fi
 sleep 1
done ) &
n=0
while :; do
 ram=$(awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2} END {if(t && a)printf "%d",100*(t-a)/t;else print "-"}' /proc/meminfo)
 ids=$(pidof dnsmasq | tr ' ' '\n' | sort -n | tr '\n' ',')
 busy=0
 if [ -e /tmp/diversion.lock ] || ps w | grep -q '[u]pdate-bl[.]div'; then busy=1; fi
 up=""; [ ! -f /jffs/dnswgc/enabled ] || for i in 1 2 3 4 5; do [ ! -e "/sys/class/net/wgc$i" ] || up="$up$i,"; done
 echo "TUNNELS ${up:--}"
 echo "M $(date +%s) $ram $busy ${ids:--}"
 if [ "$n" = 0 ]; then
  count=$(ipset list diversion_doh4 2>/dev/null | awk '/^Number of entries:/ {print $4;exit}')
  hits=$(iptables -nxvL DOH_GUARD_LAN 2>/dev/null | awk '$3=="DROP"||$3=="REJECT"{s+=$1;k++} END{if(k)printf "%.0f",s}')
  auto=0
  cru l | grep -q DoHGuard10 && auto=1
  pc=${SSH_CLIENT%% *}
  via=$(ip rule show 2>/dev/null | sed -n "s/.*from $pc lookup wgc\([1-5]\).*/WGC\1/p" | head -1)
  echo "PATH ${via:-Haupt-DNS}"
  echo "GUARD IPs=${count:--} packets=${hits:--} scheduled=$auto"
 fi
 n=$(((n+1)%15))
 sleep 2 || break
done
'@
# One line when everything is fine, details only when queries were lost.
function Write-Ports([string]$label){
 $rows=@($script:watch.Report())
 if($script:watch.Clean -and $script:watch.Stable){Write-SelfTest "$label PORTS $(@($script:watch.Ports).Count) LOST=0"}else{foreach($row in $rows){Write-SelfTest "$label $row"}}
}
function Update-Telemetry {
 $now=Get-Date
 $script:watch.Fast=[bool]($script:watch.Recovering -or $script:mutation -or $script:selfTest -or $script:selfTestRequested -or $script:filterJob -or $script:routerBusy)
 while($line=$script:watch.Pop()){Write-SelfTest $line;Add-LogText 'Telemetry.log' $line}
 if($now -ge $script:nextReport){
  $script:nextReport=$now.AddMinutes(1)
  foreach($line in $script:watch.Report()){Add-LogText 'Telemetry.log' ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff')+" WINDOW $line")}
 }
 if(!$script:metricJob -and $now -ge $script:metricRetry){
  $payload=[Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($script:metricsCommand.Replace("`r",'')))
  $script:metricLast=$now
  $script:metricJob=Start-Job -ArgumentList $ssh.Source,$target,$payload -ScriptBlock {param($exe,$dest,$code)
   & $exe -T -p 22 -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=10 -o ServerAliveCountMax=2 $dest "printf '%s' '$code' | base64 -d | /bin/sh"
  }
 }
 if(!$script:metricJob){return}
 foreach($line in @(Receive-Job $script:metricJob -ErrorAction SilentlyContinue)){
  if($line -like 'GUARD *'){Add-LogText 'Telemetry.log' ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff')+' '+$line);continue}
  if($line -match '^TUNNELS ([1-5,]+|-)$'){
   if($script:lastTunnels -ne $Matches[1]){$script:lastTunnels=$Matches[1];Write-Telemetry $line;$script:watch.SetTunnels([int[]]@($Matches[1].Split(',') | Where-Object {$_ -match '^[1-5]$'}))}
   continue
  }
  if($line -match '^PATH (WGC[1-5]|Haupt-DNS)$'){
   if($script:lastPath -ne $Matches[1]){$script:lastPath=$Matches[1];Write-Telemetry "UDP=53 von diesem PC misst: $($script:lastPath)"}
   continue
  }
  if($line -match '^MAINDNS (\d+)$'){
   $sec=[int]$Matches[1];Write-SelfTest "MAIN_DNS neu gestartet, ohne Antwort etwa $sec s (Geraete ohne VPN-Zuordnung)";Add-LogText 'Telemetry.log' ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff')+" MAINDNS $sec")
   if($script:selfTest){$script:selfTest.MainOut=[Math]::Max([int]$script:selfTest.MainOut,$sec)}
   continue
  }
  if($line -notmatch '^M (\d+) (\d+|-) ([01]) ([0-9,]+|-)$'){continue}
  $stamp=$Matches[1]
  $ram=$Matches[2]
  $script:routerBusy=$Matches[3] -eq '1'
  $ids=$Matches[4]
  $script:metricLast=$now
  if($script:lastIds -ne $ids){
   $tag=if($script:lastIds){'PID_CHANGE'}else{'BASELINE'}
   Write-Telemetry "DNSMASQ $tag router_epoch=$stamp pids=$ids action=$($script:mutationAction) running=$([bool]$script:mutation)"
   $script:lastIds=$ids
  }
  if($script:routerBusy -or $script:filterJob){
   if($ram -ne '-' -and [int]$ram -gt $script:ramPeak){
    $script:ramPeak=[int]$ram
    Write-Telemetry "RAM peak=$ram% router_busy=$script:routerBusy local_sync=$([bool]$script:filterJob)"
   }
   $script:tracking=$true
  }elseif($script:tracking){
   Write-Telemetry "RAM end peak_percent=$script:ramPeak"
   $script:ramPeak=-1
   $script:tracking=$false
  }
 }
 if($script:metricJob.State -in 'Completed','Stopped','Failed' -or ($now-$script:metricLast).TotalSeconds -gt 30){
  Remove-Job $script:metricJob -Force
  $script:metricJob=$null
  $script:metricRetry=$now.AddSeconds(15)
  $script:lastIds=$null
  $script:routerBusy=$false
  Write-Telemetry 'METRICS disconnected; retry in 15s'
 }
}
function Test-PortGate([string]$action) {
 if($script:watch.Ready){return $true}
 # Only a new block needs healthy DNS. Releasing or removing an entry may be the repair.
 if($action -ne 'AddBL'){Write-SelfTest "WARN DNS ports not ready; $action allowed as repair";return $true}
 $script:actionNotice='DNS noch nicht bereit - neue Sperre erst danach moeglich'
 Write-SelfTest 'STOP DNS ports not ready'
 return $false
}
