Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$script:dataDir=Join-Path $env:LOCALAPPDATA 'DiversionMonitor';[void][IO.Directory]::CreateDirectory($script:dataDir)
try {
$ErrorActionPreference='Stop'
# Router access is stored per Windows user, never in the program files.
function Test-RouterSettings($s){return ([string]$s.User -match '^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$' -and [string]$s.Router -match '^[a-zA-Z0-9][a-zA-Z0-9.-]*$')}
$settingsFile=Join-Path $script:dataDir 'Router.json';$settings=$null
if(Test-Path -LiteralPath $settingsFile){try{$settings=Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json}catch{$settings=$null}}
if(-not (Test-RouterSettings $settings)){
 $ask=New-Object Windows.Forms.Form;$ask.Text='Diversion Live Monitor - Router';$ask.ClientSize=New-Object Drawing.Size(400,190);$ask.FormBorderStyle='FixedDialog';$ask.MaximizeBox=$false;$ask.MinimizeBox=$false;$ask.StartPosition='CenterScreen';$ask.Font=New-Object Drawing.Font('Segoe UI',10);$ask.BackColor='White'
 $l1=New-Object Windows.Forms.Label;$l1.Text='Router-Adresse:';$l1.SetBounds(16,20,130,24);$t1=New-Object Windows.Forms.TextBox;$t1.SetBounds(150,17,230,26);$t1.Text='192.168.50.1'
 $l2=New-Object Windows.Forms.Label;$l2.Text='SSH-Benutzer:';$l2.SetBounds(16,58,130,24);$t2=New-Object Windows.Forms.TextBox;$t2.SetBounds(150,55,230,26)
 $l3=New-Object Windows.Forms.Label;$l3.Text='Anmeldung per SSH-Schlüssel, ohne Passwort.';$l3.SetBounds(16,95,370,24);$l3.ForeColor='#64748b'
 $ok=New-Object Windows.Forms.Button;$ok.Text='Speichern';$ok.SetBounds(270,140,110,32);$ask.AcceptButton=$ok
 $ok.Add_Click({if(Test-RouterSettings @{User=$t2.Text.Trim();Router=$t1.Text.Trim()}){$ask.DialogResult='OK'}else{$l3.Text='Bitte gültige Adresse und gültigen Benutzer eingeben.';$l3.ForeColor='#b91c1c'}})
 $ask.Controls.AddRange(@($t1,$t2,$ok,$l1,$l2,$l3));$ask.ActiveControl=$t2
 $answer=$ask.ShowDialog();$settings=[pscustomobject]@{Router=$t1.Text.Trim();User=$t2.Text.Trim()};$ask.Dispose()
 if($answer -ne 'OK'){exit 0}
 [IO.File]::WriteAllText($settingsFile,($settings | ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
}
$user=[string]$settings.User;$router=[string]$settings.Router
$target="$user@$router"
$ssh=Get-Command ssh.exe -ErrorAction Stop
$script:filterSource=Join-Path $PSScriptRoot "FilterIndex.cs"
$script:filterScp=(Get-Command scp.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$base=@('-p','22','-o','BatchMode=yes','-o','ConnectTimeout=5',$target)

$f=New-Object Windows.Forms.Form
$f.Text='Diversion Live Monitor';$f.Size=New-Object Drawing.Size(1370,760);$f.BackColor='#f3f6fb';$f.ForeColor='#334155';$f.Font=New-Object Drawing.Font('Segoe UI',10)
$iconPath=Join-Path $PSScriptRoot 'Diversion.ico'
if(Test-Path $iconPath){$f.Icon=New-Object Drawing.Icon($iconPath)}
$top=New-Object Windows.Forms.Panel;$top.Dock='Fill';$top.Padding=New-Object Windows.Forms.Padding(4);$top.Font=New-Object Drawing.Font('Segoe UI',9)
$search=New-Object Windows.Forms.TextBox;$search.Width=250;$search.BorderStyle='FixedSingle'
$mode=New-Object Windows.Forms.ComboBox;$mode.DropDownStyle='DropDownList';[void]$mode.Items.AddRange(@('Alle','Geblockt','Erlaubt'));$mode.SelectedIndex=0
$status=New-Object Windows.Forms.Label;$status.AutoSize=$false;$status.Width=850;$status.Height=24;$status.AutoEllipsis=$true;$status.Text='Verbinde ...'
$domainInput=New-Object Windows.Forms.TextBox;$domainInput.Width=190
$domainInput.Text=''
foreach($ctl in @($search,$mode,$domainInput)){$ctl.BackColor='#f8fafc';$ctl.ForeColor='#334155'}
$heading=New-Object Windows.Forms.Label;$heading.Text='Diversion  /  Netzwerkmonitor';$heading.Font=New-Object Drawing.Font('Segoe UI',13,[Drawing.FontStyle]::Bold);$heading.ForeColor='#007bff';$heading.Width=850;$heading.Height=25

$searchLabel=New-Object Windows.Forms.Label;$searchLabel.Text='Suche:';$searchLabel.AutoSize=$true
$inputLabel=New-Object Windows.Forms.Label;$inputLabel.Text='Domain:';$inputLabel.AutoSize=$true
$filterBar=New-Object Windows.Forms.FlowLayoutPanel;$filterBar.AutoSize=$true;$filterBar.WrapContents=$false;$filterBar.Margin=New-Object Windows.Forms.Padding(0)
function Set-FluentButton($control,[int]$width){
 $control.AutoSize=$false;$control.Size=New-Object Drawing.Size($width,34)
 $control.FlatStyle='Flat';$control.FlatAppearance.BorderSize=0;$control.UseVisualStyleBackColor=$false
 $control.FlatAppearance.MouseOverBackColor='#e5edf8';$control.FlatAppearance.MouseDownBackColor='#cbdcf5'
 $control.BackColor='White';$control.ForeColor='#334155';$control.Margin=New-Object Windows.Forms.Padding(3,2,3,2)
 $control.Font=New-Object Drawing.Font('Segoe UI',9)
 $path=New-Object Drawing.Drawing2D.GraphicsPath
 $w=$control.Width;$h=$control.Height;$r=12
 $path.AddArc(0,0,$r,$r,180,90);$path.AddArc(($w-$r),0,$r,$r,270,90);$path.AddArc(($w-$r),($h-$r),$r,$r,0,90);$path.AddArc(0,($h-$r),$r,$r,90,90);$path.CloseFigure()
 $control.Region=New-Object Drawing.Region($path);$path.Dispose()
}
$filterButtons=@{}
foreach($name in @('Alle','Geblockt','Erlaubt')){
 $b=New-Object Windows.Forms.Button;$b.Text=$name;$b.Tag=$name;$b.Size=New-Object Drawing.Size(95,29);$b.FlatStyle='Flat';$b.FlatAppearance.BorderSize=0;Set-FluentButton $b 125;$b.BackColor=if($name -eq 'Alle'){'#0755b5'}else{'White'};$b.ForeColor=if($name -eq 'Alle'){'White'}else{'#334155'};$b.Add_Click({param($sender,$e) $mode.SelectedItem=$sender.Tag});$filterButtons[$name]=$b;$filterBar.Controls.Add($b)
}
function New-RoundedPath([int]$x,[int]$y,[int]$w,[int]$h,[int]$d){
 $p=New-Object Drawing.Drawing2D.GraphicsPath
 $p.AddArc($x,$y,$d,$d,180,90);$p.AddArc(($x+$w-$d),$y,$d,$d,270,90);$p.AddArc(($x+$w-$d),($y+$h-$d),$d,$d,0,90);$p.AddArc($x,($y+$h-$d),$d,$d,90,90);$p.CloseFigure();return $p
}
function New-FluentInput($field,[int]$width,[string]$kind){
 $panel=New-Object Windows.Forms.Panel;$panel.Size=New-Object Drawing.Size($width,34);$panel.BackColor='White';$panel.Margin=New-Object Windows.Forms.Padding(3,2,3,2);$panel.Tag=$kind
 $path=New-RoundedPath 0 0 $width 34 12;$panel.Region=New-Object Drawing.Region($path);$path.Dispose()
 $field.BorderStyle='None';$field.BackColor='White';$field.Font=New-Object Drawing.Font('Segoe UI',9);$field.Location=New-Object Drawing.Point(34,8);$field.Width=$width-46
 $panel.Controls.Add($field)
 $panel.Add_Paint({param($sender,$e)
  $e.Graphics.SmoothingMode=[Drawing.Drawing2D.SmoothingMode]::AntiAlias
  if($sender.Controls[0].Focused){$p=New-RoundedPath 1 1 ($sender.Width-3) ($sender.Height-3) 12;$pen=New-Object Drawing.Pen([Drawing.ColorTranslator]::FromHtml('#93c5fd'));$e.Graphics.DrawPath($pen,$p);$pen.Dispose();$p.Dispose()}
  $pen=New-Object Drawing.Pen([Drawing.ColorTranslator]::FromHtml('#64748b'),1.5)
  if($sender.Tag -eq 'search'){$e.Graphics.DrawEllipse($pen,11,10,10,10);$e.Graphics.DrawLine($pen,19,18,24,23)}else{$e.Graphics.DrawEllipse($pen,10,9,15,15);$e.Graphics.DrawEllipse($pen,15,9,5,15);$e.Graphics.DrawLine($pen,10,16,25,16)};$pen.Dispose()
 })
 $field.Add_Enter({param($sender,$e) $sender.Parent.Invalidate()});$field.Add_Leave({param($sender,$e) $sender.Parent.Invalidate()});$panel.Add_Click({param($sender,$e) [void]$sender.Controls[0].Focus()})
 return $panel
}
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class MonitorCue { [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, string l);
 [DllImport("shell32.dll", CharSet=CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id); }
'@
# Same identity as the installed shortcuts: own taskbar button, can be pinned.
try{[void][MonitorCue]::SetCurrentProcessExplicitAppUserModelID('Diversion.LiveMonitor')}catch{}
[void][MonitorCue]::SendMessage($search.Handle,0x1501,[IntPtr]::Zero,'Domain suchen ...')
[void][MonitorCue]::SendMessage($domainInput.Handle,0x1501,[IntPtr]::Zero,'Domain eingeben ...')
$searchBox=New-FluentInput $search 396 'search'

$f.Add_Shown({[void][MonitorCue]::SendMessage($search.Handle,0x1501,[IntPtr]::Zero,'Domain suchen ...');[void][MonitorCue]::SendMessage($domainInput.Handle,0x1501,[IntPtr]::Zero,'Domain eingeben ...')})
$searchLabel.Text='Domain suchen:';$searchLabel.Margin=New-Object Windows.Forms.Padding(3,10,3,0)
$inputLabel.Margin=New-Object Windows.Forms.Padding(3,10,3,0)
$top.Controls.Add($filterBar);
$actions=New-Object Windows.Forms.FlowLayoutPanel;$actions.AutoSize=$true;$actions.WrapContents=$false;$actions.Margin=New-Object Windows.Forms.Padding(0)
$actionSpacer=New-Object Windows.Forms.Panel;$actionSpacer.Size=New-Object Drawing.Size(0,34);$actionSpacer.Margin=New-Object Windows.Forms.Padding(0);$actions.Controls.AddRange(@($searchBox,$actionSpacer));$top.Controls.Add($actions);
$allowCount=New-Object Windows.Forms.Label;$denyCount=New-Object Windows.Forms.Label
foreach($c in @($allowCount,$denyCount)){$c.Size=New-Object Drawing.Size(170,34);$c.Margin=New-Object Windows.Forms.Padding(3,2,3,2);$c.TextAlign='MiddleCenter';$p=New-RoundedPath 0 0 170 34 12;$c.Region=New-Object Drawing.Region($p);$p.Dispose()}
$allowCount.Text='Allowlist: ?';$allowCount.BackColor='#15803d';$allowCount.ForeColor='White'
$denyCount.Text='Denylist: ?';$denyCount.BackColor='#dc2626';$denyCount.ForeColor='White'
$grid=New-Object Windows.Forms.DataGridView;$grid.Dock='Fill';$grid.ReadOnly=$true;$grid.AllowUserToAddRows=$false;$grid.RowHeadersVisible=$false;$grid.AutoSizeColumnsMode='Fill';$grid.BackgroundColor='#f3f6fb';$grid.DefaultCellStyle.BackColor='#ffffff';$grid.DefaultCellStyle.ForeColor='#334155';$grid.DefaultCellStyle.SelectionBackColor='#e8f2ff';$grid.DefaultCellStyle.SelectionForeColor='#334155';$grid.RowTemplate.Height=44;$grid.BorderStyle='None';$grid.DefaultCellStyle.WrapMode="True";$grid.GridColor="#e5e7eb";$grid.CellBorderStyle="None";$grid.AlternatingRowsDefaultCellStyle.BackColor="#ffffff";$grid.EnableHeadersVisualStyles=$false;$grid.ColumnHeadersDefaultCellStyle.BackColor='#edf2f7';$grid.ColumnHeadersDefaultCellStyle.ForeColor='#334155'
[void]$grid.Columns.Add('Domain','Domain')
$bufferProperty=$grid.GetType().GetProperty('DoubleBuffered',[Reflection.BindingFlags]'Instance,NonPublic');if($bufferProperty){$bufferProperty.SetValue($grid,$true,$null)}
$grid.AllowUserToOrderColumns=$false
$grid.AutoSizeRowsMode=[Windows.Forms.DataGridViewAutoSizeRowsMode]::None
$grid.AllowUserToResizeRows=$false
$grid.RowTemplate.MinimumHeight=44
$grid.RowTemplate.Height=44
$grid.ColumnHeadersVisible=$false
$grid.Add_CellPainting({param($sender,$e)
 if($e.RowIndex -lt 0){return}
 $r=$sender.Rows[$e.RowIndex];$data=$r.Tag;if(-not $data){return}
 $e.PaintBackground($e.ClipBounds,$false)
 $e.Graphics.SmoothingMode=[Drawing.Drawing2D.SmoothingMode]::AntiAlias
 $membership=Get-Membership $data[0]
 $visual=Get-VisualState $data
 $x=$e.CellBounds.X;$y=$e.CellBounds.Y;$w=$e.CellBounds.Width
 $bg=New-Object Drawing.SolidBrush([Drawing.ColorTranslator]::FromHtml('#f3f6fb'))
 $e.Graphics.FillRectangle($bg,$e.CellBounds);$bg.Dispose()
 $card=New-RoundedPath ($x+4) ($y+2) ([Math]::Max(12,$w-8)) ($e.CellBounds.Height-4) 12
 $e.Graphics.FillPath([Drawing.Brushes]::White,$card);$pen=New-Object Drawing.Pen([Drawing.ColorTranslator]::FromHtml("#dbe3ee"));$e.Graphics.DrawPath($pen,$card);$pen.Dispose();$card.Dispose()
 if($membership -in @('Allowlist','Denylist') -or $data[1] -eq 'Gesperrt'){
  $color=if($membership -eq 'Allowlist'){'#15803d'}else{'#dc2626'}
  $brush=New-Object Drawing.SolidBrush([Drawing.ColorTranslator]::FromHtml($color))
  $stripe=New-RoundedPath ($x+5) ($y+5) 5 ($e.CellBounds.Height-10) 5
  $e.Graphics.FillPath($brush,$stripe);$stripe.Dispose();$e.Graphics.FillRectangle($brush,($x+6),($y+9),3,($e.CellBounds.Height-18))
  $brush.Dispose()
 }
 $font=New-Object Drawing.Font('Segoe UI',10)
 $muted=[Drawing.ColorTranslator]::FromHtml('#64748b')
 $dark=[Drawing.ColorTranslator]::FromHtml('#172334')
 $switchState=Get-LiveSwitchState $data
 $left=[Math]::Max(100,$w-360)
 if($switchState){
  $switchColor=switch($switchState){'On'{'#1677ff'} 'Off'{'#a3a3a3'} default{'#d4a017'}}
  $track=New-RoundedPath ($x+$w-289) ($y+12) 38 20 20
  $sb=New-Object Drawing.SolidBrush([Drawing.ColorTranslator]::FromHtml($switchColor));$e.Graphics.FillPath($sb,$track);$sb.Dispose();$track.Dispose()
  $knobX=if($switchState -eq 'On'){$x+$w-269}else{$x+$w-286}
  $e.Graphics.FillEllipse([Drawing.Brushes]::White,$knobX,($y+15),14,14)
 }
 $tilePath=New-RoundedPath ($x+18) ($y+7) 29 29 10
 $tileBrush=New-Object Drawing.SolidBrush([Drawing.ColorTranslator]::FromHtml('#e8eef6'));$e.Graphics.FillPath($tileBrush,$tilePath);$tileBrush.Dispose();$tilePath.Dispose()
 $rect=New-Object Drawing.Rectangle(($x+18),($y+7),29,29)
 [Windows.Forms.TextRenderer]::DrawText($e.Graphics,([string]$data[0]).Substring(0,1).ToUpperInvariant(),$font,$rect,$muted,([Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [Windows.Forms.TextFormatFlags]::VerticalCenter))
 $rect=New-Object Drawing.Rectangle(($x+52),($y+2),$left,23)
 [Windows.Forms.TextRenderer]::DrawText($e.Graphics,[string]$data[0],$font,$rect,$dark,'EndEllipsis')
 $rect=New-Object Drawing.Rectangle(($x+52),($y+22),$left,20)
 $detail=if($switchState -eq 'Off'){'Erlaubt | Denylist (Freigabe)'}elseif($switchState -eq 'Pending'){'Denylist | DNS-Pruefung / ausstehend'}elseif($membership -in @('Allowlist','Denylist')){$membership+' | '+$data[1]}elseif($visual -eq 'Gesperrt'){'Geblockt | '+(Get-FilterDetail $data)}elseif($visual -eq 'Erlaubt'){'Erlaubt'}else{'DNS-Status unbekannt'}
 [Windows.Forms.TextRenderer]::DrawText($e.Graphics,$detail,$f.Font,$rect,$muted,'EndEllipsis')
 $rect=New-Object Drawing.Rectangle(($x+$w-235),($y+2),195,23)
 [Windows.Forms.TextRenderer]::DrawText($e.Graphics,$(if($switchState -eq 'Off'){'Lokal freigegeben'}else{[string]$data[3]}),$f.Font,$rect,$muted,'WordBreak')
 $rect=New-Object Drawing.Rectangle(($x+$w-235),($y+22),195,20)
 [Windows.Forms.TextRenderer]::DrawText($e.Graphics,[string]$data[4],$f.Font,$rect,$muted,'EndEllipsis')
 $rect=New-Object Drawing.Rectangle(($x+$w-30),($y+10),26,30)
 [Windows.Forms.TextRenderer]::DrawText($e.Graphics,'⋮',$font,$rect,$muted,'EndEllipsis')
 $font.Dispose()
 $e.Handled=$true
})
$layout=New-Object Windows.Forms.TableLayoutPanel
$layout.Dock='Fill';$layout.ColumnCount=1;$layout.RowCount=2
$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,84))) | Out-Null
$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100))) | Out-Null
$top.AutoSize=$false;$top.Height=84;$top.Margin=New-Object Windows.Forms.Padding(0,0,0,2)
$layout.Controls.Add($top,0,0);$layout.Controls.Add($grid,0,1);$f.Controls.Add($layout)
$f.MinimumSize=New-Object Drawing.Size(1100,600)
$grid.SelectionMode='FullRowSelect';$grid.MultiSelect=$false
$script:dot=@{}
$script:mutation=$null
$script:actionNotice=''
$script:version='unbekannt'
# Shared append: a live Get-Content -Wait must never break logging.
function Add-LogText([string]$file,[string[]]$lines) {
 $dir=Join-Path $env:LOCALAPPDATA 'DiversionMonitor';[void][IO.Directory]::CreateDirectory($dir)
 $path=Join-Path $dir $file;$bytes=[Text.Encoding]::UTF8.GetBytes(($lines -join "`r`n")+"`r`n")
 for($i=0;$i -lt 5;$i++){
  try{
   if((Test-Path -LiteralPath $path) -and (Get-Item -LiteralPath $path).Length -gt 5MB){Move-Item -LiteralPath $path -Destination ($path+'.old') -Force}
   $fs=New-Object IO.FileStream($path,[IO.FileMode]::Append,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite)
   try{$fs.Write($bytes,0,$bytes.Length)}finally{$fs.Dispose()};return
  }catch{$logError=$_.Exception.Message;Start-Sleep -Milliseconds 40}
 }
 $status.Text=$file+': '+$logError
}
function Write-SwitchLog([string]$message) {Add-LogText 'Switch.log' ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss')+' '+$message)}
function Test-MutationResult($messages) {
 foreach($required in 'LIST_SAVED','WGC_APPLY_OK','MONITOR_SETTLED','DNS_HEALTH_STABLE'){
  if($messages -notcontains $required){return $false}
 }
 if($messages -match '^(LIST_ERROR|SSH_EXIT|WGC_.*(ERROR|FAILED|TIMEOUT|NOT_INSTALLED)|DNS_TARGET_UNCONFIRMED|DNS_HEALTH_NOT_STABLE|HEALTH_JOB_RESTART)'){return $false}
 return $true
}
function ChangeList($action,[string]$explicitDomain="",[bool]$managed=$false) {
 if($script:selfTest -and -not $managed){return}
 if($script:mutation){$status.Text='Eine Listenaktion laeuft bereits.';return}
 $d=$domainInput.Text.Trim().TrimEnd('.').ToLowerInvariant()
 if($explicitDomain){$d=$explicitDomain}
 if(-not $d -and $grid.CurrentRow){$d=[string]$grid.CurrentRow.Cells[0].Value}
 if($d.Length -gt 253 -or $d -notmatch '^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$' -or $d -match '^\d+(\.\d+)+$'){$status.Text='Bitte zuerst eine Domain in der DNS-Liste anklicken.';return}
 if(-not $managed -and $script:disabled.ContainsKey($d)){$status.Text='Bitte verwalteten Eintrag im Denylist-Fenster bearbeiten.';return}
 $script:actionNotice=''
 if(!(Test-PortGate $action)){$script:toggleWork=$null;if($script:selfTest){$script:selfTest.Abort=$true};return}
 $script:watch.Begin($d);$script:portWait=$null
 Write-SelfTest "BEGIN $action $d"
 Write-SwitchLog "START $action $d VERSION 8.9.2"
 $verifyMode=if($action -eq 'AddBL'){'On'}elseif($action -eq 'AddWL'){'Off'}else{'Observe'}
 if($script:toggleWork){$verifyMode='None';if($script:toggleWork.Index -eq ($script:toggleWork.Steps.Count-1)){$verifyMode=$script:toggleWork.Operation;if($verifyMode -eq 'Delete'){$verifyMode='Observe'}}}
 if($script:probeJob){Remove-Job $script:probeJob -Force;$script:probeJob=$null};[void]$script:observations.Remove($d);[void]$script:confirmed.Remove($d)
 $script:mutationDomain=$d;$script:mutationAction=$action
 $script:mutationOut=@()
 $script:mutation=Start-Job -ArgumentList $ssh.Source,$target,$action,$d,$verifyMode,$PSScriptRoot,$script:watch.Ports -ScriptBlock {param($exe,$dest,$act,$domain,$verifyMode,$monitorRoot,$ports)
 $remote=@'
set -e
D=/opt/share/diversion
. "$D/.conf/diversion.conf"
. "$D/file/helper.div"
case ACTION in
 AddWL|RemoveWL) list=allowlist; key=Diversion_lists_WlLocal; [ "$hostedWL" != on ] || { echo HOSTED_LIST; exit 1; };;
 AddBL|RemoveBL) list=denylist; key=Diversion_lists_BlLocal; [ "$hostedBL" != on ] || { echo HOSTED_LIST; exit 1; };;
esac
lock=/tmp/diversion.lock
owned_pid=0
owned_since=0
phase() { echo "PHASE $1 $(date +%s)"; }
pause_short() { sleep 0.5 2>/dev/null || sleep 1; }
trap 'rc=$?; [ "$(cat /tmp/diversion-monitor.busy 2>/dev/null)" != $$ ] || rm -f /tmp/diversion-monitor.busy; if [ "$rc" -ne 0 ]; then echo "ROUTER_EXIT $rc"; fi' EXIT
workers() {
 ps w | grep -E '[p]rocess[.]div|[e]dit_list process|[u]pdate-blocking|[d]iversion (update|blockinglist)' >/dev/null
}
clear_stale() {
 [ -f "$lock" ] || return 0
 snap=$(cat "$lock") || return 1
 lp=$(printf '%s\n' "$snap" | sed -n '2p')
 lt=$(printf '%s\n' "$snap" | sed -n '3p')
 case "$lp:$lt" in *[!0-9:]*|:*|*:) return 1;; esac
 [ "$lp" -gt 1 ] || return 1
 [ "$(printf '%s\n' "$snap" | sed -n '1p')" = 'Diversion WebUI update' ] || return 1
 # Only our own completed native invocation qualifies for early cleanup.
 if [ "$lp" = "$owned_pid" ] && [ "$lt" -ge "$owned_since" ]; then
  verified || return 1
  [ -z "$(am_settings_get Diversion_action)" ] || return 1
 else
  [ "$(($(date +%s)-lt))" -ge 60 ] || return 1
 fi
 [ ! -d "/proc/$lp" ] && ! workers || return 1
 if [ "$lp" = "$owned_pid" ]; then pause_short; else sleep 3; fi
 [ ! -d "/proc/$lp" ] && ! workers && [ "$(cat "$lock" 2>/dev/null)" = "$snap" ] || return 1
 rm "$lock" || return 1
 echo LOCK_REMOVED
}
exec 9>/tmp/diversion-monitor.lock
/usr/bin/flock -n 9 || { echo MONITOR_BUSY; exit 1; }
echo $$ > /tmp/diversion-monitor.busy
idle() {
 [ ! -e "$lock" ] && ! workers && request=$(am_settings_get Diversion_action) && [ -z "$request" ]
}
stable() {
 first=$(pidof dnsmasq) && [ -n "$first" ] || return 1
 for tick in 1 2 3 4 5; do
  sleep 1
  idle && now=$(pidof dnsmasq) && [ "$now" = "$first" ] || return 1
 done
}
finish() {
 echo LIST_SAVED
 phase WGC_APPLY
 if [ "$wgc" = 0 ]; then echo WGC_APPLY_OK; else (
 set +e
 #INSERT_APPLY
 ) || exit 1; fi
 stable && verified || { echo DNSMASQ_CHANGED; exit 1; }
 phase SETTLED
 echo MONITOR_SETTLED
 exit 0
}
phase PRECHECK

wgc=1
[ -f /jffs/dnswgc/enabled ] || { wgc=0; echo WGC_UNUSED; }

# Wait for a running update instead of failing at once; a dead lock is cleared after 60 seconds.
n=0
until idle && stable; do
  clear_stale || :
  n=$((n+1)); [ "$n" -lt 40 ] || { echo DIVERSION_BUSY; exit 1; }
  sleep 2
done
# Disconnected tunnels are skipped; the watchdog updates them when they return.
n=0
while [ "$wgc" = 1 ]; do
  old=""
  for vpn in 1 2 3 4 5; do
    [ -e "/sys/class/net/wgc$vpn" ] || continue
    [ "$(/jffs/dnswgc/dnswgc-engine.sh status "$vpn")" = aktuell ] || old="$old $vpn"
  done
  [ -n "$old" ] || break
  n=$((n+1))
  if [ "$n" -ge 60 ]; then
    echo "WGC_PRECHECK_OLD$old"
    [ ACTION != AddBL ] || { echo "WGC_PRECHECK_ERROR$old"; exit 1; }
    break
  fi
  sleep 2
done

# Read both personal lists immediately before changing anything.
cat "$D/list/allowlist" "$D/list/denylist" >/dev/null
raw="$D/list/$list"
conf="$raw.conf"
[ -r "$conf" ] || { echo RULES_UNREADABLE; exit 1; }
rule='local=/DOMAIN/'
[ "$list" != allowlist ] || rule='server=/DOMAIN/#'
verified() {
 [ -r "$raw" ] && [ -r "$conf" ] || return 1
 case ACTION in
 Add*) grep -Fxq 'DOMAIN' "$raw" && grep -Fxq "$rule" "$conf";;
 Remove*) ! grep -Fxq 'DOMAIN' "$raw" && ! grep -Fxq "$rule" "$conf";;
 esac
}
settled() {
 verified || return 1
 [ ! -e "$lock" ] || return 1
 ! workers || return 1
 return 0
}
if settled; then finish; fi
# Native denylist removal uses an unanchored regex; refuse collateral removal.
if [ ACTION = RemoveBL ]; then
 if awk -v d='DOMAIN' '$0 != d && $0 ~ d {found=1} END {exit !found}' "$raw"; then echo REMOVE_COLLISION; exit 1; fi
fi
mkdir -p "$D/monitor-backups"
cp "$raw" "$D/monitor-backups/$list.$(date +%Y%m%d-%H%M%S).$$"
idle && current=$(pidof dnsmasq) && [ "$current" = "$first" ] || { echo DIVERSION_BUSY; exit 1; }
am_settings_set "$key" "$(printf '%s\n' 'DOMAIN' | /opt/bin/base64 --wrap=0)"
am_settings_set Diversion_sub_action ACTION
am_settings_set Diversion_action "$list"
phase NATIVE_START
owned_since=$(date +%s)
/bin/sh "$D/webui/process.div" start 9>&- &
owned_pid=$!
wait "$owned_pid" || { echo PROCESS_NONZERO; exit 1; }
phase NATIVE_DONE
echo "DNSMASQ_NATIVE_DONE $(pidof dnsmasq 2>/dev/null || true)"
n=0
while [ "$n" -lt 240 ]; do
 if settled; then
  pause_short
  if verified && [ ! -e "$lock" ] && ! workers; then finish; fi
 fi
 if [ -f "$lock" ]; then clear_stale || :; fi
 n=$((n+1)); pause_short
done
echo LIST_UNCONFIRMED; exit 1
'@
  # Availability guard: independent control query, never change DNS configuration.
  $control='www.iana.org'; if($domain -eq $control -or $domain -eq 'iana.org' -or $domain.EndsWith('.iana.org') -or $control.EndsWith('.'+$domain)){$control='www.example.net'}
  $server=($dest -split '@')[-1]
  $healthFile=Join-Path ([IO.Path]::GetTempPath()) ('DiversionHealth-'+[guid]::NewGuid().ToString('N')+'.stop')
  # In-process probe: no extra PowerShell process, and an unexpected end is restarted instead of ending the check.
  $healthText=[IO.File]::ReadAllText((Join-Path $monitorRoot 'DnsHealth.ps1'))
  $hs=@{Ps=$null;Handle=$null;Out=$null;Pos=0;Starts=0}
  function Start-Health {
   $hs.Ps=[PowerShell]::Create();[void]$hs.Ps.AddScript($healthText).AddArgument($server).AddArgument($control).AddArgument($healthFile)
   $hs.Out=New-Object 'System.Management.Automation.PSDataCollection[psobject]';$in=New-Object 'System.Management.Automation.PSDataCollection[psobject]';$in.Complete()
   $hs.Pos=0;$hs.Starts++;$hs.Handle=$hs.Ps.BeginInvoke($in,$hs.Out)
  }
  function Read-Health([bool]$restart=$true) {
   $ended=$hs.Handle.IsCompleted
   while($hs.Pos -lt $hs.Out.Count){[string]$hs.Out[$hs.Pos];$hs.Pos++}
   if($ended -and $restart -and $hs.Starts -lt 20){
    $why=[string]$hs.Ps.InvocationStateInfo.State+' '+[string]$hs.Ps.InvocationStateInfo.Reason.Message
    'HEALTH_JOB_RESTART '+($why -replace '\s+',' ');$hs.Ps.Dispose();Start-Sleep -Milliseconds 300;Start-Health
   }
  }
  Start-Health
  try {
   Add-Type -Path (Join-Path $monitorRoot 'PortWatch.cs') -ErrorAction Stop
   $preflight=[PortWatch]::new($server,[int[]]@($ports))
   $preflight.Begin($domain)
   $ready=$false;$guard=[Diagnostics.Stopwatch]::StartNew()
   while($guard.Elapsed.TotalSeconds -lt $(if($act -eq 'AddBL'){60}else{20})){
    $samples=@(Read-Health)
    foreach($sample in $samples){if($sample -like 'HEALTH_JOB_RESTART*'){$ready=$false};if($sample -eq 'HEALTH_READY'){$ready=$true};if($sample -match '^HEALTH_SAMPLE \d+ FAIL '){$ready=$false};if($sample -like 'HEALTH_*'){ $sample }}
    if($ready -and $preflight.Stable){break};Start-Sleep -Milliseconds 250
   }
   # Only a new block needs healthy DNS; removals and releases must stay possible as repair.
   if(!$preflight.Stable){$preflight.Report();'PORTS_PRECHECK_FAILED';if($act -eq 'AddBL'){'LIST_ERROR';return}}
   $preflight.Close()
   if(-not $ready){'DNS_HEALTH_PRECHECK_FAILED';if($act -eq 'AddBL'){'LIST_ERROR';return}}
   $apply=[IO.File]::ReadAllText((Join-Path $monitorRoot 'router/dnswgc-apply.sh'))
   $remote=$remote.Replace('ACTION',$act).Replace('DOMAIN',$domain).Replace('#INSERT_APPLY',$apply).Replace("`r",'')
 $payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($remote))
 & $exe -p 22 -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=10 -o ServerAliveCountMax=3 $dest "printf '%s' '$payload' | base64 -d | /bin/sh"
 if($LASTEXITCODE -ne 0){"SSH_EXIT $LASTEXITCODE";'LIST_ERROR'}
 elseif($verifyMode -in @('Off','On','Observe')){
  'PHASE DNS_START '+[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  $ok=$false;$observed='Unknown';$attempts=0;$timeouts=0;$negative=0;$positive=0;$probeClock=[Diagnostics.Stopwatch]::StartNew()
  $deadline=[DateTime]::UtcNow.AddSeconds($(if($verifyMode -eq 'Observe'){30}else{90}))
  while(-not $ok -and [DateTime]::UtcNow -lt $deadline){
   $udp=$null;$attempts++
   try{
    $id=Get-Random -Minimum 1 -Maximum 65536
    $packet=New-Object 'System.Collections.Generic.List[byte]'
    $packet.AddRange([byte[]]@(($id -shr 8),($id -band 255),1,0,0,1,0,0,0,0,0,0))
    foreach($label in $domain.Split('.')){$packet.Add([byte]$label.Length);$packet.AddRange([Text.Encoding]::ASCII.GetBytes($label))}
    $packet.AddRange([byte[]]@(0,0,1,0,1))
    $udp=New-Object Net.Sockets.UdpClient
    $udp.Client.ReceiveTimeout=350
    $udp.Connect(($dest -split '@')[-1],53)
    $bytes=$packet.ToArray();[void]$udp.Send($bytes,$bytes.Length)
    $ep=New-Object Net.IPEndPoint ([Net.IPAddress]::Any),0
    $r=$udp.Receive([ref]$ep)
    if($r.Length -ge $bytes.Length -and $r[0] -eq $bytes[0] -and $r[1] -eq $bytes[1] -and ($r[2] -band 128) -and -not ($r[2] -band 2)){
     $same=$true;for($j=12;$j -lt $bytes.Length;$j++){if($r[$j] -ne $bytes[$j]){$same=$false;break}}
     if($same){
      $rcode=$r[3] -band 15
      if($rcode -eq 3){$negative++;$observed='Negative';if($verifyMode -eq 'Observe'){$ok=$false}}
      if($verifyMode -eq 'On' -and $rcode -eq 3){$ok=$true}
      if($verifyMode -in @('Off','Observe') -and $rcode -eq 0){
       $count=256*[int]$r[6]+[int]$r[7];$p=$bytes.Length
       for($k=0;$k -lt $count;$k++){
        while($p -lt $r.Length -and $r[$p] -ne 0){if(($r[$p] -band 192) -eq 192){$p++;break};$p+=1+[int]$r[$p]}
        $p++;if($p+10 -gt $r.Length){break}
        $typ=256*[int]$r[$p]+[int]$r[$p+1];$len=256*[int]$r[$p+8]+[int]$r[$p+9];$p+=10
        if($p+$len -gt $r.Length){break}
        if($typ -eq 1 -and $len -eq 4 -and ($r[$p] -or $r[$p+1] -or $r[$p+2] -or $r[$p+3])){$positive++;$observed='Allowed';$ok=$true;break};$p+=$len
       }
      }
     }
    }
   }catch{$timeouts++}finally{if($udp){$udp.Close()}}
   if(-not $ok){Start-Sleep -Milliseconds 300}
  }
  "DNS_PROBE_STATS attempts=$attempts errors=$timeouts negative=$negative positive=$positive elapsedMs=$($probeClock.ElapsedMilliseconds)"
  'PHASE DNS_DONE '+[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  if($ok){if($verifyMode -eq 'On'){'DNS_CONFIRMED_BLOCK'}elseif($observed -eq 'Allowed'){'DNS_CONFIRMED_ALLOW'}else{'DNS_CONFIRMED_NEGATIVE'}}
  if($verifyMode -eq 'Observe'){if($ok){'DNS_OBSERVED'}else{'DNS_OBSERVATION_PENDING'}}elseif($ok){'DNS_TARGET_OK'}else{'DNS_TARGET_UNCONFIRMED'}
 }
   # Require a fresh uninterrupted control window before releasing the mutation slot.
   $after=[DateTime]::UtcNow.Ticks;$stable=0;$guard.Restart()
   while($guard.Elapsed.TotalSeconds -lt 120){
    foreach($sample in @(Read-Health)){
     if($sample -like 'HEALTH_JOB_RESTART*'){$stable=0}
     if($sample -match '^HEALTH_SAMPLE (\d+) (OK|FAIL) '){if([long]$Matches[1] -ge $after){if($Matches[2] -eq 'OK'){$stable++}else{$stable=0}}}
     if($sample -like 'HEALTH_*'){$sample}
    }
    if($stable -ge 40){break};Start-Sleep -Milliseconds 250
   }
   if($stable -ge 40){'DNS_HEALTH_STABLE'}else{'DNS_HEALTH_NOT_STABLE';'LIST_ERROR'}
  } finally {
   if($preflight){$preflight.Close()}
   New-Item -ItemType File -Path $healthFile -Force | Out-Null
   [void]$hs.Handle.AsyncWaitHandle.WaitOne(5000)
   Read-Health $false
   if(-not $hs.Handle.IsCompleted){[void]$hs.Ps.BeginStop($null,$null)}else{$hs.Ps.Dispose()}
   Remove-Item -LiteralPath $healthFile -Force -ErrorAction SilentlyContinue
  }
 }
 $status.Text='Diversion verarbeitet Listenaktion ...' 
}

$script:disabled=@{};$script:toggleWork=$null
$script:toggleFile=Join-Path $env:LOCALAPPDATA 'DiversionMonitor\DenySwitch70.json'
if(Test-Path $script:toggleFile){foreach($entry in @(Get-Content $script:toggleFile -Raw | ConvertFrom-Json)){if($entry.Domain){$script:disabled[[string]$entry.Domain]=[string]$entry.State}}}
function Save-SwitchState {
 $entries=@(foreach($k in $script:disabled.Keys){[pscustomobject]@{Domain=$k;State=$script:disabled[$k]}})
 $tmp=$script:toggleFile+'.tmp';ConvertTo-Json -InputObject $entries | Set-Content -LiteralPath $tmp -Encoding UTF8
 if(Test-Path $script:toggleFile){[IO.File]::Replace($tmp,$script:toggleFile,($script:toggleFile+'.bak'))}else{[IO.File]::Move($tmp,$script:toggleFile)}
}
function Start-DenySwitch([string]$d,[string]$operation){
 if($script:mutation -or $script:toggleWork -or -not $script:listsReady){return}
 if($operation -eq 'On' -and !(Test-PortGate 'AddBL')){return}
 if($operation -eq 'Retry'){
  if(-not $script:disabled.ContainsKey($d)){return}
  switch($script:disabled[$d]){
   'PendingOff' {$operation='Off';$steps=@('AddWL','RemoveBL')}
   'PendingOn' {$operation='On';$steps=@('RemoveWL','AddBL')}
   'PendingDelete' {$operation='Delete';$steps=@('RemoveWL')}
   default {return}
  }
 }elseif($operation -eq 'Off'){
  if($script:disabled.ContainsKey($d)){return}
  foreach($a in $script:allow.Keys){if($d -eq $a -or $d.EndsWith('.'+$a) -or $a.EndsWith('.'+$d)){Write-SwitchLog "CONFLICT $d bestehende Allowlist";$status.Text='Bestehende Allowlist-Regel: Umschalten verweigert.';return}}
  $script:disabled[$d]='PendingOff';$steps=@('AddWL');if($script:deny.ContainsKey($d)){$steps+= 'RemoveBL'}
 }else{
  if(-not $script:disabled.ContainsKey($d) -or $script:disabled[$d] -ne 'Off' -or -not $script:allow.ContainsKey($d)){return}
  $script:disabled[$d]='PendingOn';$steps=@('RemoveWL','AddBL')
  if($operation -eq 'Delete'){$steps=@('RemoveWL');$script:disabled[$d]='PendingDelete'}
 }
 Save-SwitchState
 $script:toggleWork=[pscustomobject]@{Domain=$d;Operation=$operation;Steps=$steps;Index=0}
 $grid.Invalidate()
 ChangeList $steps[0] $d $true
}
function Get-LiveSwitchState($data){
 if(-not $script:listsReady -or -not $data){return}
 $d=[string]$data[0]
 if($script:disabled.ContainsKey($d)){
  if($script:disabled[$d] -eq 'Off' -and $script:allow.ContainsKey($d) -and -not $script:deny.ContainsKey($d)){return 'Off'}
  return 'Pending'
 }
 $m=Get-Membership $d
 if($m -eq 'Allowlist'){return}
 if($script:deny.ContainsKey($d) -or $data[1] -eq 'Gesperrt'){return 'On'}
}
function Show-DenySwitches {
 $dlg=New-Object Windows.Forms.Form;$dlg.Text='Denylist - Schalter';$dlg.Size=New-Object Drawing.Size(800,550);$dlg.StartPosition='CenterParent';$dlg.Font=$f.Font;$dlg.BackColor='White'
 $list=New-Object Windows.Forms.ListView;$list.Dock='Fill';$list.View='Details';$list.FullRowSelect=$true;$list.MultiSelect=$false;$list.HideSelection=$false;$list.OwnerDraw=$true
 [void]$list.Columns.Add('Domain',390);[void]$list.Columns.Add('Status',230);[void]$list.Columns.Add('EIN / AUS',90);[void]$list.Columns.Add('X',40)
 $images=New-Object Windows.Forms.ImageList;$images.ImageSize=New-Object Drawing.Size(1,36);$blank=New-Object Drawing.Bitmap(1,36);[void]$images.Images.Add($blank);$list.SmallImageList=$images
 $dlg.Controls.Add($list)
 $list.Add_DrawColumnHeader({param($sender,$e) $e.DrawDefault=$true})
 $list.Add_DrawItem({param($sender,$e) if($sender.View -ne 'Details'){$e.DrawDefault=$true}})
 $list.Add_DrawSubItem({param($sender,$e)
  $g=$e.Graphics;$r=$e.Bounds;$state=[string]$e.Item.Tag
  $bg=if($e.Item.Selected){[Drawing.Color]::FromArgb(235,243,255)}else{[Drawing.Color]::White};$brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$r);$brush.Dispose()
  if($e.ColumnIndex -eq 2){
   $g.SmoothingMode=[Drawing.Drawing2D.SmoothingMode]::AntiAlias
   $x=$r.X+($r.Width-40)/2;$y=$r.Y+($r.Height-22)/2
   $color=if($state -eq 'On'){'#1677ff'}elseif($state -eq 'Off'){'#b9bdc4'}else{'#e0b15a'}
   $brush=New-Object Drawing.SolidBrush([Drawing.ColorTranslator]::FromHtml($color));$path=New-RoundedPath ([int]$x) ([int]$y) 40 22 22;$g.FillPath($brush,$path);$path.Dispose();$brush.Dispose()
   $kx=if($state -eq 'On'){$x+21}else{$x+3};$g.FillEllipse([Drawing.Brushes]::White,[single]$kx,[single]($y+3),[single]16,[single]16)
  }else{
   $color=if($state -eq 'Off'){[Drawing.Color]::FromArgb(100,116,139)}else{[Drawing.Color]::FromArgb(51,65,85)}
   $flags=[Windows.Forms.TextFormatFlags]::VerticalCenter -bor [Windows.Forms.TextFormatFlags]::EndEllipsis -bor [Windows.Forms.TextFormatFlags]::NoPrefix
   [Windows.Forms.TextRenderer]::DrawText($g,$e.SubItem.Text,$sender.Font,$r,$color,$flags)
  }
 })
 $list.Add_MouseClick({param($sender,$e)
  if($script:selfTest){return};if($e.Button -ne 'Left' -or -not $script:listsReady -or $script:mutation -or $script:toggleWork){return}
  $hit=$sender.HitTest($e.Location);if(-not $hit.Item -or -not $hit.SubItem){return};$col=$hit.Item.SubItems.IndexOf($hit.SubItem);$d=$hit.Item.Text;$state=[string]$hit.Item.Tag
  if($state -eq 'Pending'){if($col -eq 2){Start-DenySwitch $d 'Retry'};return};if($state -notin @('On','Off')){return}
  if($col -eq 2){if($state -eq 'Off'){Start-DenySwitch $d 'On'}else{Start-DenySwitch $d 'Off'}}
  if($col -eq 3){if($state -eq 'Off'){Start-DenySwitch $d 'Delete'}else{ChangeList 'RemoveBL' $d $true}}
 })
 $dt=New-Object Windows.Forms.Timer;$dt.Interval=500;$dlg.Tag=''
 $dt.Add_Tick({
  $items=@( @($script:deny.Keys)+@($script:disabled.Keys) | Sort-Object -Unique );$lines=@(foreach($d in $items){$state=if($script:disabled.ContainsKey($d)){if($script:disabled[$d] -eq 'Off' -and $script:allow.ContainsKey($d) -and -not $script:deny.ContainsKey($d)){'Off'}else{'Pending'}}else{'On'};"$d`t$state"});$sig=$lines -join "`n"
  if($dlg.Tag -ne $sig){$sel=if($list.SelectedItems.Count){$list.SelectedItems[0].Text}else{''};$list.BeginUpdate();try{$list.Items.Clear();foreach($line in $lines){$parts=$line -split "`t",2;$it=$list.Items.Add($parts[0]);$it.Tag=$parts[1];$label=switch($parts[1]){'On'{'Gesperrt'} 'Off'{'Freigaberegel vorhanden'} default{'Pruefung erforderlich'}};[void]$it.SubItems.Add($label);[void]$it.SubItems.Add('');[void]$it.SubItems.Add('X');if($parts[0] -eq $sel){$it.Selected=$true}};$dlg.Tag=$sig}finally{$list.EndUpdate()}}
  $list.Enabled=($script:listsReady -and -not $script:mutation -and -not $script:toggleWork)
 });$dt.Start();try{[void]$dlg.ShowDialog($f)}finally{$dt.Stop();$dt.Dispose();$dlg.Dispose();$images.Dispose();$blank.Dispose()}
}
$denyCount.Cursor=[Windows.Forms.Cursors]::Hand;$denyCount.Add_Click({Show-DenySwitches})
function Get-AllowLines {
 foreach($d in @($script:allow.Keys | Sort-Object)){
  if($script:disabled.ContainsKey($d)){"$d`tManaged"}else{"$d`tOwn"}
 }
}
function Show-AllowEntries {
 $dlg=New-Object Windows.Forms.Form;$dlg.Text='Allowlist';$dlg.Size=New-Object Drawing.Size(800,550);$dlg.StartPosition='CenterParent';$dlg.Font=$f.Font;$dlg.BackColor='White'
 $list=New-Object Windows.Forms.ListView;$list.Dock='Fill';$list.View='Details';$list.FullRowSelect=$true;$list.MultiSelect=$false;$list.HideSelection=$false;$list.ForeColor='#334155'
 [void]$list.Columns.Add('Domain',430);[void]$list.Columns.Add('Status',270);[void]$list.Columns.Add('X',40)
 $images=New-Object Windows.Forms.ImageList;$images.ImageSize=New-Object Drawing.Size(1,36);$blank=New-Object Drawing.Bitmap(1,36);[void]$images.Images.Add($blank);$list.SmallImageList=$images
 $info=New-Object Windows.Forms.Label;$info.Dock='Bottom';$info.Height=34;$info.TextAlign='MiddleLeft';$info.Padding=New-Object Windows.Forms.Padding(8,0,0,0);$info.ForeColor='#64748b'
 $dlg.Controls.Add($list);$dlg.Controls.Add($info);$list.BringToFront()
 $list.Add_MouseUp({param($sender,$e)
  if($script:selfTest -or $e.Button -ne 'Left' -or -not $script:listsReady -or $script:mutation -or $script:toggleWork){return}
  $hit=$sender.HitTest($e.Location);if(-not $hit.Item -or -not $hit.SubItem){return}
  if($hit.Item.SubItems.IndexOf($hit.SubItem) -eq 2 -and [string]$hit.Item.Tag -eq 'Own'){ChangeList 'RemoveWL' $hit.Item.Text $true}
 })
 $dt=New-Object Windows.Forms.Timer;$dt.Interval=500;$dlg.Tag='?'
 $updateAllow={
  $lines=@(if($script:listsReady){Get-AllowLines});$sig=$lines -join "`n"
  if($script:listsReady -and $dlg.Tag -ne $sig){
   $sel=if($list.SelectedItems.Count){$list.SelectedItems[0].Text}else{''};$list.BeginUpdate()
   try{$list.Items.Clear();foreach($line in $lines){$parts=$line -split "`t",2;$it=$list.Items.Add($parts[0]);$it.Tag=$parts[1];$own=$parts[1] -eq 'Own';[void]$it.SubItems.Add($(if($own){'Erlaubt'}else{'Freigabe durch Denylist-Schalter'}));[void]$it.SubItems.Add($(if($own){'X'}else{''}));if($parts[0] -eq $sel){$it.Selected=$true}};$dlg.Tag=$sig}finally{$list.EndUpdate()}
  }
  $busy=[bool]($script:mutation -or $script:toggleWork -or $script:selfTest)
  $list.Enabled=($script:listsReady -and -not $busy)
  $info.Text=if(-not $script:listsReady){'Listen werden geladen ...'}elseif($busy){'Änderung läuft, das dauert etwa 2 bis 3 Minuten ...'}elseif(-not $lines.Count){'Keine Einträge vorhanden.'}else{'Klick auf X entfernt den Eintrag aus der Allowlist.'}
 }
 $dt.Add_Tick($updateAllow);. $updateAllow
 $dt.Start();try{[void]$dlg.ShowDialog($f)}finally{$dt.Stop();$dt.Dispose();$dlg.Dispose();$images.Dispose();$blank.Dispose()}
}
$allowCount.Cursor=[Windows.Forms.Cursors]::Hand;$allowCount.Add_Click({Show-AllowEntries})

$menu=New-Object Windows.Forms.ContextMenuStrip
foreach($pair in @(@('Zur Allowlist','AddWL'),@('Zur Denylist','AddBL'),@('Aus Allowlist entfernen','RemoveWL'),@('Aus Denylist entfernen','RemoveBL'))){
 $item=$menu.Items.Add($pair[0]);$item.Tag=$pair[1];$item.Add_Click({param($sender,$e) ChangeList $sender.Tag})
 $btn=New-Object Windows.Forms.Button;$btn.Text=$pair[0];$btn.Tag=$pair[1];Set-FluentButton $btn $(if($pair[1] -like "Remove*"){170}else{115});if($pair[1] -in @('AddWL','RemoveWL')){$btn.BackColor='#15803d';$btn.ForeColor='White';$btn.FlatAppearance.MouseOverBackColor='#166534';$btn.FlatAppearance.MouseDownBackColor='#14532d'}else{$btn.BackColor='#dc2626';$btn.ForeColor='White';$btn.FlatAppearance.MouseOverBackColor='#b91c1c';$btn.FlatAppearance.MouseDownBackColor='#991b1b'};$btn.Add_Click({param($sender,$e) ChangeList $sender.Tag});$actions.Controls.Add($btn)
}
$refresh=New-Object Windows.Forms.Button;$refresh.Text='Refresh';$refresh.AutoSize=$true;$refresh.FlatStyle='Flat';$refresh.BackColor='#e2e8f0';Set-FluentButton $refresh 110;$refresh.Text='↻  Refresh'
$auto=New-Object Windows.Forms.CheckBox;$auto.Appearance='Button';$auto.AutoSize=$true;$auto.Checked=$true;$auto.Text='Auto-Scroll: EIN';$auto.FlatStyle='Flat';Set-FluentButton $auto 150;$auto.BackColor='#dbeafe'
$auto.Add_CheckedChanged({$auto.BackColor=if($auto.Checked){'#dbeafe'}else{'White'};$auto.Text=if($auto.Checked){'Auto-Scroll: EIN'}else{'Auto-Scroll: AUS'};if($auto.Checked -and $grid.Rows.Count){$grid.FirstDisplayedScrollingRowIndex=0}})
$filterBar.Controls.AddRange(@($refresh,$auto));$alignSpacer=New-Object Windows.Forms.Panel;$alignSpacer.Size=New-Object Drawing.Size(19,34);$alignSpacer.Margin=New-Object Windows.Forms.Padding(0);$filterBar.Controls.Add($alignSpacer);$filterBar.Controls.AddRange(@($allowCount,$denyCount))
# Fixed two-row header; identical right edges, independent of flow layout preferred size.
function Update-HeaderAlignment {
 $available=[Math]::Max(0,$top.ClientSize.Width-8)
 $base1=0;foreach($c in $filterBar.Controls){if($c -ne $alignSpacer){$base1+=$c.Width+$c.Margin.Horizontal}}
 $buttonWidth=0;foreach($c in $actions.Controls){if($c -ne $actionSpacer -and $c -ne $searchBox){$buttonWidth+=$c.Width+$c.Margin.Horizontal}}
 $newWidth=[Math]::Max(120,$available-$buttonWidth-$searchBox.Margin.Horizontal-2)
 if($searchBox.Width -ne $newWidth){$searchBox.Width=$newWidth;$search.Width=$newWidth-46;$oldRegion=$searchBox.Region;$path=New-RoundedPath 0 0 $newWidth 34 12;$searchBox.Region=New-Object Drawing.Region($path);$path.Dispose();if($oldRegion){$oldRegion.Dispose()}}
 $base2=0;foreach($c in $actions.Controls){if($c -ne $actionSpacer){$base2+=$c.Width+$c.Margin.Horizontal}}
 $alignSpacer.Width=[Math]::Max(0,$available-$base1)
 $actionSpacer.Width=[Math]::Max(0,$available-$base2)
 $filterBar.SetBounds(4,3,$available,38)
 $actions.SetBounds(4,41,$available,38)
}
$filterBar.AutoSize=$false;$actions.AutoSize=$false;$actions.FlowDirection='LeftToRight';$actions.WrapContents=$false
$top.AutoScroll=$false
$top.Add_SizeChanged({Update-HeaderAlignment});$f.Add_Shown({Update-HeaderAlignment})
$layout.RowCount=3;[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,30)));$status.Dock='Fill';$status.TextAlign='MiddleLeft';$layout.Controls.Add($status,0,2)
$grid.ContextMenuStrip=$menu
$grid.Add_CellMouseClick({param($sender,$e) if($e.RowIndex -ge 0 -and $e.Button -eq 'Left'){$domainInput.Text=[string]$grid.Rows[$e.RowIndex].Cells[0].Value;$width=$grid.Columns[0].Width;if($e.X -ge ($width-294) -and $e.X -le ($width-246)){
 $data=$grid.Rows[$e.RowIndex].Tag;$state=Get-LiveSwitchState $data
 if($script:selfTest){return};if($state -eq 'Pending'){Start-DenySwitch ([string]$data[0]) 'Retry';return}
 if($state -in @('On','Off') -and -not $script:mutation -and -not $script:toggleWork){
 $d=[string]$data[0];$op=if($state -eq 'On'){'Off'}else{'On'}
 Start-DenySwitch $d $op;$grid.InvalidateRow($e.RowIndex)
 };return
 };if($e.X -ge ($width-35)){$menu.Show([Windows.Forms.Cursor]::Position)}}})

$grid.Add_CellMouseDown({param($sender,$e) if($e.RowIndex -ge 0 -and $e.Button -eq 'Right'){$grid.CurrentCell=$grid.Rows[$e.RowIndex].Cells[0];$domainInput.Text=[string]$grid.Rows[$e.RowIndex].Cells[0].Value}})

$script:allow=@{};$script:deny=@{};$script:listsReady=$false;$script:listJob=$null;$script:listTime=[datetime]::MinValue;$script:listRetry=[datetime]::MinValue;$script:listFrame=@()
function Get-Membership([string]$domain){
 if(-not $script:listsReady){return 'Unbekannt'}
 $domain=$domain.Trim().TrimEnd('.').ToLowerInvariant()
 $parts=$domain.Split('.')
 for($i=0;$i -lt $parts.Length-1;$i++){if($script:allow.ContainsKey(($parts[$i..($parts.Length-1)] -join '.'))){return 'Allowlist'}}
 for($i=0;$i -lt $parts.Length-1;$i++){if($script:deny.ContainsKey(($parts[$i..($parts.Length-1)] -join '.'))){return 'Denylist'}}
 return 'Ohne Liste'
}
function Get-VisualState($data){
 $m=Get-Membership ([string]$data[0])
 if($m -in @('Allowlist','Denylist')){return $m}
 if($data[1] -in @('Gesperrt','Erlaubt')){return $data[1]}
 return 'Unbekannt'
}
Add-Type -Path (Join-Path $PSScriptRoot 'FilterIndex.cs')
$script:filterIndex=$null;$script:filterNames=@();$script:filterJob=$null;$script:filterTime=[datetime]::MinValue
$script:filterError='';$script:filterCache=Join-Path $env:LOCALAPPDATA 'DiversionMonitor\FilterIndex60'
function Get-FilterDetail($data){
 if($data[1] -ne 'Gesperrt'){return ''}
 if(-not $script:filterIndex){return $(if($script:filterError){$script:filterError}else{'Filterlisten werden synchronisiert'})}
 $ids=$script:filterIndex.Match([string]$data[0]);$names=@()
 foreach($i in $ids){if($i -ge 0 -and $i -lt $script:filterNames.Count){$names+=$script:filterNames[$i]}}
 if($names.Count){return (($names -join ', ')+$(if($script:filterError){' (Index nicht aktuell)'}else{''}))}
 return 'Filterliste nicht ermittelt'
}
function Get-FilterName([string]$url){
 switch -Regex ($url){
 'AdGuardDNS' {return 'AdGuard DNS'}
 'tweetfeed' {return 'TweetFeed'}
 'hagezi.*dyndns' {return 'HaGeZi DynDNS'}
 'hagezi.*hoster' {return 'HaGeZi Hoster'}
 'hagezi.*/doh\.' {return 'HaGeZi DoH'}
 'hagezi.*pro.plus' {return 'HaGeZi PRO++'}
 'hagezi.*tif' {return 'HaGeZi TIF'}
 'phishing.army' {return 'Phishing Army'}
 'AssoEchap' {return 'AssoEchap Stalkerware'}
 'ShadowWhisperer.*(?:Lists/|-)(Ads|Malware|Scam|Tracking)' {return ('ShadowWhisperer '+$Matches[1])}
 'oisd' {return 'OISD Big'}
 'hblock' {return 'hBlock'}
 'StevenBlack' {return 'StevenBlack'}
 default {return (Get-ShortListName $url)}
 }
}
# Unknown lists: never show the address, only provider and list name.
function Get-ShortListName([string]$url){
 if($url -notmatch '^[a-z]+://([^/?#]+)/?([^?#]*)'){return $url}
 $hostName=($Matches[1] -replace '^.*@','') -replace ':\d+$','';$parts=@($Matches[2].Split('/') | Where-Object {$_})
 if($hostName -match '(^|\.)(github\.com|githubusercontent\.com|gitlab\.com|codeberg\.org)$' -and $parts.Count){$owner=$parts[0]}
 elseif($hostName -match 'jsdelivr\.net$' -and $parts.Count -gt 1){$owner=$parts[1]}
 elseif($hostName -match '^([^.]+)\.(github|gitlab)\.io$'){$owner=$Matches[1]}
 else{$labels=@(($hostName -replace '^www\.','').Split('.'));$owner=if($labels.Count -gt 1 -and $hostName -notmatch '^[\d.]+$'){$labels[$labels.Count-2]}else{$hostName}}
 $file='';if($parts.Count){$file=[Uri]::UnescapeDataString($parts[-1]) -replace '\.(txt|conf|csv|list|hosts|raw)$',''}
 if(-not $file -or $file -eq $owner -or $file -match '^(hosts?|hosts?_domains|domains?|list|blocklist|raw|download|index(\.\w+)?)$'){return $owner}
 if($hostName -match '^(127\.|localhost$)'){return ($file -replace '[-_]',' ')}
 return ($owner+' '+$file)
}
try {
 $ptr=Join-Path $script:filterCache 'current.txt'
 if(Test-Path $ptr){$gen=(Get-Content $ptr -Raw).Trim();if($gen -notmatch '^gen-[a-f0-9]{32}$'){throw 'Invalid cache pointer'};$dir=Join-Path $script:filterCache $gen;if((Get-FileHash "$dir\index.tsv").Hash -ne (Get-Content "$dir\index.sha" -Raw).Trim() -or (Get-FileHash "$dir\names.txt").Hash -ne (Get-Content "$dir\names.sha" -Raw).Trim()){throw 'Cache checksum mismatch'};$next=New-Object DiversionFilterIndex;$next.Load("$dir\index.tsv");$script:filterNames=@(Get-Content "$dir\names.txt" | ForEach-Object {Get-FilterName $_});$script:filterIndex=$next;$script:filterError='Noch nicht synchronisiert'}
} catch {$script:filterError=$_.Exception.Message}
$script:observations=@{};$script:probeJob=$null;$script:probeNext=[datetime]::MinValue;$script:lastRender='';$script:rows=@();$script:confirmed=@{};$script:version='unbekannt'
function Apply-ConfirmedRows {
 foreach($r in $script:rows){
  $key=[string]$r[0];if(-not $script:confirmed.ContainsKey($key)){continue}
  $c=$script:confirmed[$key];$r[1]=$c.Kind;$r[2]=if($c.Kind -eq 'Gesperrt'){'Lokale DNS-Sperre'}else{''};$r[3]=$c.Detail;$r[4]=$c.Stamp
 }
}
function Render { 
 if($script:renderBusy){return};$script:renderBusy=$true
 try {
 Apply-ConfirmedRows
 $counts=@{'Alle'=$script:rows.Count;'Geblockt'=@($script:rows | Where-Object {$_[1] -eq 'Gesperrt'}).Count;'Erlaubt'=@($script:rows | Where-Object {$_[1] -eq 'Erlaubt'}).Count}
 foreach($name in $filterButtons.Keys){$filterButtons[$name].Text="$name ($($counts[$name]))";$filterButtons[$name].BackColor=if($mode.Text -eq $name){'#0755b5'}else{'White'};$filterButtons[$name].ForeColor=if($mode.Text -eq $name){'White'}else{'#334155'}}
 $oldIndex=$grid.FirstDisplayedScrollingRowIndex;$anchor=$null;$selected=$null
 if($oldIndex -ge 0){$anchor=[string]$grid.Rows[$oldIndex].Cells[0].Value}
 if($grid.CurrentCell){$selected=[string]$grid.Rows[$grid.CurrentCell.RowIndex].Cells[0].Value}
 $wanted=New-Object 'System.Collections.Generic.List[object]';$keys=@{}
 foreach($r in $script:rows){if(($mode.Text -eq 'Alle' -or ($mode.Text -eq 'Geblockt' -and $r[1] -eq 'Gesperrt') -or ($mode.Text -eq 'Erlaubt' -and $r[1] -eq 'Erlaubt')) -and (($r -join ' ') -like ('*'+$search.Text+'*'))){if(-not $keys.ContainsKey($r[0])){$keys[$r[0]]=$true;$wanted.Add($r)}}}
 $grid.SuspendLayout()
 try {
 for($i=$grid.Rows.Count-1;$i -ge 0;$i--){if(-not $keys.ContainsKey([string]$grid.Rows[$i].Cells[0].Value)){$grid.Rows.RemoveAt($i)}}
 $existing=@{};foreach($row in $grid.Rows){$existing[[string]$row.Cells[0].Value]=$row}
 for($i=0;$i -lt $wanted.Count;$i++){
  $r=$wanted[$i];$key=[string]$r[0];$row=$existing[$key]
  if($null -eq $row){$row=New-Object Windows.Forms.DataGridViewRow;$row.CreateCells($grid);$row.MinimumHeight=44;$row.Height=44;$row.Cells[0].Value=$key;$row.Tag=$r;$grid.Rows.Insert($i,$row)}
  elseif($row.Index -ne $i){$grid.Rows.Remove($row);$grid.Rows.Insert($i,$row)}
  if($row.Height -ne 44){$row.Height=44}
  $tip=(($r -join "`n")+"`n"+(Get-FilterDetail $r))
  if(($row.Tag -join "`t") -ne ($r -join "`t") -or $row.Cells[0].ToolTipText -ne $tip){$row.Tag=$r;$row.Cells[0].ToolTipText=$tip;$grid.InvalidateRow($i)}
 }
 if($grid.Rows.Count -gt 0){
  if($selected -and $existing.ContainsKey($selected) -and $existing[$selected].Index -ge 0){$cell=$existing[$selected].Cells[0];if($grid.CurrentCell -ne $cell){$grid.CurrentCell=$cell}}
  $idx=0;if(-not $auto.Checked){$idx=[Math]::Min([Math]::Max(0,$oldIndex),$grid.Rows.Count-1);if($anchor -and $existing.ContainsKey($anchor) -and $existing[$anchor].Index -ge 0){$idx=$existing[$anchor].Index}}
  if($grid.FirstDisplayedScrollingRowIndex -ne $idx){$grid.FirstDisplayedScrollingRowIndex=$idx}
 }
 } finally {$grid.ResumeLayout($false)}
 }
 finally {$script:renderBusy=$false}
}
$search.Add_TextChanged({$domainInput.Text='';Render});$mode.Add_SelectedIndexChanged({Render})
$cmd='tail -n 2000 /opt/var/log/dnsmasq.log'
$script:logBuffer=New-Object 'System.Collections.Generic.List[string]'
$script:streamStarted=[datetime]::MinValue
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$script:job=$null
$refresh.Add_Click({$script:filterTime=[datetime]::MinValue;$script:listTime=[datetime]::MinValue;$script:lastRender='';if($script:job){Remove-Job $script:job -Force;$script:job=$null};$script:logBuffer.Clear();$status.Text='Aktualisiere ...'})

$script:selfTest=$null;$script:selfTestRequested=$null;$script:testEvidence=$null
function Write-SelfTest($message){
 Add-LogText 'SelfTest.log' ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff')+' '+$message)
}
function Start-SelfTest {
 Write-SelfTest 'F9 REQUEST VERSION 8.9.2'
 if($script:selfTest -or $script:selfTestRequested){Write-SelfTest 'IGNORED already requested';return}
 $script:selfTestRequested=Get-Date
}
function Test-Interrupted {
 $open=$false
 foreach($name in @('SelfTest.log.old','SelfTest.log')){
  $path=Join-Path (Join-Path $env:LOCALAPPDATA 'DiversionMonitor') $name;if(-not (Test-Path -LiteralPath $path)){continue}
  foreach($line in @(Get-Content -LiteralPath $path)){if($line -match '^\S+ \S+ START example\.com'){$open=$true}elseif($line -match '^\S+ \S+ END .*restored=True'){$open=$false}}
 }
 return $open
}
function Start-QueuedSelfTest {
 if(-not $script:selfTestRequested){return}
 if(!$script:watch.Ready -or $script:mutation -or $script:toggleWork -or -not $script:listsReady){
  if(((Get-Date)-$script:selfTestRequested).TotalSeconds -gt 180){Write-SelfTest 'ABORT readiness timeout';$script:selfTestRequested=$null};return
 }
 $script:selfTestRequested=$null
 $d='example.com'
 # Leftover of an interrupted run: the log shows START (lists were clear then) without a later END.
 if(($script:allow.ContainsKey($d) -or $script:deny.ContainsKey($d) -or $script:disabled.ContainsKey($d)) -and (Test-Interrupted)){
  Write-SelfTest 'RECOVERY removing example.com left by an interrupted self-test'
  $script:testEvidence=$null;$script:selfTest=@{Index=1;Started=$false;At=(Get-Date).AddSeconds(-5);Failed=$false;Abort=$false;Lost=0;MaxOut=0;MainOut=0;Cleanup=0;Clock=$null;Steps=@('Recovery');Restart=$true};return
 }
 foreach($k in @($script:allow.Keys)+@($script:deny.Keys)+@($script:disabled.Keys)){if($k -eq $d -or $k.EndsWith('.'+$d) -or $d.EndsWith('.'+$k)){Write-SelfTest 'ABORT existing related rule';return}}
 $part='';try{$part=[string](& $ssh.Source -p 22 -o BatchMode=yes -o ConnectTimeout=5 $target 'if [ -f /jffs/dnswgc/enabled ]; then echo WGC_INSTALLED; else echo WGC_NOT_INSTALLED; fi')}catch{}
 if($part -notmatch 'WGC_INSTALLED'){Write-SelfTest 'ABORT Router-Teil fehlt oder Router nicht erreichbar. Zuerst: Router-Setup.ps1 -Aktion Installieren';$status.Text='Selbsttest: Router-Teil ist nicht installiert.';return}
 $script:testEvidence=$null;$script:selfTest=@{Index=0;Started=$false;At=Get-Date;Failed=$false;Abort=$false;Lost=0;MaxOut=0;MainOut=0;Cleanup=0;Clock=$null;Steps=@('AddBL','Off','On','RemoveBL','AddWL','RemoveWL')}
 Write-SelfTest 'START example.com; initial personal lists clear for domain'
}
function Invoke-SelfTestTick {
 if(-not $script:selfTest -or $script:mutation -or $script:toggleWork){return}
 if((-not $script:listsReady) -and ((Get-Date)-$script:selfTest.At).TotalSeconds -gt 900){
  Write-SelfTest 'STOP failed=True; Listen nicht lesbar, example.com und Schalterzustand pruefen';$script:selfTest=$null;return
 }
 if(-not $script:listsReady){return}
 $t=$script:selfTest;$d='example.com';$a=$script:allow.ContainsKey($d);$b=$script:deny.ContainsKey($d);$state=[string]$script:disabled[$d]
 if($t.Index -ge $t.Steps.Count){
  if(($a -or $b -or $state) -and $t.Cleanup -lt 6){
   # Bounded cleanup: drop the switch state, then remove the test rules. Never block the test domain again.
   if(((Get-Date)-$t.At).TotalSeconds -lt 3){return}
   $t.Cleanup++;$t.At=Get-Date;Write-SelfTest "CLEANUP $($t.Cleanup) allow=$a deny=$b state=$state"
   if($state){[void]$script:disabled.Remove($d);Save-SwitchState}
   elseif($b){ChangeList 'RemoveBL' $d $true}
   else{ChangeList 'RemoveWL' $d $true}
   return
  }
  if($a -or $b -or $state -or $t.Lost -gt 0){$t.Failed=$true}
  Write-SelfTest "END personal state restored=$(-not ($a -or $b -or $state)); failed=$($t.Failed); DNS_LOST=$($t.Lost); MAX_OUTAGE_MS=$($t.MaxOut); MAIN_DNS_OUTAGE_S=$($t.MainOut)";$script:selfTest=$null;if($t.Restart -and -not ($a -or $b -or $state)){$script:selfTestRequested=Get-Date};return
 }
 $step=$t.Steps[$t.Index]
 if(-not $t.Started){
  $script:testEvidence=$null;$t.Abort=$false;$t.At=Get-Date;$t.Clock=[Diagnostics.Stopwatch]::StartNew();$t.Started=$true;$t.LostBefore=$t.Lost
  Write-SelfTest "STEP $step ($($t.Index+1)/$($t.Steps.Count))"
  if($step -in @('On','Off')){Start-DenySwitch $d $step}else{ChangeList $step $d $true}
  if(-not $script:mutation){Write-SelfTest "DISPATCH_FAILED $step";$t.Failed=$true;$t.Abort=$true};return
 }
 $expected=if($step -in @('AddBL','On')){'Gesperrt'}else{'Erlaubt'}
 $ruleOK=switch($step){'AddBL'{$b -and -not $a};'On'{$b -and -not $a -and -not $state};'Off'{$a -and -not $b -and $state -eq 'Off'};'RemoveBL'{-not ($a -or $b -or $state)};'AddWL'{$a -and -not $b};'RemoveWL'{-not ($a -or $b -or $state)}}
 $c=$null;if($script:testEvidence -and $script:testEvidence.At -ge $t.At){$c=$script:testEvidence};$dnsOK=$c -and $c.Kind -eq $expected -and $c.At -ge $t.At
 if(-not $t.Abort -and $ruleOK -and $dnsOK){
  if(!$t.Verifying){$t.Verifying=Get-Date;$script:watch.Verify();return}
  if(!$script:watch.Verified -and ((Get-Date)-$t.Verifying).TotalSeconds -lt 8){return}
  $t.Verifying=$null
  Write-Ports "F9 $step"
  if(!$script:watch.Stable){$t.Abort=$true;return}
  $verdict='PASS'
  if(!$script:watch.Clean -or !$script:watch.Matches(($expected -eq 'Gesperrt')) -or $t.Lost -gt $t.LostBefore){$t.Failed=$true;$verdict='FAIL'}
  $ms=[int]$t.Clock.ElapsedMilliseconds;$visual=Get-LiveSwitchState @($d,$expected)
  Write-SelfTest "$verdict $step ${ms}ms DNS=$expected switch=$visual DNS_LOST=$($t.Lost-$t.LostBefore)"
  $t.Index=[int]$t.Index+1;$t.Started=$false;$t.At=Get-Date;$t.Clock=$null;return
 }
 # No mutation is running here, so this only waits for the DNS follow-up observation.
 if($t.Abort -or ((Get-Date)-$t.At).TotalSeconds -gt 900){Write-SelfTest "FAIL $step; cleanup requested";$t.Failed=$true;$t.Index=$t.Steps.Count;$t.At=Get-Date}
}
$f.KeyPreview=$true
$f.Add_KeyDown({param($sender,$e) if($e.KeyCode -eq 'F9'){$e.Handled=$true;Start-SelfTest}})

. (Join-Path $PSScriptRoot 'Telemetry.ps1')
$timer.Add_Tick({
 if($script:tickBusy){return};$script:tickBusy=$true
 try {
 try{Update-Telemetry}catch{Write-SelfTest ("METRICS_ERROR "+$_.Exception.Message)}
 if($script:filterJob -and $script:filterJob.State -in @('Completed','Failed','Stopped')){
 $fr=@(Receive-Job $script:filterJob -ErrorAction SilentlyContinue);Remove-Job $script:filterJob -Force;$script:filterJob=$null
 if(($fr -contains 'READY') -or (($fr -contains 'UNCHANGED') -and -not $script:filterIndex)){
 $gen=(Get-Content (Join-Path $script:filterCache 'current.txt') -Raw).Trim();$dir=Join-Path $script:filterCache $gen;$next=New-Object DiversionFilterIndex;$next.Load((Join-Path $dir 'index.tsv'));$script:filterNames=@(Get-Content (Join-Path $dir 'names.txt') | ForEach-Object {Get-FilterName $_});$script:filterIndex=$next;$script:filterError=''
 }elseif($fr -notcontains 'UNCHANGED'){$script:filterError=($fr -join ' ');if(!$script:filterError){$script:filterError='Filterjob fehlgeschlagen'};Add-Content (Join-Path $script:dataDir 'Filter-Sync.log') ((Get-Date).ToString()+' '+$script:filterError)}else{$script:filterError=''}
 Render;$grid.Invalidate()
 }
 if(-not $script:filterJob -and -not $script:mutation -and -not $script:selfTest -and ((Get-Date)-$script:filterTime).TotalSeconds -ge 300){$script:filterTime=Get-Date;$script:filterJob=Start-Job -FilePath (Join-Path $PSScriptRoot 'FilterIndex.ps1') -ArgumentList $ssh.Source,$target,$script:filterCache,$script:filterSource,$script:filterScp}
 $allowCount.Text=if($script:listsReady){"Allowlist: $($script:allow.Count)"}else{"Allowlist: ?"};$denyCount.Text=if($script:listsReady){"Denylist: $(@(@($script:deny.Keys)+@($script:disabled.Keys) | Sort-Object -Unique).Count)"}else{"Denylist: ?"}
 if($script:listJob){
 $listLines=@();foreach($line in @(Receive-Job $script:listJob -ErrorAction SilentlyContinue)){
 $line=([string]$line).Trim()
 if($line -eq 'ALLOW_BEGIN'){$script:listFrame=@()}
 $script:listFrame+= $line
 if($line -eq 'LISTS_OK'){$listLines=@($script:listFrame);$script:listFrame=@();$script:listTime=Get-Date}
 }
 if($script:listJob.State -in @('Completed','Failed','Stopped')){Remove-Job $script:listJob -Force;$script:listJob=$null;$script:listsReady=$false;$script:listRetry=(Get-Date).AddSeconds(2)}
 if(((Get-Date)-$script:listTime).TotalSeconds -gt 10){$script:listsReady=$false}
 $changed=$false
 if($listLines.Count){
 $a=@{};$b=@{};$section=''
 if($listLines -contains 'LISTS_OK'){
 foreach($line in $listLines){$line=([string]$line).Trim();if($line -eq 'ALLOW_BEGIN'){$section='A';continue};if($line -eq 'DENY_BEGIN'){$section='D';continue};if($line -match '^[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+)+\.?$'){$d=$line.TrimEnd('.').ToLowerInvariant();if($section -eq 'A'){$a[$d]=$true}elseif($section -eq 'D'){$b[$d]=$true}}}
 $changed=(-not $script:listsReady -or (($script:allow.Keys | Sort-Object) -join "`n") -ne (($a.Keys | Sort-Object) -join "`n") -or (($script:deny.Keys | Sort-Object) -join "`n") -ne (($b.Keys | Sort-Object) -join "`n"));$script:allow=$a;$script:deny=$b;$script:listsReady=$true
 }
 if($changed){Render;$grid.Invalidate()}
 }
 }
 if(-not $script:listJob -and (Get-Date) -ge $script:listRetry){
 $script:listFrame=@();$script:listTime=Get-Date
 $script:listJob=Start-Job -ArgumentList $ssh.Source,$target -ScriptBlock {param($exe,$dest)
 & $exe -T -p 22 -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=15 -o ServerAliveCountMax=2 $dest 'while true; do echo ALLOW_BEGIN; cat /opt/share/diversion/list/allowlist && echo && echo DENY_BEGIN && cat /opt/share/diversion/list/denylist && echo && echo LISTS_OK; sleep 0.5 || sleep 1; done'
 }
 }

 if($script:mutation){
 $jobState=[string]$script:mutation.State;$jobErrors=@();$healthLines=@()
 foreach($line in @(Receive-Job $script:mutation -ErrorAction SilentlyContinue -ErrorVariable jobErrors)){
  $line=[string]$line
  if($line -match '^HEALTH_SAMPLE (\d+) (.+)$'){$healthLines+=((New-Object DateTime([long]$Matches[1],[DateTimeKind]::Utc)).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss.fff')+' '+$script:mutationAction+' '+$script:mutationDomain+' '+$Matches[2]);continue}
  $script:mutationOut+=$line
  if($script:selfTest -and $line -match '^(PHASE|WGC_|DNS_HEALTH|LIST_|SSH_EXIT|HEALTH_SUMMARY|HEALTH_JOB)'){
   Write-SelfTest ('   '+$script:mutationAction+': '+$line)
   if($line -match 'failed=(\d+).*maxOutageMs=(\d+)'){$script:selfTest.Lost+=[int]$Matches[1];$script:selfTest.MaxOut=[Math]::Max([int]$script:selfTest.MaxOut,[int]$Matches[2])}
  }
 }
 if($healthLines.Count){Add-LogText 'DnsHealth.log' $healthLines}
 foreach($je in $jobErrors){$script:mutationOut+='LIST_ERROR';Write-SwitchLog ('JOB_ERROR '+($je | Out-String))}
 }
 $jobDone=$script:mutation -and $jobState -in @('Completed','Failed','Stopped')
 if($jobDone -and !$script:portWait){$script:portWait=Get-Date}
 if($jobDone -and $jobState -eq 'Completed' -and !$script:watch.Stable -and ((Get-Date)-$script:portWait).TotalSeconds -lt 45){$jobDone=$false}
 if($jobDone){
 $m=@($script:mutationOut)
 Write-Ports $script:mutationAction
 if(!$script:watch.Stable){$m+='LIST_ERROR';Write-SelfTest 'PORTS_UNSTABLE'}
 if($script:selfTest -and !$script:watch.Clean){$script:selfTest.Failed=$true;$script:selfTest.Lost+=$script:watch.LostTotal;$script:selfTest.MaxOut=[Math]::Max([long]$script:selfTest.MaxOut,$script:watch.WorstMs)}
 if(-not (Test-MutationResult $m) -or -not ($m -like 'HEALTH_SUMMARY *')){$m+='LIST_ERROR'}
 $script:listsReady=$false
 if($jobState -ne 'Completed'){$m+= 'LIST_ERROR';Write-SwitchLog ('JOB_STATE '+$jobState)};Write-SwitchLog ('RESULT '+($m -join ' '));Remove-Job $script:mutation -Force;$script:mutation=$null;$script:listTime=[datetime]::MinValue
 $md=$script:mutationDomain
 if($m -notcontains 'LIST_ERROR' -and $m -contains 'LIST_SAVED' -and $m -contains 'DNS_OBSERVATION_PENDING'){$script:observations[$md]=[datetime]::UtcNow.AddMinutes(5);$script:confirmed[$md]=@{Kind='Unbekannt';Detail='DNS-Pruefung ausstehend';Stamp=(Get-Date -Format 'MMM dd HH:mm:ss');At=(Get-Date)};Render;$grid.Invalidate()}
 elseif($m -contains 'DNS_CONFIRMED_ALLOW' -or $m -contains 'DNS_CONFIRMED_BLOCK'){[void]$script:observations.Remove($md)}
 if($script:selfTest -and $m -contains 'LIST_ERROR'){Write-SelfTest 'STEP_ERROR siehe Switch.log';$script:selfTest.Failed=$true;$script:selfTest.Abort=$true}
 if($m -contains 'LIST_SAVED' -and $m -notcontains 'LIST_ERROR'){
  $kind=if($m -contains 'DNS_CONFIRMED_ALLOW'){'Erlaubt'}elseif($m -contains 'DNS_CONFIRMED_BLOCK'){'Gesperrt'}elseif($m -contains 'DNS_CONFIRMED_NEGATIVE'){'Unbekannt'}else{''}
  if($kind){if($script:selfTest -and $md -eq 'example.com'){$script:testEvidence=@{Kind=$kind;At=Get-Date}};$script:confirmed[$md]=@{Kind=$kind;Detail=$(if($kind -eq 'Gesperrt'){'Lokal gesperrt'}elseif($kind -eq 'Erlaubt'){'DNS | Bestaetigt'}else{'DNS | Negativantwort'});Stamp=([datetime]::Now.ToString('MMM dd HH:mm:ss',[Globalization.CultureInfo]::InvariantCulture));At=(Get-Date)};Render;$grid.Invalidate()}
 }
 if($script:toggleWork){
 $w=$script:toggleWork
 Write-SwitchLog ($w.Domain+' '+$w.Steps[$w.Index]+' '+($m -join ' '))
 if($m -contains 'LIST_SAVED' -and $m -notcontains 'LIST_ERROR' -and $m -notcontains 'DNS_TARGET_UNCONFIRMED'){
 $w.Index++;if($w.Index -lt $w.Steps.Count){ChangeList $w.Steps[$w.Index] $w.Domain $true}else{if($w.Operation -eq 'Off'){$script:disabled[$w.Domain]='Off'}else{[void]$script:disabled.Remove($w.Domain)};Save-SwitchState;$script:toggleWork=$null;Render;$grid.Invalidate()}
 }else{$script:toggleWork=$null;$grid.Invalidate();$script:actionNotice='Schalter nicht bestaetigt: '+$w.Domain;Write-SwitchLog ('PENDING '+$w.Domain+' '+($m -join ' '))}
 }else{
 $script:actionNotice=if($m -contains 'LIST_ERROR' -and $m -contains 'LIST_SAVED'){'Liste gespeichert, DNS-Kontrolle danach nicht bestanden - Switch.log pruefen'}elseif($m -contains 'LIST_ERROR'){'Aktion gestoppt, Liste nicht bestaetigt - Switch.log pruefen'}elseif($m -contains 'DNS_TARGET_UNCONFIRMED' -or $m -contains 'DNS_OBSERVATION_PENDING'){'Liste gespeichert - DNS noch nicht bestaetigt'}elseif($m -contains 'LIST_SAVED' -and $m -notcontains 'LIST_ERROR'){'Listenaktion gespeichert'}else{'Listenaktion nicht bestaetigt - siehe Switch.log'}
 }
 }
 if($script:probeJob -and $script:probeJob.State -in @('Completed','Failed','Stopped')){
 foreach($pr in @(Receive-Job $script:probeJob -ErrorAction SilentlyContinue)){
  if($pr.Domain -and $script:observations.ContainsKey([string]$pr.Domain) -and -not $script:mutation -and $script:listsReady -and -not $script:deny.ContainsKey([string]$pr.Domain)){
   $pd=[string]$pr.Domain;if($script:selfTest -and $pd -eq 'example.com'){$script:testEvidence=@{Kind='Erlaubt';At=Get-Date}};$script:confirmed[$pd]=@{Kind='Erlaubt';Detail='DNS | Bestaetigt';Stamp=(Get-Date -Format 'MMM dd HH:mm:ss');At=(Get-Date)};[void]$script:observations.Remove($pd);Write-SwitchLog "AUTO_DNS_ALLOW $pd";Render;$grid.Invalidate()
  }
 };Remove-Job $script:probeJob -Force;$script:probeJob=$null;$script:probeNext=(Get-Date).AddSeconds(2)
 }
 foreach($pd in @($script:observations.Keys)){if([datetime]::UtcNow -gt $script:observations[$pd]){[void]$script:observations.Remove($pd);Write-SwitchLog "AUTO_DNS_TIMEOUT $pd"}}
 if(-not $script:probeJob -and -not $script:mutation -and $script:observations.Count -and (Get-Date) -ge $script:probeNext){
  $script:probeJob=Start-Job -ArgumentList @($script:observations.Keys),$router -ScriptBlock {param($names,$server) foreach($n in $names){try{$a=Resolve-DnsName -Name $n -Server $server -Type A -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop;if(@($a | Where-Object {$_.Type -eq 'A' -and $_.IPAddress -and $_.IPAddress -ne '0.0.0.0'}).Count){[pscustomobject]@{Domain=$n}}}catch{}}}
 }
 Start-QueuedSelfTest
 Invoke-SelfTestTick
 if($script:job){
 $new=@(Receive-Job $script:job -ErrorAction SilentlyContinue)
 foreach($line in $new){if($line -match '^DOT\s+(.+)$'){$script:dot[$Matches[1]]=$true};if($line -match 'dnsmasq(?:\[\d+\])?:'){$script:logBuffer.Add([string]$line)}}
 if($script:logBuffer.Count -gt 6000){$script:logBuffer.RemoveRange(0,$script:logBuffer.Count-6000)}
 $result=@($script:logBuffer.ToArray())
 if($script:job.State -in @('Completed','Failed','Stopped')){Remove-Job $script:job -Force;$script:job=$null}
 $failure=@($result | Where-Object {$_ -match '^(LOG_NOT_FOUND|SSH_ERROR):'})
 if(-not $failure.Count -and -not @($result | Where-Object {$_ -match 'dnsmasq(?:\[\d+\])?:'}).Count){$failure=@('Keine DNS-Logzeilen empfangen. Router-Logging und DNS-Pfad pruefen.')}
 if($failure.Count){$status.Text=($failure -join ' ');$status.ForeColor='#dc3545'}else{
 $status.ForeColor='#007bff'
 if($new.Count -gt 0 -or -not $script:lastRender){
 $dot=$script:dot;foreach($l in $result){if($l -match '^DOT\t(.+)$'){$dot[$Matches[1]]=$true}}; $transport=@{}; foreach($l in $result){if($l -match 'dnsmasq(?:\[\d+\])?:.*?forwarded\s+(\S+)\s+to\s+(\S+)'){ $td=$Matches[1].TrimEnd('.').ToLowerInvariant(); $up=$Matches[2]; if($dot.ContainsKey($up)){$transport[$td]='Stubby | DoT konfiguriert'}else{$transport[$td]='DNS direkt (UDP/TCP offen)'} }}; $domains=@{}; $order=New-Object System.Collections.Generic.List[string]
 foreach($line in $result){
 $m=[regex]::Match([string]$line,'dnsmasq(?:\[\d+\])?:\s+(?:\d+\s+\S+\s+)?(\S+)\s+(\S+)\s+(?:is|from)\s+(.+)$')
 if(-not $m.Success){continue}
 $src=$m.Groups[1].Value;$domain=$m.Groups[2].Value.TrimEnd('.').ToLowerInvariant();$answer=$m.Groups[3].Value.Trim()
 if($domain -notmatch '^[a-z0-9_][a-z0-9_.-]*\.[a-z0-9_-]+$'){continue}
 $kind='Unbekannt';$filter=''
 if($src -match '(?i)(blockinglist|denylist|blacklist|yt_blacklist)'){
 $kind='Gesperrt';$filter='Lokale DNS-Sperre'
 }elseif($src -match '^(reply|cached|config)$' -and $answer -match '^(0\.0\.0\.0|::|NXDOMAIN|NODATA(?:-IPv[46])?|REFUSED)(?:\s|$)'){
 if($src -eq 'config' -and ($answer -match '^(NXDOMAIN|0\.0\.0\.0|::)(?:\s|$)')){$kind='Gesperrt';$filter='Lokale DNS-Sperre'}else{$kind='Unbekannt';$filter='Externe oder Cache-Negativantwort; keine lokale Sperre nachgewiesen'}
 }elseif($src -match '^(reply|cached|config)$' -and ($answer -match '^[0-9]+(?:\.[0-9]+){3}$|^[0-9a-f]*:[0-9a-f:]+$|^<CNAME>$')){$kind='Erlaubt'}
 elseif($src -match '(?i)(hagezi|hblock|shadowwhisperer)'){$kind='Gesperrt';$filter='Lokale DNS-Sperre'}
 elseif($src -notmatch '^query'){continue}
 if($script:confirmed.ContainsKey($domain) -and $kind -in @('Erlaubt','Gesperrt') -and $answer -ne '<CNAME>'){
  $eventTime=[datetime]::MinValue
  if([datetime]::TryParseExact(([string]$line).Substring(0,15).Replace('  ',' 0'), 'MMM dd HH:mm:ss',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$eventTime) -and $eventTime -gt $script:confirmed[$domain].At.AddSeconds(2)){[void]$script:confirmed.Remove($domain)}
 }
 if($domains.ContainsKey($domain)){
 $old=$domains[$domain]; if($kind -eq 'Unbekannt' -and $old[1] -ne 'Unbekannt'){continue}
 
 [void]$order.Remove($domain)
 }
 $domains[$domain]=@($domain,$kind,$filter,$(if($src -eq 'cached'){'DNS | Cache'}else{'DNS | Transport offen'}),([string]$line).Substring(0,[Math]::Min(15,([string]$line).Length)));$order.Add($domain)
 }
 foreach($d in $domains.Keys){if($domains[$d][1] -eq 'Gesperrt'){$domains[$d][3]='Lokal gesperrt'}elseif($domains[$d][3] -notlike '*Cache*' -and $transport.ContainsKey($d)){$domains[$d][3]=$transport[$d]}}; $order.Reverse();$script:rows=@();$seen=New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase);foreach($d in $order){if($seen.Add($d)){$script:rows+= ,($domains[$d])}};Apply-ConfirmedRows;$signature=($script:rows | ForEach-Object {$_ -join "`t"}) -join "`n";if($signature -ne $script:lastRender){Render;$script:lastRender=$signature};$status.Text='Aktualisiert '+(Get-Date -Format HH:mm:ss)+' | '+$script:rows.Count+' Domains | '+@($result | Where-Object {$_ -match 'dnsmasq(?:\[\d+\])?:'}).Count+' Logzeilen | '+$(if($script:listsReady){("Allowlist: "+$script:allow.Count+" | Denylist: "+$script:deny.Count)}else{'Listenstatus unbekannt'})

 }
 }
 }
 
 if(-not $script:job){$script:streamStarted=Get-Date;$script:job=Start-Job -ArgumentList $ssh.Source,$target -ScriptBlock {param($exe,$dest); $ErrorActionPreference='Continue'; & $exe -p 22 -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=15 -o ServerAliveCountMax=2 $dest 'for f in /etc/stubby/*.yml; do if grep -q GETDNS_TRANSPORT_TLS $f && grep -q 127.0.1.1 $f; then echo DOT 127.0.1.1; fi; done; tail -n 2000 -f /opt/var/log/dnsmasq.log'}}

 if($script:selfTestRequested){$status.Text='Selbsttest wartet auf Listen / laufende Aktion ...'}elseif($script:selfTest){$status.Text='Selbsttest: Schritt '+($script:selfTest.Index+1)+' / '+$script:selfTest.Steps.Count}elseif($script:mutation){$status.Text='Listenaktion / DNS-Pruefung im Hintergrund ...'}elseif($script:actionNotice){$status.Text=$script:actionNotice}
 if(!$script:watch.Ready){$status.Text+=' | DNS-Port pruefen'}
 } catch { if($script:selfTest){Write-SelfTest ('TICK_ERROR '+$_.Exception.Message+' '+$_.ScriptStackTrace)}; $status.Text=$_.Exception.Message; try { Add-Content -LiteralPath (Join-Path $script:dataDir "Monitor-Fehler.log") -Value ($_ | Out-String) -ErrorAction Stop } catch { } }
 finally {$script:tickBusy=$false}
})
$f.Add_FormClosing({param($sender,$e) if($script:mutation -or $script:selfTest -or $script:toggleWork){$e.Cancel=$true;$status.Text='Bitte warten, bis die Listenaktion abgeschlossen ist.'}})
$f.Add_Shown({Write-SelfTest 'MONITOR START VERSION 8.9.2; F9 starts test';$timer.Start()});$f.Add_FormClosed({$timer.Stop();$script:watch.Close();if($script:metricJob){Remove-Job $script:metricJob -Force};if($script:probeJob){Remove-Job $script:probeJob -Force};if($script:filterJob){Remove-Job $script:filterJob -Force};if($script:listJob){Remove-Job $script:listJob -Force};if($script:job){Remove-Job $script:job -Force}})
$f.WindowState = [System.Windows.Forms.FormWindowState]::Maximized
[void]$f.ShowDialog()

} catch { Add-Content -LiteralPath (Join-Path $script:dataDir "Monitor-Fehler.log") -Value ($_ | Out-String); [void][System.Windows.Forms.MessageBox]::Show(($_ | Out-String),"Diversion Startfehler") }
