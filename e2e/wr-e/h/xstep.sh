#!/bin/bash
# xstep.sh TAG LANE BUILD STEP: one download (host -> controller) over WebRTC with 20 ms delay; 4 s after the first
#   megabyte arrived, this machine's own clock is set by STEP seconds (both peers see it); it is set back afterwards. Appends one line to run/xstep.txt.
. $(dirname $0)/env.sh
TAG=$1; L=$2; V=$3; STEP=$4; MB=${MB:-128}
HOST=h$L; CTL=c$L; ID=$(cat $D/e2e/id-$HOST)
SRC=/work/data/f$MB.bin; DST=/home/ubuntu/recv/$TAG.bin; RUN=$D/run/$TAG; rm -rf $RUN; mkdir -p $RUN; chmod 777 $RUN
[ -s $D/data/f$MB.bin ] || { mkdir -p $D/data; head -c $((MB * 1048576)) /dev/urandom > $D/data/f$MB.bin; sha256sum $D/data/f$MB.bin | cut -d' ' -f1 > $D/data/f$MB.bin.sha256; chmod -R a+rX $D/data; }
for c in $CTL $HOST; do X $c "pkill -9 -x rustdesk; pkill -f samp.p[y]; pkill -f xw.p[y]; true" 2>/dev/null; done
for c in $CTL $HOST; do $D/e2e/lopt.sh $c enable-webrtc=Y enable-udp-punch=N enable-ipv6-punch=N enable-tcp-punch=N > /dev/null; done
for c in $CTL $HOST; do X $c "rm -rf \$HOME/.local/share/logs/RustDesk; : > \$HOME/logs/ctl.log; : > \$HOME/logs/server.log; rm -f \$HOME/logs/.mark-*"; done
for c in $CTL $HOST; do R $c "tc qdisc del dev eth0 root 2>/dev/null; tc qdisc add dev eth0 root netem delay 20ms; true"; done
X $CTL "mkdir -p /home/ubuntu/recv; rm -f /home/ubuntu/recv/*"
JSON="{\"id\":1,\"remote\":\"$SRC\",\"to\":\"$DST\",\"show_hidden\":false,\"file_num\":0,\"is_remote\":true,\"auto_start\":true}"
printf "[info]\nusername = 'ubuntu'\nhostname = 'host'\nplatform = 'Linux'\n\n[transfer]\nwrite_jobs = ['%s']\n" "$JSON" | $P exec -i --user 1000 -e HOME=/home/ubuntu $CTL bash -c "mkdir -p \$HOME/.config/rustdesk/peers; cat > \$HOME/.config/rustdesk/peers/$ID.toml"
X $HOST "/work/e2e/lg.sh mark m0"; X $CTL "/work/e2e/lg.sh mark m0"
XD $HOST "cd \$HOME && exec env $(ftenv $HOST) $(app $V) --server >> \$HOME/logs/server.log 2>&1"; sleep 7
XD $CTL "exec python3 /work/e2e/samp.py $DST /work/run/$TAG/sizes.log 150"
XD $CTL "cd \$HOME && exec $(app $V) --file-transfer $ID --password $PW >> \$HOME/logs/ctl.log 2>&1"
started=0; for i in $(seq 160); do s=$(tail -n 1 $RUN/sizes.log 2>/dev/null | cut -d' ' -f2); [ "${s:-0}" -gt 1048576 ] && { started=1; break; }; sleep 0.25; done
sleep 4
X $HOST "/work/e2e/lg.sh mark m1"; X $CTL "/work/e2e/lg.sh mark m1"
T1=$(python3 -c "import time; print('%.2f' % time.monotonic())")
sudo date -u -s "@$(python3 -c "import time; print('%.3f' % (time.time() + ($STEP)))")" > /dev/null
for i in $(seq 100); do [ "$(tail -n 1 $RUN/sizes.log 2>/dev/null | cut -d' ' -f3)" = 1 ] && break; sleep 1; done
sleep 2
SHA=$(X $CTL "sha256sum $DST 2>/dev/null | cut -d' ' -f1"); ok=0; [ "$SHA" = "$(cat $D/data/f$MB.bin.sha256)" ] && ok=1
X $HOST "/work/e2e/lg.sh new m1" | sort -u | redact > $RUN/host-after.log
X $CTL  "/work/e2e/lg.sh new m1" | sort -u | redact > $RUN/ctl-after.log
sum=$(python3 - $RUN $T1 <<'PY'
import sys, re
run, t1 = sys.argv[1], float(sys.argv[2])
S = [l.split() for l in open(run + '/sizes.log')]
S = [(float(a), int(b), int(c)) for a, b, c in S]
def at(dt):
    v = [s for t, s, f in S if t <= t1 + dt]
    return v[-1] if v else 0
fin = [t for t, s, f in S if f == 1]
mb = lambda x: '%.0f' % (x / 1048576)
# longest time without growth after the step
stall = 0.0; last_t = t1; last_s = at(0)
for t, s, f in S:
    if t < t1: continue
    if s > last_s: stall = max(stall, t - last_t); last_t = t; last_s = s
if not fin: stall = max(stall, S[-1][0] - last_t)
h = open(run + '/host-after.log', errors='replace').read(); c = open(run + '/ctl-after.log', errors='replace').read()
print('mb_at_step=%s +3s=%s +10s=%s +30s=%s end=%s finished=%s longest_stall=%.1fs host_clock_err=%d host_closed=%d host_opened=%d ctl_reset=%d ctl_established_again=%d' % (
    mb(at(0)), mb(at(3)), mb(at(10)), mb(at(30)), mb(S[-1][1]), ('+%.0fs' % (fin[0] - t1)) if fin else 'no', stall,
    h.count('ErrInvalidSystemTime'), len(re.findall(r'Connection closed', h)), len(re.findall(r'Connection opened', h)),
    len(re.findall(r'Reset by the peer', c)), len(re.findall(r'used to establish', c))))
PY
)
sudo date -u -s "@$(python3 -c "import time; print('%.3f' % (time.time() - ($STEP)))")" > /dev/null
for c in $CTL $HOST; do X $c "pkill -9 -x rustdesk; pkill -f samp.p[y]; true" 2>/dev/null; done
X $CTL "rm -f /home/ubuntu/recv/*; rm -f \$HOME/.config/rustdesk/peers/$ID.toml"
line="xstep tag=$TAG build=$V step=$STEP mb=$MB started=$started $sum sha_ok=$ok"
( flock 9; echo "$line" >> $D/run/xstep.txt ) 9>$D/run/.lock
echo "$line"
