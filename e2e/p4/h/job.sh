#!/bin/bash
# job.sh SECRET WORK OUT: one master commit built with the fork at its base and with the send-path port (p4), both peers
# in containers on this runner, only the rendezvous server is elsewhere. Nothing is disturbed: one 60 s session per
# build, then 256 MiB transfers in both directions, builds alternating.
set -uo pipefail
S=$1; W=$2; OUT=$3; HERE=$(cd "$(dirname "$0")" && pwd)
D=$HOME/rd-p4; mkdir -p $D/e2e $D/run $D/ft $OUT; chmod 777 $D/run
trap 'cp -r $D/run/. $OUT/ 2> /dev/null; rm -f $OUT/last.txt $OUT/.lock' EXIT
cp -r $HERE/. $D/e2e/; chmod +x $D/e2e/*.sh $D/e2e/*.py $D/e2e/loginctl
cp -f $HERE/p.sh $D/p.sh; chmod +x $D/p.sh
(umask 077; printf '%s:48116\n%s:48117\n' "$(sed -n 1p $S)" "$(sed -n 1p $S)" > $D/e2e/remote; sed -n 2p $S > $D/e2e/remote.key)
for a in base p4; do cp -a $W/app-$a $D/app-$a; done
. $D/e2e/env.sh
echo "::add-mask::$PW"
IDH=$(shuf -i 200000000-899999999 -n 1); IDC=$(shuf -i 200000000-899999999 -n 1); echo "::add-mask::$IDH"; echo "::add-mask::$IDC"
docker build -q -t rdwre $D/e2e > /dev/null || { echo "image build failed"; exit 1; }
docker network inspect $NET > /dev/null 2>&1 || docker network create --subnet $SUB.0/24 $NET > /dev/null
$D/e2e/peer.sh ha 11 $IDH; $D/e2e/peer.sh ca 12 $IDC
cell() { REALCLOCK=1 POST=46 $D/e2e/cell.sh "$@" > $D/run/last.txt 2>&1; sed -n '1,3p' $D/run/last.txt | cut -c1-240; }
host() { for c in ca ha; do X $c "pkill -9 -x rustdesk; true" 2> /dev/null; done; sleep 1; XD ha "cd \$HOME && exec $(app $1) --server >> \$HOME/logs/server.log 2>&1"; sleep 8; }
mkdir -p $D/data; head -c $((256 * 1048576)) /dev/urandom > $D/data/f256.bin; sha256sum $D/data/f256.bin | cut -d' ' -f1 > $D/data/f256.bin.sha256; chmod -R a+rX $D/data
echo "cpus=$(nproc) load=$(cut -d' ' -f1-3 /proc/loadavg)"
cell plain-base-1 a base webrtc host noft busy
f=$D/run/plain-base-1/ctl-all.log
if ! grep -a -q 'rendezvous server:' $f || grep -a 'rendezvous server:' $f | grep -q 'rustdesk\.com'; then echo "configuration not in effect, stopping"; exit 1; fi
cell plain-p4-1 a p4 webrtc host noft busy
for c in ha ca; do $D/e2e/lopt.sh $c enable-webrtc=Y enable-udp-punch=N enable-ipv6-punch=N enable-tcp-punch=N > /dev/null; done
for r in 1 2 3 4 5; do for v in base p4; do
  host $v
  $D/e2e/xfer.sh x-$v-down-$r a $v down 256 | cut -c1-240
  $D/e2e/xfer.sh x-$v-up-$r a $v up 256 | cut -c1-240
done; done
for c in ha ca; do docker rm -f $c > /dev/null 2>&1; done
echo "job done: $(grep -c '^tag=' $D/run/results.txt) cells, $(grep -c '^xfer' $D/run/xfer.txt 2> /dev/null) transfers"
