. $W/src/files/wl.sh
# 5761 10328 on Plasma 5.27: the dialog is raised and placed first, older releases open it below a full-screen window
place() { vm "cat > /tmp/p.js <<P
var l = workspace.clientList(); for (var i = 0; i < l.length; i++) { if (String(l[i].caption).indexOf('Screen Sharing') >= 0) { var g = l[i].frameGeometry; l[i].frameGeometry = {x: 849, y: 294, width: g.width, height: g.height}; l[i].keepAbove = true; workspace.activeClient = l[i]; } }
P
chmod 644 /tmp/p.js"; sess 'dbus-send --session --print-reply --dest=org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript string:p >/dev/null; dbus-send --session --print-reply --dest=org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript string:/tmp/p.js string:p | tail -1; dbus-send --session --print-reply --dest=org.kde.KWin /Scripting org.kde.kwin.Scripting.start >/dev/null'; }
clicks() { rm -f /tmp/share.txt; ( sleep 8; place; sleep 1; screen $1-dlg; vm 'python3 /usr/local/bin/absclick.py 1331 565'; sleep 0.5; screen $1-dlg2; vm 'python3 /usr/local/bin/absclick.py 1367 828'; echo clicked > /tmp/share.txt ) & }
t() { pat; clicks $1; ctl $1 "login android wait=35; sleep 5; check; shot a; click 300 200; click 1800 900; click 900 500; android $CHARS; sleep 1; enter; close" | grep -v PEERINFO; share_log | tail -1; patlog BTN 6; echo -n "seen:  "; keys_seen; screen $1; }
vm 'getenforce'
echo "##### 1.2.3, SELinux enforcing, the app window is the host"; rdpkg 1.2.3 rpm | tail -1; vm 'systemctl stop rustdesk'; sess_bg gui /usr/bin/rustdesk; sleep 14; t f50-1.2.3-gui; vm 'systemctl -M alice@.host --user stop gui'
vm 'setenforce 0; getenforce'
for v in 1.2.3 1.3.5; do echo "##### $v, SELinux permissive, service"; rdpkg $v rpm | tail -1; sleep 6; t f50-$v; done; vm 'setenforce 1'
echo "##### 1.3.5, SELinux enforcing: does the service start --server"; rdpkg 1.3.5 rpm | tail -4; vm 'grep -a "Failed to start server" /root/.local/share/logs/RustDesk/service/*.log | tail -2 | cut -c1-200'
