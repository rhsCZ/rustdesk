#!/bin/bash
# mac.sh term|cm : app/RustDesk.app, --server started as the user
set -u
export OUT=$PWD/out; mkdir -p "$OUT"
export RD_PW=Rd$(openssl rand -hex 8); echo "::add-mask::$RD_PW"
BIN=$PWD/app/RustDesk.app/Contents/MacOS/RustDesk; CFG=$HOME/Library/Preferences/com.carriez.RustDesk; LOGS=$HOME/Library/Logs/RustDesk
mkdir -p "$CFG"; printf "password = '%s'\n" "$RD_PW" > "$CFG/RustDesk.toml"
printf "[options]\ndirect-server = 'Y'\ncustom-rendezvous-server = '127.0.0.1'\nverification-method = 'use-permanent-password'\napprove-mode = 'password'\nenable-lan-discovery = 'N'\nenable-hwcodec = 'N'\n" > "$CFG/RustDesk2.toml"
# Nobody answers the camera prompt on a runner: allow it beforehand for everything that can be asked for it.
allow() {
  for db in "/Library/Application Support/com.apple.TCC/TCC.db" "$HOME/Library/Application Support/com.apple.TCC/TCC.db"; do
    sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier_type,indirect_object_identifier,flags,last_modified) VALUES ('kTCCServiceCamera','$1',$2,2,3,1,0,'UNUSED',0,$(date +%s));" || echo "TCC insert failed: $1"
  done
}
if [ $1 = cam ]; then
  ID=$(defaults read "$PWD/app/RustDesk.app/Contents/Info" CFBundleIdentifier); echo "bundle $ID"
  allow "$ID" 0; for c in "$BIN" /bin/bash /opt/hca/hosted-compute-agent /usr/local/opt/runner/provisioner/provisioner; do allow "$c" 1; done
  sudo pkill -x tccd; sleep 2
fi
"$BIN" --server > "$OUT/server.txt" 2>&1 &
for i in $(seq 60); do nc -z 127.0.0.1 21118 2>/dev/null && break; sleep 1; done; sleep 5
echo "=== $1, $(sw_vers -productVersion), librustdesk $(shasum -a 256 app/RustDesk.app/Contents/Frameworks/liblibrustdesk.dylib | cut -c1-12)"
if [ $1 = cam ]; then
  $PY e2e/t/stypes.py "gone(('camera',))" 2>&1 | tee "$OUT/cam0.txt"
  log show --last 3m --style compact --predicate 'process == "tccd" AND eventMessage CONTAINS "kTCCServiceCamera"' 2>/dev/null | grep -o 'responsible=.\{0,160\}\|authValue=[^,]*\|auth_value[^,]*' | sort | uniq -c | head -8
  $PY e2e/t/stypes.py "together()" "gone()" "pairs(8, combos=[('desktop','camera'),('camera','desktop'),('camera','camera')])" "chain(100, kinds=('camera','desktop'))" "upload()" 2>&1 | tee "$OUT/cam.txt"
elif [ $1 = pairs ]; then
  $PY e2e/t/stypes.py "pairs(4)" 2>&1 | tee "$OUT/pairs.txt"
elif [ $1 = types ]; then
  $PY e2e/t/stypes.py "together()" "gone()" "chain(300)" "upload()" 2>&1 | tee "$OUT/types.txt"
elif [ $1 = term ]; then
  $PY e2e/t/cases.py "exits()" "exit_codes(10)" "reopen_tty()" "detached()" "background()" "half('leave')" "half('kill')" "half('vanish')" "loss(10)" "loss(2, n=60000, rate=512*1024, rcvbuf=8192, label='client reads 512 KiB/s')" "reconnect(3)" "reconnect(1, 'kill')" "wedge('kill')" "wedge('leave')" "wedge('vanish')" "interrupt()" "flood_close()" "takeover()" "reopen()" "exec_sudo()" "held()" 2>&1 | tee "$OUT/term.txt"
else
  $PY e2e/t/cmunix.py "gaps(8)" "chain(200)" 2>&1 | tee "$OUT/cm.txt"
fi
echo "=== why the host closed connections"
grep -rhoE "Connection closed: .*" "$LOGS" 2>/dev/null | sort | uniq -c | sort -rn | head
cp -R "$LOGS" "$OUT/logs" 2>/dev/null; exit 0
