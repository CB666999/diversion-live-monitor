# Diversion Live Monitor

Windows-Programm, das DNS-Abfragen eines ASUS-Routers mit Asuswrt-Merlin und [Diversion](https://diversion.ch) live anzeigt und die persönliche Allowlist und Denylist verwaltet.

![Allowlist-Fenster mit Beispieldaten](docs/screenshot.png)

> Inoffizielles Projekt, nicht mit Diversion, Asuswrt-Merlin oder ASUS verbunden.

## Funktionen

- DNS-Abfragen live, mit Status „Erlaubt“ oder „Geblockt“ und dem Namen der Filterliste
- Domains zur Allowlist oder Denylist hinzufügen und wieder entfernen
- Denylist-Einträge einzeln ein- und ausschalten
- Selbsttest (F9), der auch DNS-Ausfälle während einer Listenänderung misst
- Überwachung des DNS-Ports 53 und der Ports aller verbundenen WireGuard-Tunnel (`Telemetry.log`)
- Schutz vor gleichzeitigen Änderungen und laufenden Diversion-Updates

## Voraussetzungen

- Windows 10 oder 11 (64 Bit) mit OpenSSH-Client
- ASUS-Router mit Asuswrt-Merlin und Diversion (entwickelt mit Diversion 6.1.3)
- SSH-Zugang zum Router auf Port 22 mit SSH-Schlüssel, ohne Passwortabfrage

## Installation

1. `Diversion-Live-Monitor-Setup.exe` unter [Releases](../../releases) herunterladen und starten.
2. Beim ersten Start Router-Adresse und SSH-Benutzer eingeben.

Die Setup-Datei ist nicht signiert, daher kann Windows SmartScreen warnen. Administratorrechte sind nicht nötig.

Der Router-Zugang liegt nur lokal in `%LOCALAPPDATA%\DiversionMonitor\Router.json`. Zum Ändern die Datei löschen und das Programm neu starten. Passwörter werden nicht gespeichert.

## Optional: Router-Teil für WireGuard-Tunnel

**Nur für eine spezielle Einrichtung, für die meisten Nutzer nicht geeignet.** Der Ordner `src/router` setzt eigene dnsmasq-Instanzen je WireGuard-Tunnel (`dnsmasq-wgc1.sh` bis `dnsmasq-wgc5.sh`) und die Router-Adresse `192.168.50.1` voraus. Diese Skripte sind nicht Teil des Projekts. Fehlen sie, bricht die Installation ohne Änderung ab.

Der Router-Teil lädt geänderte Filter in einer zweiten Instanz und schaltet erst nach einer Prüfung um. So bleibt DNS bei Listenänderungen erreichbar. Der Selbsttest mit F9 benötigt ihn.

```powershell
powershell -ExecutionPolicy Bypass -File .\Router-Setup.ps1 -Aktion Pruefen
```

Weitere Aktionen: `Installieren`, `Status`, `Entfernen`.

## Selbst bauen

Benötigt MinGW-w64 und Inno Setup 6, im Ordner `installer`:

```sh
x86_64-w64-mingw32-windres app.rc -O coff -o app.res
x86_64-w64-mingw32-gcc -municode -mwindows -O2 -s -static launcher.c app.res -o DiversionLiveMonitor.exe -lshell32
ISCC.exe setup.iss
```

## Hinweise

Listenänderungen starten den DNS-Dienst des Routers neu. Nutzung auf eigene Gefahr, vorher eine Sicherung des Routers anlegen.

## Lizenz

[MIT](LICENSE)
