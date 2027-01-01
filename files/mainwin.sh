# a real host on the runner (three addresses), a real client with main window in alice's Plasma session
runner_host() {
  xv; sudo ip addr add 10.77.0.11/24 dev tap0 2>/dev/null; sudo ip addr add 10.77.0.12/24 dev tap0 2>/dev/null
  rm -rf $W/hh; mkdir -p $W/hh/.config/rustdesk
  printf "password = '%s'\nkey_confirmed = true\n" $RDPW > $W/hh/.config/rustdesk/RustDesk.toml
  printf "rendezvous_server = '127.0.0.1:21116'\n[options]\ndirect-server = 'Y'\ncustom-rendezvous-server = '127.0.0.1'\nverification-method = 'use-permanent-password'\napprove-mode = 'password'\n" > $W/hh/.config/rustdesk/RustDesk2.toml
  ( exec env -u RD_PW -u GH_TOKEN DISPLAY=:1 HOME=$W/hh XDG_RUNTIME_DIR=$W/hh XDG_SESSION_TYPE=x11 setsid dbus-run-session -- $W/cl/usr/share/rustdesk/rustdesk --server > $W/host.out 2>&1 ) & sleep 8; ss -ltnp | grep 21118 | cut -c1-90
}
mainwin_setup() {
  cat > /tmp/mw.sh <<'X'
. /tmp/env.sh; export $(cut -d= -f1 /tmp/env.sh | sed 's/^export //'); cd /home/alice
kw() { # kwin script text
  printf '%s' "$1" > /tmp/k.js; id=$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/k.js k$RANDOM | awk '{print $2}'); busctl --user call org.kde.KWin /Scripting/Script$id org.kde.kwin.Script run >/dev/null; sleep 1; busctl --user call org.kde.KWin /Scripting/Script$id org.kde.kwin.Script stop >/dev/null; }
list() { kw 'workspace.windowList().forEach(w=>{if((w.resourceClass+"").match(/rustdesk/i)) print("WIN|"+w.caption+"|"+w.frameGeometry.width+"x"+w.frameGeometry.height+"|hidden "+w.hidden+"|minimized "+w.minimized)})'; }
closew() { kw "workspace.windowList().filter(w=>(w.resourceClass+'').match(/rustdesk/i) && (w.caption+'').match(/$1/)).slice(0,${2:-9}).forEach(w=>w.closeWindow())"; }
wl() { busctl --user --json=short call org.kde.KWin /WindowsRunner org.kde.krunner1 Match s "" 2>/dev/null | python3 -c 'import json,sys; [print("WIN|"+str(x[1])) for x in json.load(sys.stdin)["data"][0]]' | sort -u; }
"$@"
X
  vmcp /tmp/mw.sh root@$G:/tmp/; vm 'chmod a+r /tmp/mw.sh /tmp/env.sh'
}
mw() { vm "runuser -u alice -- bash /tmp/mw.sh $*"; }
wins() { local t=$(vm 'date "+%F %T"'); mw list; vm "journalctl --since '$t' --no-pager | grep -o 'WIN|.*' | sort | uniq -c"; }
awake() { vm "runuser -u alice -- bash -c '. /tmp/env.sh; kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false; kwriteconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayWhenIdle false; kwriteconfig6 --file powerdevilrc --group AC --group SuspendAndShutdown --key AutoSuspendAction 0'"; }

fake_host() {
  xv; sudo ip addr add 10.77.0.11/24 dev tap0 2>/dev/null; sudo ip addr add 10.77.0.12/24 dev tap0 2>/dev/null
  pkill -f "[r]ustdesk --server"; cp files/fakehost.py $W/py/; ffmpeg -loglevel error -f lavfi -i testsrc=size=1024x768:rate=1 -frames:v 1 -c:v libvpx -b:v 2M -y $W/py/k.ivf
  ( cd $W/py; exec setsid python3 fakehost.py $W/fake.log k.ivf > $W/fake.out 2>&1 ) & sleep 2; ss -ltnp | grep 21118 | cut -c1-90
}
# mainclose_loop <n> <tag>: main window + three sessions, close the main window first, then the session window
mainclose_loop() {
  local i; for i in $(seq 1 $1); do
    mw "eval '(setsid rustdesk > /tmp/gui$i.out 2>&1 &) ; sleep 7'"
    for a in 10.77.0.1 10.77.0.11 10.77.0.12; do mw "eval '(setsid rustdesk --connect $a --password $RDPW >> /tmp/gui$i.out 2>&1 &) ; sleep 3'"; done; sleep 2
    echo "== $2 $i before: $(mw wl | tr '\n' ' ') procs $(vm 'pgrep -u alice -x rustdesk | wc -l')"; [ $i = 1 ] && shot $2-before
    mw "closew '^RustDesk$'"; sleep 4
    echo "   main closed: $(mw wl | tr '\n' ' ') procs $(vm 'pgrep -u alice -x rustdesk | wc -l')"; [ $i = 1 ] && shot $2-main
    mw "closew '.*'"; sleep 4
    echo "   all closed: $(mw wl | tr '\n' ' ') procs $(vm 'pgrep -u alice -x rustdesk | wc -l') $(vm "grep -ahiE 'fUnicode|eglMakeCurrent|epoxy|abort|segfault|assert' /tmp/gui$i.out | sort | uniq -c | head -3")"; [ $i = 1 ] && shot $2-all
    vm 'pkill -u alice -x rustdesk'; sleep 1
  done; coredumps | grep -v "^ *#" | head -60
}
