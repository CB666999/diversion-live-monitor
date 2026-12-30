#!/bin/sh
# Geaenderte Listen sofort in alle verbundenen WGC-Tunnel uebernehmen
B=/jffs/dnswgc
[ -f "$B/enabled" ] && [ -x "$B/dnswgc-engine.sh" ] || { echo WGC_NOT_INSTALLED; exit 1; }
end=$(($(date +%s)+360))
rounds=0
while :; do
  open=""; bad=""
  if [ -e /tmp/diversion.lock ]; then
    open=" diversion"
  else
    for n in 1 2 3 4 5; do
      # Getrennte Tunnel stellt der Watchdog um, sobald sie wieder verbunden sind
      [ -e "/sys/class/net/wgc$n" ] || continue
      case "$("$B/dnswgc-engine.sh" status "$n")" in
        aktuell) :;;
        fehlgeschlagen) bad="$bad $n";;
        *) open="$open $n"; /jffs/scripts/dnsmasq-wgc$n.sh >/dev/null 2>&1 9>&-;;
      esac
    done
  fi
  if [ -z "$open" ]; then
    [ -z "$bad" ] || { echo "WGC_APPLY_FAILED$bad"; exit 1; }
    rounds=$((rounds+1))
    [ "$rounds" -lt 2 ] || { echo WGC_APPLY_OK; exit 0; }
  else rounds=0; fi
  [ "$(date +%s)" -lt "$end" ] || { echo "WGC_APPLY_TIMEOUT$open"; exit 1; }
  sleep 1
done
