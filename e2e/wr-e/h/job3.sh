#!/bin/bash
# job3.sh SECRET WORK OUT: file transfers with the same commit built with and without the change, both peers in containers on this runner, only the rendezvous server is elsewhere. During a
# session the runner's own system clock is set back or forward and set right again after the cell.
set -uo pipefail
S=$1; W=$2; OUT=$3; HERE=$(cd "$(dirname "$0")" && pwd)
D=$HOME/rd-wr-clock; mkdir -p $D/e2e $D/run $D/ft $OUT; chmod 777 $D/run
cp -r $HERE/. $D/e2e/; chmod +x $D/e2e/*.sh $D/e2e/*.py $D/e2e/loginctl
cp -f $HERE/p.sh $D/p.sh; chmod +x $D/p.sh
(umask 077; printf '%s:46116\n%s:46117\n' "$(sed -n 1p $S)" "$(sed -n 1p $S)" > $D/e2e/remote; sed -n 2p $S > $D/e2e/remote.key)
for a in r155 m base fix; do cp -a $W/app-$a $D/app-$a; done
. $D/e2e/env.sh
echo "::add-mask::$PW"
IDH=$(shuf -i 200000000-899999999 -n 1); IDC=$(shuf -i 200000000-899999999 -n 1); echo "::add-mask::$IDH"; echo "::add-mask::$IDC"
sudo modprobe sch_netem || true
docker build -q -t rdwre $D/e2e > /dev/null || { echo "image build failed"; exit 1; }
docker network inspect $NET > /dev/null 2>&1 || docker network create --subnet $SUB.0/24 $NET > /dev/null
$D/e2e/peer.sh ha 11 $IDH; $D/e2e/peer.sh ca 12 $IDC
MB=${MB:-64}; ROUNDS=${ROUNDS:-4}
mkdir -p $D/data; head -c $((MB * 1048576)) /dev/urandom > $D/data/f$MB.bin; sha256sum $D/data/f$MB.bin | cut -d' ' -f1 > $D/data/f$MB.bin.sha256; chmod -R a+rX $D/data
srvup() { for c in ca ha; do X $c "pkill -9 -x rustdesk; true" 2>/dev/null; $D/e2e/lopt.sh $c enable-webrtc=Y enable-udp-punch=N enable-ipv6-punch=N enable-tcp-punch=N > /dev/null; done
  XD ha "cd \$HOME && exec $(app $1) --server >> \$HOME/logs/server.log 2>&1"; sleep 8; }
pub() { tail -n 1 | sed -E 's/^xfer tag=[^ ]+ //; s/ size=[0-9]+//; s/ load=[0-9.]+//' | cut -c1-200; }
first=1
for r in $(seq $ROUNDS); do
  order="fix base"; [ $((r % 2)) = 0 ] && order="base fix"
  for V in $order; do
    srvup $V
    for DIR in down up; do
      NETEM="delay 20ms" MAXWAIT=240 $D/e2e/xfer.sh $V-clean-$DIR-$r a $V $DIR $MB 2>&1 | pub
      if [ $first = 1 ]; then
        first=0
        if ! X ca "/work/e2e/lg.sh new none 'rendezvous server:'" | grep -a -q 'rendezvous server:' || X ca "/work/e2e/lg.sh new none 'rendezvous server:'" | grep -a -q 'rustdesk\.com'; then echo "configuration not in effect, stopping"; exit 1; fi
      fi
      NETEM="delay 20ms loss 1%" MAXWAIT=240 $D/e2e/xfer.sh $V-loss-$DIR-$r a $V $DIR $MB 2>&1 | pub
    done
  done
done
for c in ha ca; do docker rm -f $c > /dev/null 2>&1; done
cp $D/run/xfer.txt $OUT/xfer.txt 2> /dev/null
echo "job done: $(grep -c '^xfer' $OUT/xfer.txt) transfers"
