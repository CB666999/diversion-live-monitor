#!/bin/sh
# Geaenderte Listen sofort in alle verbundenen WGC-Tunnel uebernehmen
B=/jffs/dnswgc
[ -f "$B/enabled" ] || { echo WGC_NOT_INSTALLED; exit 0; }
end=$(($(date +%s)+240))
while :; do
  open=""; bad=""
  for n in 1 2 3 4 5; do
    [ -e "/sys/class/net/wgc$n" ] || continue
    case "$("$B/dnswgc-engine.sh" status $n)" in
      aktuell) :;;
      fehlgeschlagen) bad="$bad $n";;
      *) open="$open $n"; /jffs/scripts/dnsmasq-wgc$n.sh >/dev/null 2>&1;;
    esac
  done
  if [ -z "$open" ]; then
    [ -z "$bad" ] && { echo WGC_APPLY_OK; exit 0; }
    echo "WGC_APPLY_FAILED$bad"; exit 0
  fi
  [ "$(date +%s)" -lt "$end" ] || { echo "WGC_APPLY_TIMEOUT$open"; exit 0; }
  sleep 1
done
