#!/bin/bash
# cell.sh TAG LANE BUILD TRANSPORT SIDE STEP SCREEN
#   One session c$LANE -> h$LANE. At T1 the wall clock seen by the RustDesk processes of SIDE (host|ctl) steps by STEP
#   seconds (libfaketime; the monotonic clock and every other process keep real time).
#   STEP: -2, -60, +60 ... | 0 = library loaded, no step | noft = library not loaded.  SCREEN: busy | quiet.
. $(dirname $0)/env.sh
TAG=$1; L=$2; V=$3; T=$4; SIDE=$5; STEP=$6; SCREEN=$7
HOST=h$L; CTL=c$L; ID=$(cat $D/e2e/id-$HOST)
HOLD=${HOLD:-4}; PRE=${PRE:-10}; POST=${POST:-34}
RUN=$D/run/$TAG; rm -rf $RUN; mkdir -p $RUN; chmod 777 $RUN
case $SIDE in host|both) SC=$HOST;; ctl) SC=$CTL;; esac
if [ "$STEP" = noft ] || [ -n "$REALCLOCK" ]; then FH=; FC=; else FH=$(ftenv $HOST); FC=$(ftenv $CTL); fi
for c in $CTL $HOST; do X $c "pkill -9 -x rustdesk; pkill -f probe.p[y]; pkill -f anim.p[y]; true" 2>/dev/null; done
echo "+0" > $D/ft/$HOST; echo "+0" > $D/ft/$CTL
X $CTL "rm -f \$HOME/.config/rustdesk/peers/$ID.toml"
case $T in
  webrtc) O="enable-webrtc=Y enable-udp-punch=N enable-ipv6-punch=N enable-tcp-punch=N";;
  tcp)    O="enable-webrtc=N enable-udp-punch=N enable-ipv6-punch=N enable-tcp-punch=Y";;
esac
for c in $CTL $HOST; do $D/e2e/lopt.sh $c $O >/dev/null; done
# every process is gone: start from empty logs (the application renames its log file at each start)
for c in $CTL $HOST; do X $c "rm -rf \$HOME/.local/share/logs/RustDesk; : > \$HOME/logs/ctl.log; : > \$HOME/logs/server.log; rm -f \$HOME/logs/.mark-*"; done
for c in $CTL $HOST; do R $c "tc qdisc del dev eth0 root 2>/dev/null; [ -n '$NETEM' ] && tc qdisc add dev eth0 root netem $NETEM; true"; done
sleep 1
X $HOST "/work/e2e/lg.sh mark m0"; X $CTL "/work/e2e/lg.sh mark m0"
XD $HOST "cd \$HOME && exec env $FH $(app $V) --server >> \$HOME/logs/server.log 2>&1"
sleep ${SRVWAIT:-5}
XD $CTL "cd \$HOME && exec env $FC $(app ${CV:-$V}) --connect $ID --password $PW >> \$HOME/logs/ctl.log 2>&1"
video=0; for i in $(seq 60); do [ "$(X $CTL "/work/e2e/lg.sh new m0 'Received first video frame'" | wc -l)" -gt 0 ] && { video=1; break; }; sleep 0.5; done
TR=$(X $CTL "/work/e2e/lg.sh new m0 'used to establish [A-Za-z0-9/ ]* connection'" | tail -n 1 | grep -o 'establish [A-Za-z0-9/ ]* connection' | sed 's/establish //; s/ connection//; s/ /_/g')
sleep $HOLD
if [ $SCREEN = busy ]; then
  XD $HOST "exec python3 /work/e2e/anim.py /work/run/$TAG/anim.log 50 1"; sleep 1
  XD $CTL "exec python3 /work/e2e/probe.py /work/run/$TAG/probe.log $((PRE + POST)) 2"
fi
sleep $PRE
X $HOST "/work/e2e/lg.sh mark m1"; X $CTL "/work/e2e/lg.sh mark m1"
T1=$(date -u +%s.%N)
MONO0=$(python3 -c 'import time; print("%.3f" % (time.time() - time.monotonic()))')
case $STEP in noft|0) ;; *)
  if [ -n "$REALCLOCK" ]; then
    # REALCLOCK: the system clock itself is set; every process on this machine sees it, both peers included
    sudo date -u -s "@$(python3 -c "import time; print('%.3f' % (time.time() + ($STEP)))")" > /dev/null
  else echo "$STEP" > $D/ft/$SC; fi;;
esac
if [ $SCREEN = quiet ]; then
  sleep $((POST - 14))
  XD $HOST "exec python3 /work/e2e/anim.py /work/run/$TAG/anim.log 50 1"; sleep 1
  XD $CTL "exec python3 /work/e2e/probe.py /work/run/$TAG/probe.log 11 2"
  sleep 14
else
  sleep $((POST + 2))
fi
PROCS=$(live $CTL)
FTCHK=-; PSH=0
if [ -n "$REALCLOCK" ]; then
  FTCHK=$(python3 -c "import time; print('%.0f' % (time.time() - time.monotonic() - $MONO0))")
  [ $SCREEN = quiet ] && case $STEP in noft|0) ;; *) PSH=$STEP;; esac
elif [ "$STEP" != noft ]; then FTCHK=$(X $SC "a=\$(env $(ftenv $SC) date +%s); b=\$(date +%s); echo \$((a-b))"); fi
X $HOST "/work/e2e/lg.sh new m1" | sort -u | redact > $RUN/host-after.log
X $CTL  "/work/e2e/lg.sh new m1" | sort -u | redact > $RUN/ctl-after.log
X $HOST "/work/e2e/lg.sh new m0" | sort -u | redact > $RUN/host-all.log
X $CTL  "/work/e2e/lg.sh new m0" | sort -u | redact > $RUN/ctl-all.log
for c in $CTL $HOST; do X $c "pkill -f probe.p[y]; pkill -f anim.p[y]; true" 2>/dev/null; done
X $CTL "pkill -9 -x rustdesk; true" 2>/dev/null
if [ -n "$REALCLOCK" ]; then case $STEP in noft|0) ;; *) sudo date -u -s "@$(python3 -c "import time; print('%.3f' % (time.time() - ($STEP)))")" > /dev/null;; esac; fi
sum=$(python3 $D/e2e/post.py $RUN $T1 $SIDE $STEP $SCREEN $POST $PSH 2>&1 | redact)
( flock 9
  echo "tag=$TAG build=$V${CV:+/ctl=$CV} transport=${TR:-none} path=\"${NETEM:-lan}\" side=$SIDE step=$STEP screen=$SCREEN video=$video ctl_procs_end=$PROCS ft_skew=$FTCHK" >> $D/run/results.txt
  echo "$sum" | sed 's/^/   /' >> $D/run/results.txt ) 9>$D/run/.lock
echo "tag=$TAG transport=${TR:-none} video=$video procs=$PROCS skew=$FTCHK"; echo "$sum" | sed 's/^/   /'
