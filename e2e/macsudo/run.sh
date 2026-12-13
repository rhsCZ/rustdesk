#!/bin/bash
# macOS root CLI commands under plain sudo, which keeps the caller's HOME: which config files they
# touch, and whether the runner user's --server still loads its options and syncs with root.
# usage: run.sh <RustDesk.app> <variant>
set -u
SRC_APP="$1"
VARIANT="$2"
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="${RUNNER_TEMP:-/tmp}/rsudo"
OUT="$WORK/out"
mkdir -p "$WORK/state" "$OUT" "$WORK/clihome"
[ -s "$HERE/logs.pub.pem" ] || { echo "missing logs.pub.pem"; exit 1; }
UID_=$(id -u)
APP=/Applications/RustDesk.app
BIN="$APP/Contents/MacOS/RustDesk"
SVC_LABEL=com.carriez.RustDesk_service
AGT_LABEL=com.carriez.RustDesk_server
DAEMON_PLIST=/Library/LaunchDaemons/$SVC_LABEL.plist
AGENT_PLIST=/Library/LaunchAgents/$AGT_LABEL.plist
USER_PREFS="$HOME/Library/Preferences/com.carriez.RustDesk"
ROOT_PREFS=/var/root/Library/Preferences/com.carriez.RustDesk
USER_LOGS="$HOME/Library/Logs/RustDesk"
ROOT_LOGS=/var/root/Library/Logs/RustDesk
SUMMARY="$OUT/summary.txt"
KEY=api-server
echo "1970-01-01 00:00:00" >"$WORK/state/mark"

step() { echo; echo "=================== $(date +%T) $*"; }

# Throwaway password, written before the first start (AGENTS.md e2e rules); never printed.
write_user_prefs() {
  mkdir -p "$USER_PREFS"
  echo "password = '$(openssl rand -hex 12)'" >"$USER_PREFS/RustDesk.toml"
  {
    echo "[options]"
    echo "direct-server = 'Y'"
    echo "custom-rendezvous-server = '127.0.0.1'"
    echo "relay-server = '127.0.0.1'"
    echo "$KEY = 'http://127.0.0.1:1'"
  } >"$USER_PREFS/RustDesk2.toml"
}

install_services() {
  sudo "$APP/Contents/MacOS/service" --write-plists
  sudo mkdir -p "$ROOT_PREFS"
  sudo cp -f "$USER_PREFS/RustDesk.toml" "$USER_PREFS/RustDesk2.toml" "$ROOT_PREFS/"
  sudo launchctl bootout system/$SVC_LABEL 2>/dev/null || true
  sudo launchctl bootstrap system "$DAEMON_PLIST"
  launchctl bootstrap gui/"$UID_" "$AGENT_PLIST" 2>/dev/null ||
    sudo launchctl bootstrap gui/"$UID_" "$AGENT_PLIST"
}

wait_ready() {
  local i
  for i in $(seq 1 60); do
    if [ -S /tmp/RustDesk-service/ipc_service ] && [ -S /tmp/RustDesk-"$UID_"/ipc ]; then
      echo "sockets ready after ${i}s"
      return 0
    fi
    sleep 1
  done
  echo "sockets not ready after 60s"
  return 1
}

restart_server() {
  launchctl kickstart -k gui/"$UID_"/$AGT_LABEL 2>/dev/null ||
    sudo launchctl kickstart -k gui/"$UID_"/$AGT_LABEL
}

logfiles() {
  sudo find "$USER_LOGS" "$ROOT_LOGS" -type f -name '*.log' 2>/dev/null | sort
}

snap() {
  date '+%Y-%m-%d %H:%M:%S' >"$WORK/state/mark"
}

newlines() {
  local f tag mark
  mark=$(cat "$WORK/state/mark" 2>/dev/null)
  logfiles | while read -r f; do
    tag=$(echo "$f" | sed -e "s|$HOME|~|" -e 's|/Library/Logs/RustDesk||')
    sudo cat "$f" | awk -v m="$mark" -v t="$tag" '/^\[/ { keep = substr($0, 2, 19) >= m } keep { print "[" t "] " $0 }'
  done
}

opt_value() {
  sudo cat "$1/RustDesk2.toml" 2>/dev/null | sed -n "s/^$KEY = '\(.*\)'$/\1/p" | sed 's|http://127.0.0.1:||'
}

owners() {
  echo "owners: user[$(cd "$USER_PREFS" && stat -f '%N=%u:%Lp' RustDesk.toml RustDesk2.toml 2>&1 | tr '\n' ' ')] root[$(sudo sh -c "cd '$ROOT_PREFS' && stat -f '%N=%u:%Lp' RustDesk.toml RustDesk2.toml" 2>&1 | tr '\n' ' ')]"
}

# What the user's running --server holds in memory, read over IPC by a root CLI whose HOME is a
# scratch directory, so the read itself changes no config file.
peek() {
  local k v
  for k in custom-rendezvous-server relay-server $KEY; do
    v=$(sudo env HOME="$WORK/clihome" "$BIN" --option "$k" 2>/dev/null | tail -1)
    printf '%s=[%s] ' "$k" "$v"
  done
  echo
}

# The administrator's command: plain sudo, so HOME stays the runner's.
sudo_option() {
  echo "sudo --option $KEY :$1 -> [$(sudo "$BIN" --option "$KEY" "http://127.0.0.1:$1" 2>&1 | tail -1)]"
}

user_id() {
  "$BIN" --get-id 2>/dev/null | tail -1
}

report() {
  local label=$1 new="$WORK/state/new-$1.txt"
  newlines >"$new"
  cp "$new" "$OUT/new-$label.txt"
  local starts ok push crej lfail
  starts=$(grep -c 'start --server with user' "$new")
  ok=$(grep -cE 'sync config from root|root config is empty' "$new")
  push=$(grep -c 'config updated, sync to root' "$new")
  crej=$(grep -cE 'Configuration sync rejected|sync config to root failed' "$new")
  lfail=$(grep -c 'Failed to load config' "$new")
  echo "RESULT $VARIANT [$label] user=:$(opt_value "$USER_PREFS") root=:$(opt_value "$ROOT_PREFS") server_starts=$starts synced=$ok pushed=$push sync_errors=$crej load_failed=$lfail | $(owners) | server holds: $(peek)" |
    tee -a "$SUMMARY"
  snap
}

step "environment ($VARIANT)"
sw_vers
echo "uid=$UID_ user=$(id -un) HOME under sudo: $(sudo sh -c 'echo $HOME')"

step "install"
write_user_prefs
ditto "$SRC_APP" "$APP"
install_services
wait_ready
sleep 25
ID0=$(user_id)
echo "user ID read: $([ -n "$ID0" ] && echo yes || echo no)"
report install

step "1. plain sudo --option"
sudo_option 2
sleep 5
report sudo-option

step "2. restart the user's --server (as after an update or a reboot)"
restart_server
sleep 25
report restart

step "3. other root CLI management commands under plain sudo"
ID1=$(sudo "$BIN" --get-id 2>/dev/null | tail -1)
echo "sudo --get-id equals the user's ID: $([ -n "$ID1" ] && [ "$ID1" = "$ID0" ] && echo yes || echo no)"
echo "sudo --option $KEY (read) -> [$(sudo "$BIN" --option "$KEY" 2>&1 | tail -1)]"
echo "sudo --password <throwaway> -> [$(sudo "$BIN" --password "$(openssl rand -hex 10)" 2>&1 | tail -1)]"
echo "sudo --set-unlock-pin <throwaway> -> [$(sudo "$BIN" --set-unlock-pin 135790 2>&1 | tail -1)]"
sudo_option 3
sleep 5
report other-commands

step "4. restart the user's --server again"
restart_server
sleep 25
ID2=$(user_id)
echo "user ID unchanged since install: $([ -n "$ID2" ] && [ "$ID2" = "$ID0" ] && echo yes || echo no)"
report final

step "pack the logs (encrypted)"
cd "$OUT" && tar -cf "$WORK/logs.tar" new-*.txt && rm -f new-*.txt
openssl rand -hex 32 >"$WORK/k"
openssl enc -aes-256-cbc -pbkdf2 -salt -pass file:"$WORK/k" -in "$WORK/logs.tar" -out "$OUT/logs.tar.enc"
openssl pkeyutl -encrypt -pubin -inkey "$HERE/logs.pub.pem" -in "$WORK/k" -out "$OUT/logs.key.enc"
rm -f "$WORK/k" "$WORK/logs.tar"
echo
cat "$SUMMARY"
