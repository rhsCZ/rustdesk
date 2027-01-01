. files/mainwin.sh
cat > /tmp/kt.sh <<'X'
. /tmp/env.sh; export $(cut -d= -f1 /tmp/env.sh | sed 's/^export //')
echo 'print("WIN|hello"); workspace.windowList().forEach(w=>print("WIN|"+w.resourceClass+"|"+w.caption+"|"+w.pid))' > /tmp/k2.js; chmod a+r /tmp/k2.js
busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/k2.js kt1; busctl --user tree org.kde.KWin | grep -i script; busctl --user call org.kde.KWin /Scripting/Script0 org.kde.kwin.Script run; busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting start; sleep 1
X
vmcp /tmp/kt.sh root@$G:/tmp/; vm 'T=$(date "+%F %T"); runuser -u alice -- bash /tmp/kt.sh; sleep 1; journalctl --since "$T" --no-pager | tail -15 | cut -c1-200; command -v xdotool wmctrl kdotool'
