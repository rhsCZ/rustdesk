#!/bin/bash
# xfer.sh TAG LANE BUILD DIR MB : one file through a file-transfer session c$LANE -> h$LANE (the host already runs BUILD).
#   DIR = down (host -> controller) | up (controller -> host). NETEM as for cell.sh. Appends one line to run/xfer.txt.
#   cpu_ctl / cpu_host: CPU seconds of each side's RustDesk processes from before the controller starts to the finished file.
. $(dirname $0)/env.sh
TAG=$1; L=$2; V=$3; DIR=$4; MB=$5
HOST=h$L; CTL=c$L; ID=$(cat $D/e2e/id-$HOST)
SRC=/work/data/f$MB.bin; DST=/home/ubuntu/recv/$TAG.bin
if [ $DIR = down ]; then DC=$CTL; JOBS=write_jobs; JSON="{\"id\":1,\"remote\":\"$SRC\",\"to\":\"$DST\",\"show_hidden\":false,\"file_num\":0,\"is_remote\":true,\"auto_start\":true}"
else DC=$HOST; JOBS=read_jobs; JSON="{\"id\":1,\"remote\":\"$DST\",\"to\":\"$SRC\",\"show_hidden\":false,\"file_num\":0,\"is_remote\":false,\"auto_start\":true}"; fi
X $CTL "pkill -9 -x rustdesk; true" 2>/dev/null
for c in $CTL $HOST; do R $c "pkill -f xw.p[y]; tc qdisc del dev eth0 root 2>/dev/null; [ -n '$NETEM' ] && tc qdisc add dev eth0 root netem $NETEM; true"; done
X $DC "mkdir -p /home/ubuntu/recv; rm -f /home/ubuntu/recv/*"
rm -f $D/run/xw-$TAG.txt
X $CTL "rm -rf \$HOME/.local/share/logs/RustDesk; : > \$HOME/logs/ctl.log"
printf "[info]\nusername = 'ubuntu'\nhostname = 'host'\nplatform = 'Linux'\n\n[transfer]\n%s = ['%s']\n" "$JOBS" "$JSON" | $P exec -i --user 1000 -e HOME=/home/ubuntu $CTL bash -c "mkdir -p \$HOME/.config/rustdesk/peers; cat > \$HOME/.config/rustdesk/peers/$ID.toml"
C0=$(R $CTL /work/e2e/cpu.sh); H0=$(R $HOST /work/e2e/cpu.sh)
XD $DC "exec python3 /work/e2e/xw.py $DST /work/run/xw-$TAG.txt ${MAXWAIT:-400}"
XD $CTL "cd \$HOME && exec $(app ${CV:-$V}) --file-transfer $ID --password $PW >> \$HOME/logs/ctl.log 2>&1"
for i in $(seq $(( ${MAXWAIT:-400} * 2 + 20 ))); do [ -s $D/run/xw-$TAG.txt ] && break; sleep 0.5; done
C1=$(R $CTL /work/e2e/cpu.sh); H1=$(R $HOST /work/e2e/cpu.sh)
CPU=$(awk -v c0=$C0 -v c1=$C1 -v h0=$H0 -v h1=$H1 'BEGIN { printf "cpu_ctl=%.2f cpu_host=%.2f", c1 - c0, h1 - h0 }')
res=$(cat $D/run/xw-$TAG.txt 2>/dev/null || echo "secs=none")
SHA=$(X $DC "sha256sum $DST 2>/dev/null | cut -d' ' -f1")
TR=$(X $CTL "/work/e2e/lg.sh new none 'used to establish [A-Za-z0-9/ ]* connection'" | tail -n 1 | grep -o 'establish [A-Za-z0-9/ ]* connection' | sed 's/establish //; s/ connection//; s/ /_/g')
ok=0; [ "$SHA" = "$(cat $D/data/f$MB.bin.sha256)" ] && ok=1
X $CTL "pkill -9 -x rustdesk; true" 2>/dev/null; X $DC "rm -f /home/ubuntu/recv/*"
X $CTL "rm -f \$HOME/.config/rustdesk/peers/$ID.toml"
line="xfer tag=$TAG build=$V${CV:+/ctl=$CV} dir=$DIR mb=$MB path=\"${NETEM:-lan}\" transport=${TR:-none} $res sha_ok=$ok $CPU load=$(cut -d' ' -f1 /proc/loadavg)"
( flock 9; echo "$line" >> $D/run/xfer.txt ) 9>$D/run/.lock
echo "$line"
