#!/usr/bin/env bash
# PR #17537 e2e; runs inside android-emulator-runner. The Linux peer runs in container "srv" on
# this runner and is 10.0.2.2:21118 from the emulator. A display cutout is emulated with an overlay.
# Update path, in mouse mode with the virtual mouse on, for first (the PR's first commit) and after (its head):
#  1. install master, connect, hide the bottom bar in portrait, close the session (master saves the
#     left/right buttons' default position on close)
#  2. update in place with `adb install -r` (data kept), connect again: portrait screenshot
# Then the fresh-install flow of the earlier run for after: portrait, landscape (cutout on the left),
# drag the right button to the right edge, the other landscape.
set -u
OUT=$RUNNER_TEMP/out/api$API
mkdir -p "$OUT/shots" "$OUT/ui"
PKG=com.carriez.flutter_hbb
ID=10.0.2.2
PW=$(cat "$RUNNER_TEMP/pw")
UI="python3 -I $GITHUB_WORKSPACE/e2e/ui.py"
SHOT="python3 -I $GITHUB_WORKSPACE/e2e/shot.py"
X=$RUNNER_TEMP/cur.xml
result() { echo "RESULT $1 = $2" | tee -a "$OUT/results.txt"; }
step() { echo; echo "===== $1  $(date -u +%FT%TZ)"; }
dump() {
  for _ in 1 2 3; do
    rm -f "$X"
    adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 && adb pull /sdcard/ui.xml "$X" >/dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}
N=0
LAST=''
shot() {
  N=$((N + 1))
  local f
  f=$(printf '%02d-%s' "$N" "$1")
  LAST=$OUT/shots/$f.png
  adb exec-out screencap -p > "$LAST"
  if dump; then cp "$X" "$OUT/ui/$f.xml"; $UI list "$X" > "$OUT/ui/$f.txt"; fi
}
measure() { # label; measures the last shot
  result "$1" "$($SHOT measure "$LAST" "$DPR" 2>&1)"
}
tap() { adb shell input tap "$1" "$2"; }
rotate() { # 0..3
  adb shell wm user-rotation lock "$1" >/dev/null 2>&1 || adb shell settings put system user_rotation "$1"
  sleep 8
  result "rotation_$1" "$(adb shell dumpsys window | tr -d '\r' | grep -o 'mRotation=ROTATION_[0-9]*' | head -1)"
}
peer_conns() { docker exec srv sh -c 'ss -tn state established "( sport = :21118 )" | tail -n +2 | wc -l'; }
collect() {
  adb logcat -d > "$OUT/logcat.txt" 2>/dev/null
  docker exec srv sh -c 'cat /tmp/server.log; cat /home/ubuntu/.local/share/logs/RustDesk/server/*.log' > "$OUT/server.log" 2>/dev/null
  echo; cat "$OUT/results.txt"
}
trap collect EXIT
anr() { # let a launcher ANR dialog pass
  dump && xy=$($UI find "$X" '^Wait$') && { tap $xy; sleep 2; }
  return 0
}

# Answers what stands between a tap and a ready page: the password dialog, Android's folder setup, a retry.
# $1 = label, $2 = shell test that is true once the page is ready.
login_until() {
  local pw_done='' i xy
  for i in $(seq 1 50); do
    sleep 3
    dump || continue
    if [ "${pw_done:-0}" -lt 3 ] && $UI find "$X" '^Password required$' >/dev/null && xy=$($UI edit "$X" 0); then
      shot "password-$1"
      tap $xy; sleep 2
      adb shell input text "$PW"; sleep 1
      # The keyboard moves the dialog up: look for OK again.
      if dump && xy=$($UI find "$X" '^OK$'); then tap $xy; else adb shell input keyevent 66; fi
      pw_done=$((${pw_done:-0} + 1))
      sleep 3
      continue
    fi
    if xy=$($UI find "$X" '^Skip$'); then shot "folder-setup-$1"; tap $xy; continue; fi
    if xy=$($UI find "$X" '^Retry$'); then shot "retry-$1-$i"; tap $xy; continue; fi
    if xy=$($UI find "$X" '^(Got it|Wait)$'); then tap $xy; continue; fi
    if eval "$2"; then result "ready_$1" "yes (password entered: ${pw_done:-no})"; return 0; fi
  done
  shot "not-ready-$1"
  result "ready_$1" no
  return 1
}

push_cfg() { # file content
  local CFGDIR=/data/user/0/$PKG/app_flutter OWNER
  printf "$2" > "$RUNNER_TEMP/$1"
  OWNER=$(adb shell "stat -c %u:%g /data/user/0/$PKG" | tr -d '\r')
  adb shell "mkdir -p $CFGDIR"
  adb push "$RUNNER_TEMP/$1" "$CFGDIR/$1" >/dev/null
  adb shell "chown $OWNER $CFGDIR/$1 && chmod 600 $CFGDIR/$1 && restorecon $CFGDIR/$1; ls -Z $CFGDIR/$1"
}

connect() { # label
  local xy go i
  anr
  adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 12
  anr
  shot "$1-launched"
  xy=''
  for i in 1 2 3 4; do
    anr
    dump && ! $UI find "$X" "isn't responding" >/dev/null && xy=$($UI edit "$X" 0) && break
    if xy=$($UI find "$X" '^(OK|Allow|Accept|Agree|Continue|Got it|Wait)$'); then tap $xy; else adb shell input keyevent 4; fi
    sleep 3
    xy=''
  done
  [ -n "$xy" ] || { shot "$1-no-id-field"; result "$1_id_field" missing; return 1; }
  tap $xy; sleep 2
  adb shell input text "$ID"; sleep 2
  # The arrow button right of the ID field; a clear button sits between them once text is in.
  if dump && go=$(python3 -I -c "
import re,sys,xml.etree.ElementTree as ET
b=[]
for n in ET.parse(sys.argv[1]).iter('node'):
    if n.get('class','').endswith('Button') and n.get('clickable')=='true':
        x0,y0,x1,y1=map(int,re.findall(r'\d+',n.get('bounds')))
        if y0<600: b.append((x0,(x0+x1)//2,(y0+y1)//2))
if b: print(*max(b)[1:])
" "$X") && [ -n "$go" ]; then tap $go; else adb shell input keyevent 66; fi
  sleep 5
  login_until "$1" '[ "$(peer_conns)" -gt 0 ] && ! $UI find "$X" "[Pp]assword|Connecting|Logging" >/dev/null'
}

run_variant() { # before|after
  local V=$1 xy go n
  step "$V: install"
  rotate 0
  adb uninstall "$PKG" >/dev/null 2>&1
  adb install -r -g "$GITHUB_WORKSPACE/apk/$V.apk" | tail -1
  adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 15
  adb shell am force-stop "$PKG"
  # No public rendezvous server; mouse mode is the default, the virtual mouse is a local option.
  push_cfg RustDesk2.toml "[options]\ncustom-rendezvous-server = '127.0.0.1'\n"
  push_cfg RustDesk_local.toml "[options]\nshow-virtual-mouse = 'Y'\n"

  step "$V: connect"
  connect "$V" || { adb shell am force-stop "$PKG"; sleep 3; step "$V: connect again"; connect "$V-retry"; } || return 1
  sleep 8
  shot "$V-portrait-with-bar"

  step "$V: portrait, bottom bar hidden"
  dump && n=$($UI bottom-count "$X") && [ "$n" -gt 0 ] && xy=$($UI bottom "$X" $((n - 1))) && tap $xy
  sleep 3
  shot "$V-portrait"
  measure "${V}_portrait"

  step "$V: landscape"
  rotate 1
  shot "$V-landscape"
  measure "${V}_landscape"

  step "$V: drag the right mouse button to the right edge"
  if xy=$($SHOT rightbtn "$LAST" "$DPR"); then
    set -- $xy
    adb shell input swipe "$1" "$2" "$((W_LAND - 2))" "$2" 1500
    sleep 3
    shot "$V-landscape-dragged"
    measure "${V}_landscape_dragged"
  else
    result "${V}_right_button" "not found"
  fi

  step "$V: the other landscape"
  rotate 3
  shot "$V-landscape-cutout-right"
  measure "${V}_landscape_cutout_right"

  rotate 0
  adb shell am force-stop "$PKG"
}

step "device"
adb root >/dev/null 2>&1
adb wait-for-device
result sdk "$(adb shell getprop ro.build.version.sdk | tr -d '\r')"
adb shell wm size
adb shell wm density
DPR=$(adb shell wm density | tr -d '\r' | awk '/Physical/{print $3 / 160}')
W_LAND=$(adb shell wm size | tr -d '\r' | awk -F'[ x]' '/Physical/{print $4}')
result dpr "$DPR"
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell settings put system accelerometer_rotation 0
rotate 0
adb shell cmd overlay list | tr -d '\r' | grep -i cutout | tee "$OUT/overlays.txt"
CUT=''
for c in hole corner tall double; do
  CUT=$(grep -o "com\.android\.internal\.display\.cutout\.emulation\.$c\$" "$OUT/overlays.txt" | head -1)
  [ -n "$CUT" ] && break
done
[ -n "$CUT" ] || { result cutout "no emulation overlay"; exit 1; }
adb shell cmd overlay enable "$CUT"
sleep 10
result cutout "$CUT: $(adb shell cmd overlay list | tr -d '\r' | grep -F "$CUT")"
adb shell dumpsys display | tr -d '\r' | grep -o 'DisplayCutout{[^}]*}' | head -1 | tee -a "$OUT/results.txt"
# A launcher ANR dialog often follows the first boot; let it pass before the app starts.
sleep 20
anr

hide_bar() {
  local n xy
  dump && n=$($UI bottom-count "$X") && [ "$n" -gt 0 ] && xy=$($UI bottom "$X" $((n - 1))) && tap $xy
  sleep 3
}

# Back on the remote page asks "Are you sure to close the connection?"; OK pops the page, which
# disposes the buttons, and that saves their position.
close_session() { # label
  local xy i
  adb shell input keyevent 4
  sleep 3
  shot "$1-close-dialog"
  if dump && xy=$($UI find "$X" '^OK$'); then tap $xy; else result "$1_close" "no OK button"; return 1; fi
  for i in $(seq 1 10); do
    sleep 2
    [ "$(peer_conns)" -eq 0 ] && break
  done
  shot "$1-closed"
  result "$1_close" "peer connections left: $(peer_conns)"
}

saved_positions() { # label
  result "$1_saved" "$(adb shell "cat /data/user/0/$PKG/app_flutter/RustDesk_local.toml" | tr -d '\r' | grep 'mouse-btn-pos' | tr '\n' ' ')"
}

update_variant() { # first|after
  local V=$1 L=update-$1
  step "$L: install master"
  rotate 0
  adb uninstall "$PKG" >/dev/null 2>&1
  adb install -r -g "$GITHUB_WORKSPACE/apk/before.apk" | tail -1
  adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 15
  adb shell am force-stop "$PKG"
  push_cfg RustDesk2.toml "[options]\ncustom-rendezvous-server = '127.0.0.1'\n"
  push_cfg RustDesk_local.toml "[options]\nshow-virtual-mouse = 'Y'\n"
  saved_positions "$L-fresh"

  step "$L: master session in portrait, then close it"
  connect "$L-master" || { adb shell am force-stop "$PKG"; sleep 3; connect "$L-master-retry"; } || return 1
  sleep 8
  hide_bar
  shot "$L-master-portrait"
  measure "${L}_master_portrait"
  close_session "$L-master" || return 1
  saved_positions "$L-master-closed"

  step "$L: update to $V in place"
  adb shell am force-stop "$PKG"
  result "${L}_install" "$(adb install -r -g "$GITHUB_WORKSPACE/apk/$V.apk" | tail -1 | tr -d '\r')"
  saved_positions "$L-updated"

  step "$L: $V session in portrait"
  connect "$L-$V" || { adb shell am force-stop "$PKG"; sleep 3; connect "$L-$V-retry"; } || return 1
  sleep 8
  hide_bar
  shot "$L-$V-portrait"
  measure "${L}_${V}_portrait"
  close_session "$L-$V"
  saved_positions "$L-$V-closed"
  adb shell am force-stop "$PKG"
}

update_variant first
update_variant after
run_variant after
