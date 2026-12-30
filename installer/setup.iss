[Setup]
AppId={{7C0E6B1D-52C4-4D0B-9B0F-3A6D1E8F8707}
AppName=Diversion Live Monitor
AppVersion=8.9.1
AppVerName=Diversion Live Monitor 8.9.1
VersionInfoVersion=8.9.1.0
VersionInfoDescription=Diversion Live Monitor Setup
DefaultDirName={localappdata}\Programs\Diversion Live Monitor
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
MinVersion=10.0
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
AppMutex=DiversionLiveMonitorApp
SetupIconFile=..\src\Diversion.ico
UninstallDisplayIcon={app}\DiversionLiveMonitor.exe
OutputDir=Output
OutputBaseFilename=Diversion-Live-Monitor-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
[Languages]
Name: "de"; MessagesFile: "compiler:Languages\German.isl"
[Messages]
de.FinishedLabel=Das Programm ist installiert.%n%nAn die Taskleiste anheften: Starten Sie das Programm. Klicken Sie dann mit der rechten Maustaste auf sein Symbol in der Taskleiste und wählen Sie "An Taskleiste anheften".%n%nWindows erlaubt Installationsprogrammen nicht, das selbst zu tun.
[Tasks]
Name: "desktopicon"; Description: "Desktop-Verknüpfung erstellen"; GroupDescription: "Verknüpfungen:"
[Files]
Source: "DiversionLiveMonitor.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "LIESMICH.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src\Monitor.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src\DnsHealth.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src\PortWatch.cs"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src\Telemetry.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src\FilterIndex.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src\FilterIndex.cs"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src\Router-Setup.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src\Diversion.ico"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src\router\*.sh"; DestDir: "{app}\router"; Flags: ignoreversion
[Icons]
Name: "{autoprograms}\Diversion Live Monitor"; Filename: "{app}\DiversionLiveMonitor.exe"; WorkingDir: "{app}"; AppUserModelID: "Diversion.LiveMonitor"
Name: "{autodesktop}\Diversion Live Monitor"; Filename: "{app}\DiversionLiveMonitor.exe"; WorkingDir: "{app}"; AppUserModelID: "Diversion.LiveMonitor"; Tasks: desktopicon
[Run]
Filename: "{app}\DiversionLiveMonitor.exe"; Description: "Diversion Live Monitor jetzt starten"; Flags: nowait postinstall skipifsilent
[Code]
function InitializeUninstall(): Boolean;
begin
  Result := True;
  if not UninstallSilent then
    Result := MsgBox('Der Router-Teil (DNS ohne Unterbrechung) bleibt auf dem Router aktiv.' + #13#10 + 'Zum Entfernen vorher Router-Setup.ps1 mit "-Aktion Entfernen" ausführen.' + #13#10#13#10 + 'Programm jetzt deinstallieren?', mbConfirmation, MB_YESNO) = IDYES;
end;
