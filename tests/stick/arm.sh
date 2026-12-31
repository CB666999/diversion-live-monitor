set -eu
uname -srm; cd /tmp; truncate -s 400M disk.img; printf 'label: dos\n2048,,83\n' | sfdisk -q disk.img
L=$(losetup -fP --show disk.img); mkfs.ext4 -q -L Swap ${L}p1; mkdir -p /mnt/s; mount ${L}p1 /mnt/s; mkdir -p /mnt/s/entware/etc/init.d; export M=/mnt/s
head -c 60000000 /dev/urandom > /mnt/s/fest.bin; sync; dd if=$L of=/dev/null bs=1M 2>/dev/null   # veralteter Cache wie auf dem Router
( i=0; while [ -d /mnt/s ]; do i=$((i+1)); echo "zeile $i $(date +%s.%N)" >> /mnt/s/log.txt; [ $((i%50)) != 0 ] || cp /mnt/s/log.txt /mnt/s/k$((i%7)); sleep 0.002; done ) & W=$!
frei() { timeout 5 sh -c 'echo x >> /mnt/s/probe'; }
R=$GITHUB_WORKSPACE/tests/stick/lesen.sh; S="busybox sh -s"
$S info < $R
echo "-- normal"; sleep 2; for n in 1 2 3; do $S lesen < $R > kopie.img 2> err.txt; cat err.txt; [ "$(md5sum < kopie.img | cut -c1-32)" = "$(sed -n 's/^MD5 //p' err.txt)" ]; frei; echo "OK frei"
 dd if=kopie.img of=part.img bs=1M skip=1 status=none; e2fsck -fn part.img | tail -1; debugfs -R 'dump /fest.bin f.bin' part.img 2>/dev/null; cmp f.bin /mnt/s/fest.bin; echo "OK Dateisystem und Daten"; done
echo "-- waehrend des Kopierens angehalten"; ($S lesen < $R | (head -c 1000000 >/dev/null; sleep 4; cat >/dev/null)) 2>err.txt & sleep 2; a=$(date +%s%N); echo x >> /mnt/s/probe; d=$((($(date +%s%N)-a)/1000000)); [ $d -gt 1000 ] || { echo "FEHLER nicht angehalten"; exit 1; }; echo "OK angehalten, Schreiben wartete $d ms"; sleep 3; frei; echo "OK danach frei"
echo "-- Verbindung bricht ab"; ($S lesen < $R 2>/dev/null || true) | head -c 5000000 >/dev/null; sleep 3; frei; echo "OK frei"
echo "-- Skript hart beendet"; (cp $R r.sh; exec busybox sh r.sh lesen) 2>/dev/null > >(sleep 30) & P=$!; sleep 1.5; kill -9 $P; sleep 4; frei; echo "OK frei"
ls /tmp/halt* 2>/dev/null || echo "OK aufgeraeumt"; kill $W
