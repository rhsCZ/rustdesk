#!/bin/bash
# job4.sh SECRET WORK OUT: a download during which the clock is set back, released build and the same commit built with and without the change, both peers in containers on this runner, only the rendezvous server is elsewhere. During a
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
echo "time sync on this image: $(timedatectl show -p NTP -p NTPSynchronized 2> /dev/null | tr '\n' ' ') services: $(systemctl is-active chrony chronyd systemd-timesyncd 2> /dev/null | tr '\n' ' ')"
echo "its step rule: $(grep -rhs -E '^\s*makestep' /etc/chrony* 2> /dev/null | tr '\n' ';')"
sudo timedatectl set-ntp false 2> /dev/null; sudo systemctl stop chrony chronyd systemd-timesyncd 2> /dev/null
first=1
for r in 1 2; do for V in r155 base fix; do
  MB=${MB:-256} $D/e2e/xstep.sh xstep-$V-$r a $V -2 2>&1 | tail -n 1 | sed -E 's/^xstep tag=[^ ]+ //' | cut -c1-280
  if [ $first = 1 ]; then
    first=0
    if ! X ca "/work/e2e/lg.sh new m0 'rendezvous server:'" | grep -a -q 'rendezvous server:' || X ca "/work/e2e/lg.sh new m0 'rendezvous server:'" | grep -a -q 'rustdesk\.com'; then echo "configuration not in effect, stopping"; exit 1; fi
  fi
done; done
sudo timedatectl set-ntp true 2> /dev/null; sudo systemctl start chrony 2> /dev/null
for c in ha ca; do docker rm -f $c > /dev/null 2>&1; done
mkdir -p $OUT; cp $D/run/xstep.txt $OUT/xstep.txt 2> /dev/null; for d in $D/run/xstep-*; do mkdir -p $OUT/$(basename $d); cp $d/*.log $OUT/$(basename $d)/ 2> /dev/null; done
echo "job done: $(grep -c '^xstep' $OUT/xstep.txt) runs"
