#!/bin/bash
# cm.sh NAME [fix.deb] "gaps(8)" : Flutter build, --server as uid 1000 on Xvfb
D=$HOME/rd-term; P=$D/p.sh; n=$1; deb=$2; shift 2; mkdir -p $D/logs/$n; chmod 777 $D/logs/$n
$P ps -aq --filter "name=^$n\$" | xargs -r $P rm -f -t 0 > /dev/null 2>&1
$P run -d --name $n --shm-size=512m -v $D:/work -v $D/e2e/loginctl:/usr/bin/loginctl:ro lincm bash -c "while :; do sleep 1000 & wait \$!; done" > /dev/null
[ "$deb" = - ] || $P exec $n bash -c "dpkg -x /work/$deb / && echo fixed deb unpacked"
$P exec $n bash -c 'sha256sum /usr/share/rustdesk/lib/librustdesk.so /usr/lib/rustdesk/lib/librustdesk.so 2>/dev/null; ls -la /usr/bin/rustdesk'
$P exec -d --user 1000 -e HOME=/home/ubuntu $n bash -c '
C=$HOME/.config/rustdesk; mkdir -p $C
printf "id = \x27987654321\x27\npassword = \x27term-e2e-pw\x27\n" > $C/RustDesk.toml
printf "[options]\ndirect-server = \x27Y\x27\ncustom-rendezvous-server = \x27127.0.0.1\x27\nverification-method = \x27use-permanent-password\x27\napprove-mode = \x27password\x27\nenable-lan-discovery = \x27N\x27\n" > $C/RustDesk2.toml
Xvfb :99 -screen 0 1280x800x24 > /dev/null 2>&1 & sleep 1
export DISPLAY=:99 XDG_SESSION_TYPE=x11 LIBGL_ALWAYS_SOFTWARE=1; openbox > /dev/null 2>&1 &
cd $HOME; exec /usr/bin/rustdesk --server > $HOME/server.log 2>&1'
$P exec $n bash -c 'for i in $(seq 40); do ss -ltn | grep -q :21118 && break; sleep 0.5; done; sleep 3'
$P exec --user 1000 -e HOME=/home/ubuntu -e DISPLAY=:99 -e OUT=/work/logs/$n -e RD_PW=term-e2e-pw -e PYTHONPATH=/work/e2e/pb $n python3 /work/e2e/cmunix.py "$@"
$P exec $n bash -c 'grep -rhE "(_pa|Failed to start|panicked|Failed to connect to connection manager)" /home/ubuntu/.local/share/logs/RustDesk | sed "s/^\[[^]]*\] //" | sort | uniq -c | sort -rn | head -12'
