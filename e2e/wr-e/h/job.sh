#!/bin/bash
# job.sh SECRET WORK OUT: both peers in containers on this runner, only the rendezvous server is elsewhere. During a
# session the runner's own system clock is set back or forward and set right again after the cell.
set -uo pipefail
S=$1; W=$2; OUT=$3; HERE=$(cd "$(dirname "$0")" && pwd)
D=$HOME/rd-wr-clock; mkdir -p $D/e2e $D/run $D/ft $OUT; chmod 777 $D/run
cp -r $HERE/. $D/e2e/; chmod +x $D/e2e/*.sh $D/e2e/*.py $D/e2e/loginctl
cp -f $HERE/p.sh $D/p.sh; chmod +x $D/p.sh
(umask 077; printf '%s:46116\n%s:46117\n' "$(sed -n 1p $S)" "$(sed -n 1p $S)" > $D/e2e/remote; sed -n 2p $S > $D/e2e/remote.key)
cp -a $W/app-r155 $D/app-r155; cp -a $W/app-m $D/app-m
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
cell() { REALCLOCK=1 $D/e2e/cell.sh "$@" > $D/run/last.txt 2>&1; sed -n '1,3p' $D/run/last.txt | cut -c1-240; }
export NETEM="delay 20ms"
first=1
for V in ${BUILDS:-r155 m}; do
  cell $V-webrtc-real-base a $V webrtc both 0 busy
  if [ $first = 1 ]; then
    first=0; f=$D/run/$V-webrtc-real-base/ctl-all.log
    if ! grep -a -q 'rendezvous server:' $f || grep -a 'rendezvous server:' $f | grep -q 'rustdesk\.com'; then echo "configuration not in effect, stopping"; exit 1; fi
  fi
  for r in $(seq ${ROUNDS:-3}); do for STEP in -60 -2 +60; do cell $V-webrtc-real-s$STEP-busy-r$r a $V webrtc both $STEP busy; done; done
  cell $V-webrtc-real-s-60-quiet a $V webrtc both -60 quiet
  NETEM= cell $V-tcp-real-s-60-busy a $V tcp both -60 busy
  NETEM= cell $V-tcp-real-s+60-busy a $V tcp both +60 busy
done
sudo timedatectl set-ntp true 2> /dev/null; sudo systemctl start chrony 2> /dev/null
for c in ha ca; do docker rm -f $c > /dev/null 2>&1; done
cp -r $D/run/. $OUT/ 2> /dev/null; rm -f $OUT/last.txt $OUT/.lock
echo "job done: $(grep -c '^tag=' $OUT/results.txt) cells"
