. $W/src/files/wl.sh
# 4996 (rotated screen, reporter had 1.2.1) and 4961 (CPU, reporter had 1.2.0) on Plasma 5.27, the Plasma of KDE neon at that time
vm() { timeout 150 ssh $SSHO -p 2222 root@127.0.0.1 "$@" < /dev/null; }
place() { vm "cat > /tmp/p.js <<P
var l = workspace.clientList(); for (var i = 0; i < l.length; i++) { if (String(l[i].caption).indexOf('Screen Sharing') >= 0) { var g = l[i].frameGeometry; l[i].frameGeometry = {x: 100, y: 294, width: g.width, height: g.height}; l[i].keepAbove = true; workspace.activeClient = l[i]; } }
P
chmod 644 /tmp/p.js"; sess 'dbus-send --session --print-reply --dest=org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript string:p >/dev/null; dbus-send --session --print-reply --dest=org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript string:/tmp/p.js string:p | tail -1; dbus-send --session --print-reply --dest=org.kde.KWin /Scripting org.kde.kwin.Scripting.start >/dev/null'; }
clicks() { local a="582 565" b="618 828"; [ $2 = p ] && { a="1035 318"; b="1099 466"; }; rm -f /tmp/share.txt; ( sleep 8; place; sleep 1; screen $1-dlg; vm "python3 /usr/local/bin/absclick.py $a"; sleep 0.5; vm "python3 /usr/local/bin/absclick.py $b"; echo clicked > /tmp/share.txt ) & }
vm 'setenforce 0; getenforce'
for v in 1.2.0 1.2.1 nightly; do echo "##### $v"; rdpkg $v rpm | tail -4; sleep 5
 pat 0 30; clicks f60-$v l; ( ctl f60-cpu-$v "login wait=30; sleep 4; check; sleep 28; close" | grep -E "LOGIN|picture" ) & sleep 26; cpu 20; wait
 for r in left right inverted; do s=p; [ $r = inverted ] && s=l; sess "timeout 10 kscreen-doctor output.Virtual-1.rotation.$r" >/dev/null 2>&1; sleep 3; pat; clicks f60-$v-$r $s; [ $r = inverted ] && c="click 300 200; click 1800 900" || c="click 300 200; click 1000 1700"; ctl f60-$v-$r "login wait=30; sleep 4; check; shot a; $c; close" | grep -vE "PEERINFO|bars"; patlog BTN 4; done
 sess 'timeout 10 kscreen-doctor output.Virtual-1.rotation.none' >/dev/null 2>&1; sleep 3; done; vm 'setenforce 1'
