#!/usr/bin/env bash
# PR #17509 Android e2e; runs inside android-emulator-runner. The Linux peer runs in container "srv" on
# this runner and is 10.0.2.2:21118 from the emulator.
#  1. connect once (remote desktop) so the peer gets a recent-session card
#  2. open file transfer from the card's menu
#  3. remote list: sort by Type; local list: sort by Name (flips to descending, which is saved)
#  4. drop the TCP connection on the peer; after the automatic reconnect the remote list keeps Type
#  5. close file transfer and open it again: both lists start from the saved Name descending
set -u
OUT=$RUNNER_TEMP/out
mkdir -p "$OUT/shots" "$OUT/ui"
PKG=com.carriez.flutter_hbb
ID=10.0.2.2
PW=$(cat "$RUNNER_TEMP/pw")
UI="python3 -I $GITHUB_WORKSPACE/e2e/ui.py"
X=$RUNNER_TEMP/cur.xml
NAMES="sub,a.TXT,b.txt,c.dll,zz.dll,d.png,Makefile,README"
NAME_ASC="sub a.TXT b.txt c.dll d.png Makefile README zz.dll"
NAME_DESC="sub zz.dll README Makefile d.png c.dll b.txt a.TXT"
TYPE_ASC="sub Makefile README c.dll zz.dll d.png a.TXT b.txt"
result() { echo "RESULT $1 = $2" | tee -a "$OUT/results.txt"; }
check() { # name actual expected
  if [ "$2" = "$3" ]; then result "$1" "PASS ($2)"; else result "$1" "FAIL (got: $2; want: $3)"; fi
}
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
shot() {
  N=$((N + 1))
  local f
  f=$(printf '%02d-%s' "$N" "$1")
  adb exec-out screencap -p > "$OUT/shots/$f.png"
  if dump; then cp "$X" "$OUT/ui/$f.xml"; $UI list "$X" > "$OUT/ui/$f.txt"; fi
}
tap() { adb shell input tap "$1" "$2"; }
wait_find() { # regex timeout
  local end=$(($(date +%s) + $2))
  while [ "$(date +%s)" -lt "$end" ]; do
    dump && $UI find "$X" "$1" && return 0
    sleep 2
  done
  return 1
}
names() { dump >/dev/null && $UI names "$X" "$NAMES"; }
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
saved_sort() {
  adb shell "grep -rh '^file-transfer-sort' /data/user/0/$PKG/app_flutter/ 2>/dev/null" | tr -d '\r' | head -1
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

open_ft_from_card() { # label
  local xy
  # With the ID field focused, its autocomplete list covers the recent card: a tap there connects.
  if adb shell dumpsys input_method | grep -q 'mInputShown=true'; then adb shell input keyevent 4; sleep 2; fi
  shot "before-card-menu-$1"
  for _ in 1 2 3; do
    dump && xy=$($UI cardmenu "$X" '^10\.0\.2\.2') && break
    xy=''
    sleep 3
  done
  if [ -z "$xy" ]; then shot "no-card-$1"; result "card_$1" missing; return 1; fi
  echo "card menu at $xy, $(date -u +%T)"
  tap $xy
  sleep 2
  shot "card-menu-$1"
  if ! xy=$(wait_find 'Transfer file' 15); then shot "no-menu-$1"; result "menu_$1" missing; return 1; fi
  tap $xy
  login_until "ft-$1" '$UI find "$X" "^Remote$" >/dev/null && [ "$(peer_conns)" -gt 0 ]'
}

remote_list() { # wait until the remote list shows the test files, echo their order
  local xy i got
  xy=$($UI find "$X" '^Remote$') && tap $xy
  for i in $(seq 1 15); do
    sleep 2
    got=$(names)
    case " $got " in *" zz.dll "*) echo "$got"; return 0;; esac
  done
  echo "$got"
}

sort_by() { # Type|Name|Modified|Size
  local xy
  dump && xy=$($UI sortbtn "$X") || { shot "no-sort-button"; return 1; }
  tap $xy
  xy=$(wait_find "^$1\$" 10) || { shot "no-sort-item-$1"; return 1; }
  tap $xy
  sleep 3
}

step "install"
adb root >/dev/null 2>&1
adb wait-for-device
adb shell wm size
adb install -r -g "$GITHUB_WORKSPACE/apk/rustdesk.apk" | tail -1
adb shell settings put secure immersive_mode_confirmations confirmed
# A launcher ANR dialog often follows the first boot; let it pass before the app starts.
sleep 30
dump && xy=$($UI find "$X" '^Wait$') && tap $xy

step "app config: no public rendezvous server"
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 15
adb shell am force-stop "$PKG"
CFGDIR=/data/user/0/$PKG/app_flutter
printf "[options]\ncustom-rendezvous-server = '127.0.0.1'\n" > "$RUNNER_TEMP/RustDesk2.toml"
OWNER=$(adb shell "stat -c %u:%g /data/user/0/$PKG" | tr -d '\r')
adb shell "mkdir -p $CFGDIR"
adb push "$RUNNER_TEMP/RustDesk2.toml" "$CFGDIR/RustDesk2.toml" >/dev/null
adb shell "chown $OWNER $CFGDIR/RustDesk2.toml && chmod 600 $CFGDIR/RustDesk2.toml && restorecon $CFGDIR/RustDesk2.toml; ls -Z $CFGDIR/RustDesk2.toml"
adb logcat -c

step "1. remote desktop once, for the recent-session card"
anr
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 12
anr
shot launched
for i in 1 2 3 4; do
  anr
  dump && ! $UI find "$X" "isn't responding" >/dev/null && xy=$($UI edit "$X" 0) && break
  if xy=$($UI find "$X" '^(OK|Allow|Accept|Agree|Continue|Got it|Wait)$'); then tap $xy; else adb shell input keyevent 4; fi
  sleep 3
  xy=''
done
[ -n "$xy" ] || { shot no-id-field; result id_field missing; exit 0; }
tap $xy; sleep 2
adb shell input text "$ID"; sleep 2
shot typed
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
shot connect-tapped
login_until remote '[ "$(peer_conns)" -gt 0 ] && ! $UI find "$X" "[Pp]assword|Connecting|Logging" >/dev/null' || exit 0
sleep 8
shot remote-desktop
for i in 1 2 3 4 5; do
  dump && $UI cardmenu "$X" '^10\.0\.2\.2' >/dev/null && break
  # Back does not leave the remote page: use the bottom bar's close button, then confirm.
  if xy=$($UI find "$X" '^(OK|Yes|Disconnect|Close)$'); then tap $xy
  elif xy=$($UI bottom "$X" 0); then tap $xy
  else adb shell input keyevent 4; fi
  sleep 3
done
shot home-with-card
# Start the app again so the ID field has no focus and its autocomplete list is gone.
adb shell am force-stop "$PKG"
sleep 2
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 12
anr

step "2. file transfer from the card"
open_ft_from_card first || exit 0
shot ft-open
result saved_sort_at_start "$(saved_sort)"

step "3. remote: Type; local: Name"
check remote_initial "$(remote_list)" "$NAME_ASC"
sort_by Type
check remote_by_type "$(names)" "$TYPE_ASC"
shot remote-by-type
xy=$($UI find "$X" '^Local$') && tap $xy
sleep 3
sort_by Name
shot local-by-name
result local_list_after_name "$(names)"
check saved_after_local_name "$(saved_sort)" "file-transfer-sort = 'name,desc'"
check remote_still_type "$(remote_list)" "$TYPE_ASC"

step "4. drop the connection; the app reconnects"
result connections_before_drop "$(peer_conns)"
docker exec srv ss -K -tn state established '( sport = :21118 )' >/dev/null 2>&1
result connections_right_after_drop "$(peer_conns)"
login_until reconnect '[ "$(peer_conns)" -gt 0 ] && $UI find "$X" "^Remote$" >/dev/null && ! $UI find "$X" "Connecting|Logging|Password required" >/dev/null'
sleep 6
shot after-reconnect
result connections_after_reconnect "$(peer_conns)"
result server_logins "$(docker exec srv sh -c 'grep -ac "Connection opened from" /home/ubuntu/.local/share/logs/RustDesk/server/*.log' 2>/dev/null | tr '\n' ' ')"
check remote_after_reconnect "$(remote_list)" "$TYPE_ASC"
shot remote-after-reconnect

step "5. close file transfer and open it again"
dump && xy=$($UI closebtn "$X") && tap $xy
xy=$(wait_find '^(OK|Yes)$' 10) && tap $xy
sleep 5
shot closed
open_ft_from_card again || exit 0
check remote_reopened "$(remote_list)" "$NAME_DESC"
shot remote-reopened
