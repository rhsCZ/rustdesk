. $W/src/files/wl.sh
# 6160 2001 8600 on Ubuntu 22.04, GNOME 42.9, PipeWire 0.3.48; every step with a time limit
vm() { timeout 120 ssh $SSHO -p 2222 root@127.0.0.1 "$@" < /dev/null; }
mon() { echo "$*" | sudo timeout 8 socat - UNIX-CONNECT:$W/mon.sock > /dev/null; }
px() { convert /tmp/d.ppm -format "%[fx:int(255*p{$1,$2}.r)] %[fx:int(255*p{$1,$2}.g)] %[fx:int(255*p{$1,$2}.b)]" info:; }
open_dlg() { local a b; a=($(px 880 447)); b=($(px 1000 680)); for c in ${a[@]}; do [ $c -ge 225 ] && [ $c -le 244 ] || return 1; done; for c in ${b[@]}; do [ $c -ge 247 ] && [ $c -le 253 ] || return 1; done; }
dlg() { rm -f /tmp/dlg.txt; ( for i in $(seq ${1:-14}); do sleep 0.7; mon "screendump /tmp/d.ppm"; sleep 0.4; sudo chmod a+r /tmp/d.ppm; if open_dlg; then vm 'python3 /usr/local/bin/absclick.py 995 578 1200 426'; echo "answered at round $i" >> /tmp/dlg.txt; fi; done ) & P=$!; }
dl() { wait $P; echo "-- dialogs: $(cat /tmp/dlg.txt 2>/dev/null | tr '\n' ',')"; }
ctl() { PYTHONPATH=$W/pb timeout 90 python3 $F/wlctl.py "$@"; }
for v in 1.2.3 1.2.0 nightly; do echo "##### $v"; rd $v | tail -2; pat; dlg 14; ctl j20-$v "login wait=40; sleep 10; check; shot a; click 300 200; click 1800 900; map 38,56; close" | grep -v PEERINFO; dl; patlog; vm 'systemctl -M alice@.host --user stop pat'
 for m in windowed full; do echo "-- JavaFX $m"; sess_bg fx "cd /home/alice; java --module-path /usr/share/openjfx/lib --add-modules javafx.controls Fx $m"; sleep 8; dlg 8; ctl j20-fx-$v-$m "login wait=30; sleep 9; click 960 560; click 900 500; map 38,56; android xy; sleep 1; shot a; close" | grep -v PEERINFO; dl; screen j20-fx-$v-$m; vm 'grep -v "^WARN\|^\s*at" /tmp/fx.log'; vm 'systemctl -M alice@.host --user stop fx'; done; done
