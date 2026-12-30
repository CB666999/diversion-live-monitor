#!/bin/sh
# DNS-WGC ohne Unterbrechung (Diversion Live Monitor v8.6)
# Aufruf: dnswgc-engine.sh run|status|stop|probe N   oder   stopall
# Vorn: kleiner Weiterleiter auf 192.168.50.1:531N. Dahinter: grosse Filterinstanz in Platz a oder b.
# Neue Filter werden im freien Platz geladen und geprueft, erst danach wird umgeschaltet.
PATH=/opt/sbin:/opt/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 022
LAN=192.168.50.1
RUN=/tmp/dnswgc
BIN=$RUN/dnswgcd
LIST=/opt/share/diversion/list
LOG=/opt/var/log/dnsmasq.log
CONTROL=www.iana.org
cmd=$1; n=$2

have() { # Programm im Suchpfad; "command -v" fehlt in der Router-Shell
  oldifs=$IFS; IFS=:
  for hp in $PATH; do [ -x "$hp/$1" ] && { IFS=$oldifs; return 0; }; done
  IFS=$oldifs; return 1
}
say() { logger -t DNS-WGC "WGC$n: $*"; echo "WGC$n: $*"; }
nap() { sleep 0.2 2>/dev/null || sleep 1; }
ours() { # Pidfile, Kennung in der Befehlszeile
  [ -s "$1" ] || return 1
  op=$(cat "$1"); kill -0 "$op" 2>/dev/null || return 1
  tr '\000' ' ' < "/proc/$op/cmdline" 2>/dev/null | grep -Fq "$2"
}
end_pid() { # Pidfile, Kennung
  if ours "$1" "$2"; then
    ep=$op; kill "$ep" 2>/dev/null; i=0
    while kill -0 "$ep" 2>/dev/null; do
      nap; i=$((i+1)); [ "$i" -lt 50 ] || { kill -9 "$ep" 2>/dev/null; break; }
    done
    rm -f "${1:?}"
  fi
  return 0
}
vars() {
  case "$n" in [1-5]) :;; *) echo "WGC-Nummer 1-5 fehlt"; exit 2;; esac
  CFG=/jffs/configs/dnsmasq-wgc$n.conf
  FCONF=$RUN/front-$n.conf; FPID=/var/run/dnsmasq-wgc$n.pid; SRV=$RUN/front-$n.srv
}
bconf() { echo "$RUN/back-$n-$1.conf"; }
bpid() { echo "/var/run/dnswgc-back-$n-$1.pid"; }
bip() { [ "$1" = a ] && echo "127.0.11.$n" || echo "127.0.12.$n"; }
front_ok() { ours "$FPID" "$FCONF"; }
back_ok() { [ -n "$1" ] && ours "$(bpid "$1")" "$(bconf "$1")"; }
classic_ok() { ours "$FPID" "$CFG"; }
active() { # Platz, auf den der Weiterleiter zeigt
  case "$(cat "$SRV" 2>/dev/null)" in server=127.0.11.*) echo a;; server=127.0.12.*) echo b;; esac
}
up() { [ -e "/sys/class/net/wgc$n" ]; }
sig() {
  for f in "$LIST/allowlist.conf" "$LIST/blockinglist.conf" "$LIST/denylist.conf" "$CFG"; do
    printf '%s_%s ' "$(mtime "$f")" "$(ls -ln "$f" | awk '{print $5}')"
  done
  printf 'v864 '; cat "/sys/class/net/wgc$n/ifindex" 2>/dev/null || echo aus
}
packet() { # DNS-Anfrage Typ A als Rohdaten
  printf '\022\064\001\000\000\001\000\000\000\000\000\000'
  rest=$1.
  while [ -n "$rest" ]; do
    l=${rest%%.*}; rest=${rest#*.}
    printf "\\$(printf '%03o' ${#l})%s" "$l"
  done
  printf '\000\000\001\000\001'
}
framed() { # dieselbe Anfrage mit Laengenfeld fuer TCP
  printf "\\000\\$(printf '%03o' $((${#1}+18)))"; packet "$1"
}
hex() {
  if have hexdump; then hexdump -v -e '1/1 "%02x"'; else od -An -v -tx1 | tr -d ' \n'; fi
}
good() { # Hex-Antwort: Kennung 1234, Antwort, kein Fehler, mindestens ein Eintrag
  case "$1" in 1234[89a-f]??0????0000*) return 1;; 1234[89a-f]??0*) return 0;; esac
  return 1
}
ask() { # Verfahren, Name, Server
  case "$1" in
    nslookup) nslookup "$2" "$3" 2>/dev/null | awk '/^Name:/{f=1;next} f&&/^Address/{ok=1} END{exit !ok}';;
    bbnslookup) busybox nslookup "$2" "$3" 2>/dev/null | awk '/^Name:/{f=1;next} f&&/^Address/{ok=1} END{exit !ok}';;
    dig) dig +short +time=2 +tries=1 "@$3" "$2" A 2>/dev/null | grep -Eq '^[0-9]+(\.[0-9]+){3}$';;
    drill) drill "$2" "@$3" A 2>/dev/null | grep -Eq '^[^;].*[[:space:]]A[[:space:]]+[0-9]';;
    host) host -W 2 -t A "$2" "$3" 2>/dev/null | grep -q 'has address';;
    socat) good "$(packet "$2" | socat -t 2 - "UDP:$3:53" 2>/dev/null | hex)";;
    ncudp) good "$( { packet "$2"; sleep 1; } | nc -u -w 2 "$3" 53 2>/dev/null | hex)";;
    nctcp) ra=$( { framed "$2"; sleep 1; } | nc "$3" 53 2>/dev/null | hex); good "${ra#????}";;
    curl) ra=$( { framed "$2"; sleep 1; } | curl -s -m 4 "telnet://$3:53" 2>/dev/null | hex); good "${ra#????}";;
    *) return 1;;
  esac
}
find_method() { # erstes Verfahren, das am vorhandenen DNS wirklich funktioniert
  for srv in 127.0.1.1 $LAN; do
    for x in nslookup bbnslookup dig drill host socat ncudp nctcp curl; do
      c=$x; case $x in bbnslookup) c=busybox;; ncudp|nctcp) c=nc;; esac
      have $c || continue
      if ask $x "$CONTROL" $srv; then echo $x; return 0; fi
    done
  done
  return 1
}
METHOD=""
answer() { # Name, Server
  if [ -z "$METHOD" ]; then
    METHOD=$(cat /jffs/dnswgc/method 2>/dev/null) || METHOD=$(find_method) || { say "Kein DNS-Pruefprogramm gefunden"; return 1; }
  fi
  ask "$METHOD" "$1" "$2"
}
mtime() { date -r "$1" +%s 2>/dev/null || stat -c %Y "$1" 2>/dev/null; }
busy() { ps w | grep -E '[u]pdate-bl[.]div|[p]rocess[.]div' >/dev/null; }

prep() {
  mkdir -p "$RUN" && chmod 755 "$RUN" || return 1
  [ -x "$BIN" ] && return 0
  # Eigener Programmname: "killall dnsmasq" der Firmware trifft diese Prozesse nicht.
  for p in /opt/sbin/dnsmasq /opt/bin/dnsmasq /usr/sbin/dnsmasq /sbin/dnsmasq; do
    [ -x "$p" ] && { cp "$p" "$BIN.$$" && chmod 755 "$BIN.$$" && mv "$BIN.$$" "$BIN"; return $?; }
  done
  return 1
}
# DNS-Protokoll: Die Filterinstanz schreibt nur in den Arbeitsspeicher. Ein eigener Prozess
# uebertraegt es nach dnsmasq.log. Ein langsamer USB-Datentraeger bremst damit kein DNS mehr.
spool() { echo "$RUN/log-$n-$1"; }
ppid_file() { echo "/var/run/dnswgc-log-$n-$1.pid"; }
pump_start() { # Platz, Startzeile fuer tail
  tail -n "$2" -F "$(spool "$1")" >> "$LOG" 2>/dev/null </dev/null 4>&- 5>&- 7>&- 8>&- 9>&- &
  echo $! > "$(ppid_file "$1")"
}
new_spool() { # Platz
  sp=$(spool "$1"); : > "$sp.neu" && chown "dnswgc$n:dnslog" "$sp.neu" && chmod 640 "$sp.neu" && mv "$sp.neu" "$sp"
}
end_back() { # Platz: Filterinstanz beenden, Restprotokoll uebertragen
  end_pid "$(bpid "$1")" "$(bconf "$1")"
  if ours "$(ppid_file "$1")" "$(spool "$1")"; then sleep 2; end_pid "$(ppid_file "$1")" "$(spool "$1")"; fi
  rm -f "${RUN:?}/log-${n:?}-${1:?}"
}
marks() { # zweiter Abfrageport erhaelt dieselbe Markierung wie der vorhandene
  m=$(printf '0x%x' $((80+n)))
  for p in udp tcp; do
    iptables -t mangle -C OUTPUT -p $p --sport $((15320+n)) --dport 53 -j MARK --set-xmark "$m/0xff" 2>/dev/null ||
      iptables -t mangle -A OUTPUT -p $p --sport $((15320+n)) --dport 53 -j MARK --set-xmark "$m/0xff" || return 1
  done
}
build() { # Platz, Upstream-Pruefung ja/nein
  s=$1; c=$(bconf "$s"); pf=$(bpid "$s"); ip=$(bip "$s")
  end_back "$s"
  [ -s "$CFG" ] && [ -r "$LIST/allowlist.conf" ] && [ -s "$LIST/blockinglist.conf" ] && [ -r "$LIST/denylist.conf" ] ||
    { say "Filterdateien fehlen"; return 1; }
  avail=$(awk '/MemAvailable:/ {print $2}' /proc/meminfo)
  [ -n "$avail" ] || avail=$(awk '/MemFree:/ {print $2}' /proc/meminfo)
  [ "$avail" -ge 180000 ] || { say "Zu wenig freier Speicher"; return 1; }
  marks || { say "Paket-Markierung fehlgeschlagen"; return 1; }
  qp=$((15300+n)); [ "$s" = a ] || qp=$((15320+n))
  {
    grep -vE '^(port|listen-address|bind-interfaces|query-port|pid-file|log-facility|log-async)(=|$)' "$CFG"
    echo "port=53"; echo "listen-address=$ip"; echo "bind-interfaces"
    echo "query-port=$qp"; echo "pid-file=$pf"
    echo "log-facility=$(spool "$s")"
    echo "server=/127.in-addr.arpa/"
    echo "address=/bereit.dnswgc.internal/127.0.0.9"
  } > "$c" || return 1
  /jffs/scripts/dns-uid-wgc$n.sh >/dev/null || { say "UID-Initialisierung fehlgeschlagen"; return 1; }
  new_spool "$s" || { say "Protokollspeicher fehlgeschlagen"; return 1; }
  "$BIN" --conf-file="$c" 4>&- 5>&- 7>&- 8>&- 9>&- || { say "Filterinstanz $s startet nicht"; return 1; }
  pump_start "$s" +1
  i=0
  until answer bereit.dnswgc.internal "$ip"; do
    i=$((i+1)); back_ok "$s" && [ "$i" -lt 30 ] || { say "Filterinstanz $s antwortet nicht"; end_back "$s"; return 1; }
    sleep 1
  done
  if [ "$2" = ja ]; then
    i=0
    until answer "$CONTROL" "$ip"; do
      i=$((i+1)); [ "$i" -lt 5 ] || { say "Filterinstanz $s erreicht den VPN-DNS nicht"; end_back "$s"; return 1; }
      sleep 1
    done
  fi
  return 0
}
route_to() { # aktiver Platz, optional auslaufender Platz fuer noch offene Antworten
  { echo "server=$(bip "$1")"; [ -z "$2" ] || echo "server=$(bip "$2")"; } > "$SRV.$$" && chmod 644 "$SRV.$$" && mv "$SRV.$$" "$SRV"
}
start_front() {
  printf '%s\n' "port=$((5310+n))" "listen-address=$LAN" bind-interfaces no-resolv no-hosts no-poll \
    cache-size=0 strict-order dns-forward-max=500 "user=dnswgc$n" group=dnslog "pid-file=$FPID" "servers-file=$SRV" > "$FCONF"
  "$BIN" --test --conf-file="$FCONF" >/dev/null 2>&1 || { say "Weiterleiter: Konfiguration ungueltig"; return 1; }
  classic_ok && end_pid "$FPID" "$CFG"
  i=0
  until "$BIN" --conf-file="$FCONF" 4>&- 5>&- 8>&- 9>&-; do
    i=$((i+1)); [ "$i" -lt 10 ] || return 1; nap
  done
  i=0
  until front_ok; do i=$((i+1)); [ "$i" -lt 15 ] || return 1; nap; done
}
fix_log() { # Uebertragung pruefen, Logrotation beachten, Zwischenspeicher begrenzen
  a=$(active); back_ok "$a" || return 0
  bp=$op; sp=$(spool "$a"); [ -f "$sp" ] || return 0
  if ! ours "$(ppid_file "$a")" "$sp"; then pump_start "$a" 0
  elif [ "$(readlink "/proc/$op/fd/1")" != "$(readlink -f "$LOG")" ]; then
    end_pid "$(ppid_file "$a")" "$sp"; pump_start "$a" 0
  fi
  if [ "$(ls -ln "$sp" | awk '{print $5}')" -gt 2000000 ]; then new_spool "$a" && kill -USR2 "$bp"; fi
}
forget() { rm -f "${RUN:?}/${n:?}.sig" "${RUN:?}/${n:?}.fail"; }
stop_one() {
  end_pid "$FPID" "$FCONF"
  for s in a b; do end_back $s; done
  forget
}

run_one() {
  [ ! -f /tmp/dnsfix-stopping ] || return 0
  prep || { say "Vorbereitung fehlgeschlagen"; return 1; }
  old=$(active); back_ok "$old" || old=""
  fok=nein; front_ok && fok=ja
  now=$(sig)
  if [ -n "$old" ] && [ "$fok" = ja ]; then
    fix_log
    [ "$now" != "$(cat "$RUN/$n.sig" 2>/dev/null)" ] || return 0
    busy && return 0
    [ "$(nvram get ntp_ready)" = 1 ] || return 0
    if [ "$(cat "$RUN/$n.fail" 2>/dev/null)" = "$now" ] &&
       [ $(($(date +%s)-$(mtime "$RUN/$n.fail"))) -lt 300 ]; then return 0; fi
  elif [ -n "$old" ]; then
    say "Weiterleiter wird neu gestartet"
    route_to "$old" && start_front && return 0
    stop_one; return 1
  fi
  # Dateien muessen drei Sekunden unveraendert sein
  k=0
  while :; do
    s1=$(sig); sleep 3; now=$(sig); [ "$s1" = "$now" ] && break
    k=$((k+1)); [ "$k" -lt 20 ] || { say "Filterdateien aendern sich laufend"; [ -n "$old" ]; return $?; }
  done
  check=nein
  if [ -n "$old" ]; then answer "$CONTROL" "$(bip "$old")" && check=ja
  elif classic_ok && up; then check=ja; fi
  # Beim ersten Umstieg belegt der bisherige Prozess noch den Abfrageport von Platz a
  new=a; if [ "$old" = a ] || classic_ok; then new=b; fi
  [ -z "$old" ] || [ "$fok" = nein ] || { route_to "$old"; front_ok && kill -HUP "$op"; sleep 1; }
  if ! build "$new" "$check"; then
    echo "$now" > "$RUN/$n.fail"
    if [ -n "$old" ] && [ "$fok" = ja ]; then say "Bisherige Filterinstanz bleibt aktiv"; return 0; fi
    classic_ok || stop_one
    return 1
  fi
  if ! route_to "$new" "$old"; then
    end_back "$new"; [ -n "$old" ]; return $?
  fi
  if front_ok; then kill -HUP "$op"
  elif ! start_front; then say "Weiterleiter startet nicht"; stop_one; return 1; fi
  echo "$now" > "$RUN/$n.sig"; rm -f "${RUN:?}/${n:?}.fail"
  cat "/sys/class/net/wgc$n/ifindex" 2>/dev/null > "/tmp/dns-wgc-interface-$n"
  say "Neue Filter aktiv (Platz $new)"
  other=a; [ "$new" = a ] && other=b
  if [ -n "$old" ]; then
    # Offene Antworten des alten Platzes abwarten, danach erst austragen
    sleep 6; route_to "$new" && front_ok && kill -HUP "$op"; sleep 1
  fi
  end_back $other
  return 0
}

case "$cmd" in
  run) vars; run_one;;
  status) vars
    if front_ok && back_ok "$(active)"; then
      if [ "$(sig)" = "$(cat "$RUN/$n.sig" 2>/dev/null)" ]; then echo aktuell
      elif [ "$(cat "$RUN/$n.fail" 2>/dev/null)" = "$(sig)" ]; then echo fehlgeschlagen
      else echo veraltet; fi
    elif classic_ok; then echo klassisch
    else echo aus; fi;;
  probe) vars; prep || exit 1; rc=0; METHOD=$3
    # Platz b hat einen eigenen Abfrageport und stoert den laufenden Betrieb nicht
    if back_ok b; then echo "Platz b wird bereits genutzt"; exit 0; fi
    up && u=ja || u=nein
    build b $u || rc=1
    if [ "$rc" = 0 ]; then
      back_ok b; for q in $(pidof dnsmasq); do [ "$q" != "$op" ] || { say "Prozessname nicht geschuetzt"; rc=1; }; done
    fi
    end_back b; exit $rc;;
  stop) vars; stop_one;;
  pumptest) # tail -F muss neue Zeilen und einen Dateiwechsel erkennen
    prep || exit 1; t=$RUN/pumptest; : > "$t"; : > "$t.out"
    tail -n +1 -F "$t" >> "$t.out" 2>/dev/null </dev/null & tp=$!
    sleep 1; echo eins >> "$t"; sleep 3; echo zwei > "$t.neu"; mv "$t.neu" "$t"; sleep 4
    kill $tp; got=$(tr '\n' ' ' < "$t.out"); rm -f /tmp/dnswgc/pumptest /tmp/dnswgc/pumptest.out
    [ "$got" = "eins zwei " ];;
  method) find_method;;
  mtime) mtime "$2";;
  stopall) for n in 1 2 3 4 5; do vars; stop_one; done;;
  *) echo "Aufruf: run|status|stop|probe N, stopall"; exit 2;;
esac
