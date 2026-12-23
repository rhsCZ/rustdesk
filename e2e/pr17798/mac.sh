#!/bin/bash
# PR 17798 runner e2e on macOS. The host (`--server`) and the controller (`--connect`) are the same
# user on one runner and meet through a temporary rendezvous/relay server. Prints no ID, address or
# password; everything else goes to <out>, which leaves the runner encrypted.
#   mac.sh <RustDesk.app.zip of the PR> <1.5.5 dmg> <secret.txt> <out dir>
set -u
PRZIP=$1; OLDDMG=$2; SECRET=$3; OUT=$4
HERE=$(cd "$(dirname "$0")" && pwd)
W=/tmp/e2e17798
C="$HOME/Library/Preferences/com.carriez.RustDesk"
L="$HOME/Library/Logs/RustDesk"
PRBIN=/Applications/RustDesk.app/Contents/MacOS/RustDesk
OLDBIN=$W/old/RustDesk.app/Contents/MacOS/RustDesk
FAIL=0
mkdir -p "$OUT" "$W/old"
{ read -r IP; read -r KEY; } < "$SECRET"
PW=$(openssl rand -hex 8)
ID=$(python3 -c 'import random; print(random.SystemRandom().randrange(100000000, 999999999))')
echo "::add-mask::$PW"; echo "::add-mask::$ID"

log() { echo "$(date -u +%H:%M:%S) $*" | tee -a "$OUT/timeline.txt"; }
res() { log "RESULT $1 $2: $3"; [ "$1" = FAIL ] && FAIL=1; return 0; }
verdict() { if [ "$1" = "$2" ]; then echo PASS; else echo FAIL; fi; }
shot() { screencapture -x "$OUT/$1.png" 2>/dev/null || log "   (screencapture failed)"; }
label() { case $1 in "$PRBIN") echo PR ;; *) echo 1.5.5 ;; esac; }
hostlogs() { cat "$L"/server/*.log 2>/dev/null; }
ctllogs() { find "$L" -name '*.log' -not -path '*/server/*' -not -path '*/cm/*' -exec cat {} + 2>/dev/null; }
hcount() { hostlogs | grep -c -- "$1"; }
ccount() { ctllogs | grep -c -- "$1"; }
confirmed() { grep -q '^key_confirmed = true' "$C/RustDesk.toml" 2>/dev/null; }

stophost() { pkill -9 -f "/Contents/MacOS/RustDesk" 2>/dev/null; sleep 3; }
killctl() {
  for p in $(pgrep -f "/Contents/MacOS/RustDesk"); do
    case "$(ps -o command= -p "$p")" in *--server*|*--cm*|*--tray*) ;; *) kill -9 "$p" 2>/dev/null ;; esac
  done
  sleep 2
}
# starthost <bin>: start `--server` and wait until the rendezvous server has answered it.
starthost() {
  local l0; l0=$(hcount 'Latency of')
  nohup "$1" --server >> "$OUT/server-stdout.log" 2>&1 &
  for _ in $(seq 90); do
    if [ "$(hcount 'Latency of')" -gt "$l0" ] && confirmed; then sleep 5; return 0; fi
    sleep 1
  done
  return 1
}
restarthost() { stophost; starthost "$1" || log "   the $(label "$1") host did not come back"; }
# stale <bin>: the host gets a new key pair while the server keeps the old key.
stale() {
  for _ in $(seq 40); do confirmed && break; sleep 1; done
  stophost
  python3 - "$C/RustDesk.toml" <<'PY' || { log "   could not rotate the host key"; return 1; }
import re, sys
p = sys.argv[1]; s = open(p).read()
s2 = re.sub(r'(?m)^key_pair = \[.*\]\s*\n', '', s)
if s2 == s:
    s2 = re.sub(r'(?ms)^key_pair = \[.*?^\]\n', '', s)
assert s2 != s, 'no key_pair'
assert re.search(r'(?m)^key_confirmed = true', s2), 'key not confirmed'
open(p, 'w').write(s2)
PY
  starthost "$1" || { log "   the $(label "$1") host did not come back"; return 1; }
  log "   host key pair replaced; the server keeps the old key ($(label "$1") host)"
}
transport() {
  case $1 in
  tcp) printf "[options]\n" > "$C/RustDesk_local.toml" ;;
  webrtc) printf "[options]\nenable-webrtc = 'Y'\nenable-udp-punch = 'N'\nenable-ipv6-punch = 'N'\nenable-tcp-punch = 'N'\n" > "$C/RustDesk_local.toml" ;;
  esac
}
typcounts() { for t in TCP UDP Relay WebRTC; do printf '%s ' "$(ccount "used to establish $t connection")"; done; }
# attempt <shot name> <bin> <secs> [extra args]: sets A_OUT, A_TYP, A_SEC.
attempt() {
  local name=$1 bin=$2 secs=$3; shift 3
  local v0 h0 i0 s0 t0 t1 i
  v0=$(ccount 'Received first video frame'); h0=$(ccount 'Handshake failed')
  i0=$(ccount 'fall back to non-secure'); s0=$(ccount 'secure_connection ok'); t0=($(typcounts))
  log "== $name: $(label "$bin") controller connects${*:+ ($*)}"
  "$bin" --connect "$ID" --password "$PW" "$@" >> "$OUT/controller-stdout.log" 2>&1 &
  A_OUT=none
  for _ in $(seq "$secs"); do
    sleep 1
    if [ "$(ccount 'Received first video frame')" -gt "$v0" ]; then A_OUT=video; break; fi
    if [ "$(ccount 'Handshake failed')" -gt "$h0" ]; then A_OUT=refused; break; fi
    if [ "$(ccount 'fall back to non-secure')" -gt "$i0" ]; then A_OUT=insecure; break; fi
  done
  A_SEC=no; [ "$(ccount 'secure_connection ok')" -gt "$s0" ] && A_SEC=yes
  [ "$A_OUT" = none ] && [ "$A_SEC" = yes ] && A_OUT=secured-no-video
  t1=($(typcounts)); A_TYP=
  i=0; for t in TCP UDP Relay WebRTC; do [ "${t1[$i]}" -gt "${t0[$i]}" ] && A_TYP="$A_TYP$t "; i=$((i + 1)); done
  A_TYP=${A_TYP% }
  sleep 4
  shot "$name"
  killctl
  sleep 12
  log "   outcome=$A_OUT transport=${A_TYP:-none} secure_connection_ok=$A_SEC"
}
session_ok() { # session_ok <result name> [required transport]
  local v=PASS
  case $A_OUT in video|secured-no-video) ;; *) v=FAIL ;; esac
  [ -n "${2:-}" ] && [ "$A_TYP" != "$2" ] && v=FAIL
  res $v "$1" "outcome=$A_OUT transport=${A_TYP:-none} secure_connection_ok=$A_SEC"
}
# reregistered <result name> <Force-to-update count before> <register_pk count before>
reregistered() {
  local ok=no
  for _ in $(seq 40); do
    if [ "$(hcount 'Force to update pk')" -gt "$2" ] && [ "$(hcount 'due to key not confirmed')" -gt "$3" ]; then ok=yes; break; fi
    sleep 1
  done
  res "$(verdict $ok yes)" "$1" "host log: 'Force to update pk' +$(( $(hcount 'Force to update pk') - $2 )), 'register_pk ... due to key not confirmed' +$(( $(hcount 'due to key not confirmed') - $3 ))"
  sleep 5
}
# One plain datagram from another local socket to each UDP socket of the host process.
datagram() {
  local pid socks
  pid=$(pgrep -f "/Contents/MacOS/RustDesk --server" | head -1)
  socks=$(lsof -nP -a -p "$pid" -iUDP 2>/dev/null | awk 'NR>1{n=$9; sub(/->.*/,"",n); print n}' | sort -u | tr '\n' ' ')
  log "   the host has $(echo $socks | wc -w | tr -d ' ') UDP socket(s)"
  python3 - $socks <<'PY'
import socket, sys
for a in sys.argv[1:]:
    addr, _, port = a.rpartition(':')
    addr = addr.strip('[]')
    targets = [(socket.AF_INET, '127.0.0.1'), (socket.AF_INET6, '::1')] if addr in ('*', '') else \
        [(socket.AF_INET6 if ':' in addr else socket.AF_INET, addr)]
    for fam, t in targets:
        try:
            s = socket.socket(fam, socket.SOCK_DGRAM); s.sendto(b'hello', (t, int(port))); s.close()
        except (OSError, ValueError):
            pass
PY
  sleep 3
}
cap_start() {
  sudo rm -f "$W"/cap-*.pcap
  for i in lo0 en0; do sudo tcpdump -i $i -U -w "$W/cap-$i.pcap" udp > /dev/null 2>&1 & done
  sleep 3
}
cap_stop() { # cap_stop <result name>
  sudo pkill -INT -x tcpdump; sleep 2
  sudo chmod a+r "$W"/cap-*.pcap 2>/dev/null
  python3 "$HERE/dtls.py" "$W"/cap-*.pcap 2>&1 | while IFS= read -r l; do res INFO "$1" "$l"; done
}

log "macOS $(sw_vers -productVersion) $(uname -m)"
log "screen: $(system_profiler SPDisplaysDataType 2>/dev/null | grep -i resolution | head -1 | tr -s ' ')"
ditto -x -k "$PRZIP" /Applications
mnt=$(hdiutil attach -nobrowse -readonly "$OLDDMG" | awk -F'\t' '/\/Volumes\//{print $NF}' | tail -1)
ditto "$mnt/RustDesk.app" "$W/old/RustDesk.app"
hdiutil detach "$mnt" > /dev/null
log "PR build: $(defaults read /Applications/RustDesk.app/Contents/Info.plist CFBundleShortVersionString), zip sha256 $(shasum -a 256 "$PRZIP" | cut -c1-16)"
log "release: $(defaults read "$W/old/RustDesk.app/Contents/Info.plist" CFBundleShortVersionString), dmg sha256 $(shasum -a 256 "$OLDDMG" | cut -c1-16)"

rm -rf "$C" "$L"; mkdir -p "$C"
printf "id = '%s'\npassword = '%s'\n" "$ID" "$PW" > "$C/RustDesk.toml"
cat > "$C/RustDesk2.toml" <<EOF
[options]
custom-rendezvous-server = '$IP:41116'
relay-server = '$IP:41117'
key = '$KEY'
enable-hwcodec = 'N'
enable-lan-discovery = 'N'
enable-check-update = 'N'
approve-mode = 'password'
verification-method = 'use-permanent-password'
allow-hide-cm = 'Y'
EOF
transport tcp

if starthost "$PRBIN"; then
  res PASS "0 registration" "the PR host registered with the rendezvous server over UDP"
else
  res FAIL "0 registration" "the PR host did not register with the rendezvous server"
fi

attempt 01-pr-to-pr "$PRBIN" 60
session_ok "1 PR controller -> PR host"

g0=$(hcount 'Ignored a datagram from')
datagram
g1=$(hcount 'Ignored a datagram from')
res "$(verdict "$([ "$g1" -gt "$g0" ] && echo y)" y)" "2 datagram from another address, PR host" "'Ignored a datagram from' lines: +$((g1 - g0))"

stale "$PRBIN"
f0=$(hcount 'Force to update pk'); r0=$(hcount 'due to key not confirmed')
attempt 03-pr-stale-attempt1 "$PRBIN" 45
res "$(verdict "$A_OUT" refused)" "3a host key stale, PR controller, attempt 1" "outcome=$A_OUT transport=${A_TYP:-none}"
reregistered "3b the host registers its key again" "$f0" "$r0"
attempt 03-pr-stale-attempt2 "$PRBIN" 60
session_ok "3c host key stale, PR controller, attempt 2"

stale "$PRBIN"
f0=$(hcount 'Force to update pk'); r0=$(hcount 'due to key not confirmed')
attempt 04-pr-stale-relay-attempt1 "$PRBIN" 45 --relay
res "$(verdict "$A_OUT" refused)" "4a host key stale, forced relay, attempt 1" "outcome=$A_OUT transport=${A_TYP:-none}"
reregistered "4b the host registers its key again" "$f0" "$r0"
attempt 04-pr-stale-relay-attempt2 "$PRBIN" 60 --relay
session_ok "4c host key stale, forced relay, attempt 2" Relay
rm -rf "$C/peers"

transport webrtc
restarthost "$PRBIN"
cap_start
attempt 05-webrtc-pr-to-pr "$PRBIN" 60
session_ok "5 WebRTC, PR controller -> PR host" WebRTC
cap_stop "5 DTLS hellos"

cap_start
attempt 06-webrtc-old-to-pr "$OLDBIN" 60
session_ok "6 WebRTC, 1.5.5 controller -> PR host" WebRTC
cap_stop "6 DTLS hellos"

transport tcp
stale "$PRBIN"
attempt 07-old-stale "$OLDBIN" 45
res "$(verdict "$A_OUT" insecure)" "7 host key stale, 1.5.5 controller (the release's behaviour)" "outcome=$A_OUT transport=${A_TYP:-none}"

stale "$OLDBIN"
f0=$(hcount 'Force to update pk'); r0=$(hcount 'due to key not confirmed')
attempt 08-old-host-stale-attempt1 "$PRBIN" 45
res "$(verdict "$A_OUT" refused)" "8a 1.5.5 host with a stale key, PR controller, attempt 1" "outcome=$A_OUT transport=${A_TYP:-none}"
reregistered "8b the 1.5.5 host registers its key again" "$f0" "$r0"
attempt 08-old-host-stale-attempt2 "$PRBIN" 60
session_ok "8c 1.5.5 host with a stale key, PR controller, attempt 2"

n0=$(hcount 'Non-protobuf message bytes received')
datagram
n1=$(hcount 'Non-protobuf message bytes received')
res INFO "9 datagram from another address, 1.5.5 host" "'Non-protobuf message bytes received' lines: +$((n1 - n0))"

transport webrtc
restarthost "$OLDBIN"
cap_start
attempt 10-webrtc-pr-to-old "$PRBIN" 60
session_ok "10 WebRTC, PR controller -> 1.5.5 host" WebRTC
cap_stop "10 DTLS hellos"

# Default configuration: the PR host against the public server.
stophost
mv "$C" "$W/config-custom"; mkdir -p "$C"
g0=$(hcount 'Ignored a datagram from'); l0=$(hcount 'Latency of')
nohup "$PRBIN" --server >> "$OUT/server-stdout.log" 2>&1 &
ok=no
for _ in $(seq 90); do confirmed && { ok=yes; break; }; sleep 1; done
sleep 3
res "$(verdict $ok yes)" "11 default configuration, PR host" "key confirmed by the public server: $ok; 'Latency of' lines +$(( $(hcount 'Latency of') - l0 )); 'Ignored a datagram from' lines +$(( $(hcount 'Ignored a datagram from') - g0 ))"
stophost

cp -R "$L" "$OUT/rustdesk-log" 2>/dev/null
log "done, failed=$FAIL"
exit $FAIL
