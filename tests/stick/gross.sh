set -eu; cd /tmp; export M=/mnt/g; mkdir -p $M
for o in "" "-O ^64bit,^metadata_csum"; do echo "== mkfs $o"
 rm -f a.img b.img; truncate -s 3700M a.img; printf 'label: dos\n2048,,83\n' | sfdisk -q a.img; L=$(losetup -fP --show a.img); mkfs.ext4 -q $o -L Swap ${L}p1; mount ${L}p1 $M; mkdir -p $M/entware/etc/init.d; head -c 300000000 /dev/urandom > $M/daten; s=$(md5sum < $M/daten)
 truncate -s 60G b.img; busybox sh -s lesen < $GITHUB_WORKSPACE/tests/stick/lesen.sh 2>e.txt | dd of=b.img bs=1M conv=notrunc,sparse status=none; grep MD5 e.txt
 echo "-- alter Stick: nichts passiert"; WARTE=1 busybox sh $M/entware/etc/init.d/S02speicher start; sleep 3; ls $M; df -m $M | tail -1; umount $M; losetup -d $L
 python3 -c "import struct;f=open('b.img','r+b');f.seek(458);f.write(struct.pack('<I',(60*1024-2)*2048))"
 L=$(losetup -fP --show b.img); mount ${L}p1 $M; echo "-- neuer Stick"; df -m $M | tail -1
 X="busybox sh $M/entware/etc/init.d/S02speicher"; export WARTE=1 SWAPMB=256 PAUSE=0; $X start; ( for i in $(seq 200); do echo $i >> $M/nebenbei; sleep 0.05; done ) & w=$!
 for i in $(seq 90); do grep -q $M/myswap.swp /proc/swaps && break; sleep 1; done; sleep 1; wait $w; $X status; [ $(df -Pm $M | awk 'NR==2{print $2}') -gt 55000 ]; [ "$(md5sum < $M/daten)" = "$s" ]; [ $(wc -l < $M/nebenbei) = 200 ]
 echo "-- Neustart"; $X stop; umount $M; e2fsck -fn ${L}p1 | tail -1; mount ${L}p1 $M; WARTE=20 $X start; grep $M /proc/swaps; $X stop; pkill -f S02speicher || true; rm -rf /tmp/speicher.lock; sleep 1; umount $M; losetup -d $L; echo "OK komplett"
done
