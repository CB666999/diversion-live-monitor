#!/bin/sh
# Aufruf: dnswgc-setup.sh check|install|remove|status
PATH=/opt/sbin:/opt/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
B=/jffs/dnswgc; S=/jffs/scripts; BK=$B/backup; SRC=$(cd "$(dirname "$0")" && pwd)
ANCHOR='^exec 8>/tmp/dnsmasq-reload.lock$'
START='^# Resolver starten, falls er noch nicht'
have() { # Programm im Suchpfad; "command -v" fehlt in der Router-Shell
  oldifs=$IFS; IFS=:
  for hp in $PATH; do [ -x "$hp/$1" ] && { IFS=$oldifs; return 0; }; done
  IFS=$oldifs; return 1
}
die() { echo "ABBRUCH: $*"; exit 1; }
patched() { grep -q 'DNSWGC-NAHTLOS' "$1"; }
order() {
  for i in 1 2 3 4 5; do [ -e "/sys/class/net/wgc$i" ] && echo $i; done
  for i in 1 2 3 4 5; do [ -e "/sys/class/net/wgc$i" ] || echo $i; done
}
patch_one() { # Nummer, Ziel
  awk -v n="$1" -v pat="$START" '
  $0 ~ pat {
    print "# DNSWGC-NAHTLOS BEGIN"
    print "if [ -f /jffs/dnswgc/enabled ] && [ -x /jffs/dnswgc/dnswgc-engine.sh ]; then"
    print "  if /jffs/dnswgc/dnswgc-engine.sh run " n "; then"
    print "    /jffs/scripts/dnslog-prepare.sh || exit 1"
    print "    exit 0"
    print "  fi"
    print "  logger -t DNS-WGC \"WGC" n ": Rueckfall auf bisherigen Start\""
    print "fi"
    print "# DNSWGC-NAHTLOS END"
  } {print}' "$S/dnsmasq-wgc$1.sh" > "$2"
}
check() {
  for i in 1 2 3 4 5; do
    f=$S/dnsmasq-wgc$i.sh
    [ -x "$f" ] && [ -s "/jffs/configs/dnsmasq-wgc$i.conf" ] || die "WGC$i: Skript oder Konfiguration fehlt"
    patched "$f" && continue
    [ "$(grep -c "$ANCHOR" "$f")" = 1 ] && [ "$(grep -c "$START" "$f")" = 1 ] || die "WGC$i: Skript weicht ab, keine Aenderung"
  done
  miss=""
  for c in awk sed grep tr head tail ls date iptables logger pidof readlink nvram; do have $c || miss="$miss $c"; done
  have hexdump || have od || miss="$miss hexdump/od"
  [ -z "$miss" ] || die "Programme fehlen:$miss"
  case "$(sh "$SRC/dnswgc-engine.sh" mtime "$S/dnsmasq-wgc1.sh")" in ''|*[!0-9]*) die "Dateizeit nicht lesbar";; esac
  ps w | grep -E '[u]pdate-bl[.]div|[p]rocess[.]div' >/dev/null && die "Diversion arbeitet gerade, bitte spaeter erneut"
  a=$(awk '/MemAvailable:/ {print $2}' /proc/meminfo); [ -n "$a" ] || a=$(awk '/MemFree:/ {print $2}' /proc/meminfo)
  echo "Freier Speicher: $((a/1024)) MB"; [ "$a" -ge 300000 ] || die "Zu wenig freier Speicher"
  method=$(sh "$SRC/dnswgc-engine.sh" method) || {
    echo "Vorhanden:$(for c in busybox dig drill host socat nc curl python3 opkg; do have $c && printf ' %s' $c; done)"
    die "Keine funktionierende DNS-Pruefung gefunden, nichts geaendert"; }
  echo "DNS-Pruefung ueber: $method"
  /bin/sh "$SRC/dnswgc-engine.sh" pumptest || die "tail -F funktioniert nicht wie benoetigt, nichts geaendert"
  t=$(order | head -n 1)
  echo "Probelauf neben dem laufenden DNS mit WGC$t ..."
  /bin/sh "$SRC/dnswgc-engine.sh" probe "$t" "$method" 9>&- || die "Probelauf fehlgeschlagen, nichts geaendert"
  echo CHECK_OK
}
remove() {
  # Acquire all five locks before any destructive change.
  for i in 1 2 3 4 5; do
    [ -s "$BK/dnsmasq-wgc$i.sh" ] && /bin/sh -n "$BK/dnsmasq-wgc$i.sh" || die "Sicherung WGC$i fehlt"
  done
  exec 3>/tmp/dnsmasq-wgc1.lock 4>/tmp/dnsmasq-wgc2.lock 5>/tmp/dnsmasq-wgc3.lock 6>/tmp/dnsmasq-wgc4.lock 7>/tmp/dnsmasq-wgc5.lock
  for fd in 3 4 5 6 7; do
    w=0
    until /usr/bin/flock -n "$fd"; do sleep 1; w=$((w+1)); [ $w -lt 90 ] || die "WGC_BUSY, nichts geaendert"; done
  done
  rm -f /jffs/dnswgc/enabled || die DISABLE_FAILED
  for i in 1 2 3 4 5; do
    [ -f "$BK/dnsmasq-wgc$i.sh" ] && cp -p "$BK/dnsmasq-wgc$i.sh" "$S/dnsmasq-wgc$i.sh.neu" && mv "$S/dnsmasq-wgc$i.sh.neu" "$S/dnsmasq-wgc$i.sh" || die RESTORE_FAILED
  done
  if [ -f "$S/services-stop" ]; then sed -i '/DNSWGC-NAHTLOS/d' "$S/services-stop" || die HOOK_FAILED; fi
  exec 3>&- 4>&- 5>&- 6>&- 7>&-
  restore_error=0
  for i in $(order); do
    [ -x "$B/dnswgc-engine.sh" ] && "$B/dnswgc-engine.sh" stop $i
    "$S/dnsmasq-wgc$i.sh" 9>&- || restore_error=1
    m=$(printf '0x%x' $((80+i)))
    for p in udp tcp; do
      while iptables -t mangle -D OUTPUT -p $p --sport $((15320+i)) --dport 53 -j MARK --set-xmark "$m/0xff" 2>/dev/null; do :; done
    done
  done
  [ "$restore_error" = 0 ] || die RESTART_FAILED
  rm -f /tmp/dnswgc/dnswgcd /jffs/dnswgc/dnswgc-engine.sh /jffs/dnswgc/dnswgc-apply.sh /jffs/dnswgc/method
  echo REMOVE_OK
}
status() {
  for i in 1 2 3 4 5; do
    [ -e "/sys/class/net/wgc$i" ] && u=verbunden || u=getrennt
    [ -x "$B/dnswgc-engine.sh" ] && z=$("$B/dnswgc-engine.sh" status $i) || z="nicht installiert"
    echo "WGC$i: Tunnel $u, DNS $z"
  done
}
if [ "$1" != status ]; then
  exec 9>/tmp/diversion-monitor.lock
  /usr/bin/flock -n 9 || die MONITOR_BUSY
  [ ! -e /tmp/diversion.lock ] || die DIVERSION_BUSY
fi
case "$1" in
  check) check;;
  install)
    check || exit 1
    mkdir -p "$BK" || die "Sicherungsordner"
    for i in 1 2 3 4 5; do
      f=$S/dnsmasq-wgc$i.sh; patched "$f" && continue
      cp -p "$f" "$BK/" || die "Sicherung WGC$i"
      patch_one $i "$B/neu-$i.sh" && patched "$B/neu-$i.sh" && /bin/sh -n "$B/neu-$i.sh" && chmod 755 "$B/neu-$i.sh" || die "Anpassung WGC$i, nichts geaendert"
    done
    if [ -f "$S/services-stop" ] && ! patched "$S/services-stop"; then cp -p "$S/services-stop" "$BK/" || die BACKUP_FAILED; fi
    upgrade=nein
    if [ -f "$B/enabled" ] && [ -x "$B/dnswgc-engine.sh" ]; then upgrade=ja; cp -p "$B/dnswgc-engine.sh" "$BK/engine-vorher.sh" || die "Sicherung"; fi
    for x in dnswgc-engine.sh dnswgc-apply.sh; do cp "$SRC/$x" "$B/$x.neu" && chmod 755 "$B/$x.neu" && mv "$B/$x.neu" "$B/$x" || die "Kopieren $x"; done
    for i in 1 2 3 4 5; do if ! patched "$S/dnsmasq-wgc$i.sh"; then mv "$B/neu-$i.sh" "$S/dnsmasq-wgc$i.sh" || die PATCH_FAILED; fi; done
    if [ -f "$S/services-stop" ] && ! patched "$S/services-stop"; then
      # am Anfang einfuegen, damit ein spaeteres exit den Aufruf nicht verhindert
      { head -n 1 "$S/services-stop"; echo '/jffs/dnswgc/dnswgc-engine.sh stopall # DNSWGC-NAHTLOS'; tail -n +2 "$S/services-stop"; } > "$B/ss.neu" &&
        /bin/sh -n "$B/ss.neu" && chmod 755 "$B/ss.neu" && mv "$B/ss.neu" "$S/services-stop" || die HOOK_FAILED
    fi
    echo "$method" > "$B/method" && touch "$B/enabled" || die ENABLE_FAILED
    for i in $(order); do
      [ -e "/sys/class/net/wgc$i" ] || { echo "WGC$i: getrennt, Umstellung durch den Watchdog"; continue; }
      end=$(($(date +%s)+240))
      until [ "$("$B/dnswgc-engine.sh" status $i)" = aktuell ]; do
        "$S/dnsmasq-wgc$i.sh" 9>&-
        if [ "$(date +%s)" -ge "$end" ]; then
          echo "WGC$i: Umstellung fehlgeschlagen"
          if [ "$upgrade" = ja ]; then cp -p "$BK/engine-vorher.sh" "$B/dnswgc-engine.sh"; echo "Vorherige Fassung wieder aktiv"
          else remove; fi
          exit 1
        fi
        sleep 2
      done
    done
    status; echo INSTALL_OK;;
  remove) remove;;
  status) status;;
  *) die "check|install|remove|status";;
esac
