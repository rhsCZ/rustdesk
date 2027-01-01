. files/cm.sh; . files/exitcm.sh
LIBRUN=53097053887; DTRUN=53094818786
libs() { for a in lib-before lib-after drmtap; do r=$LIBRUN; [ $a = drmtap ] && r=$DTRUN; [ -d $W/$a ] || gh run download $r -R rustdesk/rustdesk -n $a -D $W/$a; done; ls -l $W/lib-*/*.so $W/drmtap/*.so | awk '{print $5,$9}'; }
swaplib() { # before|after: the library of the guest
  for _k in 1 2 3 4; do wait_ssh; vmcp $W/lib-$1/lib-$1.so root@$G:/root/new.so && break; sleep 5; done; vm "systemctl mask suspend.target sleep.target hibernate.target >/dev/null 2>&1"; vm 'systemctl stop rustdesk; pkill -9 -f "[r]ustdesk --"; L=/usr/share/rustdesk/lib/librustdesk.so; cat /root/new.so > $L; restorecon $L 2>/dev/null; sha256sum $L | cut -c1-16; systemctl start rustdesk; sleep 14; pgrep -af "[r]ustdesk --server" | cut -c1-80'
}
swapdrm() { # after|orig
  [ $1 = after ] && vmcp $W/drmtap/libdrmtap-after.so root@$G:/root/dt-after.so
  vm "D=/usr/lib/rustdesk; ls -l \$D; F=\$(readlink -f \$D/libdrmtap.so.0); [ -e /root/dt-orig.so ] || cp \$F /root/dt-orig.so; cat /root/dt-$1.so > \$F; restorecon \$F 2>/dev/null; sha256sum \$F | cut -c1-16; systemctl restart rustdesk"
}
snap() { # what the connection manager could leave behind
  echo "-- $1"; vmsh <<'X'
echo "cm: $(pgrep -u alice -af "rustdesk --cm$" | tr '\n' ' ')"; echo "fuse: $(findmnt -rn -o TARGET,FSTYPE | grep -i fuse | grep -v fusectl | tr '\n' ';')"
for p in $(pgrep -u alice -f "rustdesk --(cm|server)$"); do echo "$(ps -o args= -p $p | cut -c1-60) holds /dev/fuse: $(ls -l /proc/$p/fd 2>/dev/null | grep -c /dev/fuse), tmp files: $(ls -l /proc/$p/fd 2>/dev/null | grep -oE '(/tmp|/dev/shm|/run/user)/[^ ]*' | sort -u | grep -iE 'rust|flut|shm' | head -5 | tr '\n' ' ')"; done
ls -la --time-style=+%T /tmp/RustDesk*/ 2>/dev/null | awk 'NF>6{print $1,$3,$6,$7}' | tr '\n' ';'; echo; echo "sockets: $(ss -xlH | grep -iE 'rustdesk' | awk '{print $5}' | sort | tr '\n' ' ')"
B="unix:path=/run/user/$(id -u alice)/bus"; echo "tray items: $(runuser -u alice -- env DBUS_SESSION_BUS_ADDRESS=$B busctl --user get-property org.kde.StatusNotifierWatcher /StatusNotifierWatcher org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>&1 | cut -c1-200)"
L=$(find /home/alice/.local/share/logs/RustDesk/cm -name '*.log' -printf '%T@ %p\n' | sort -n | tail -1 | cut -d' ' -f2); echo "cm log, last lines:"; tail -4 $L | cut -c12-170; ls /home/alice/.local/share/logs/RustDesk/cm | wc -l
X
}
cmx() { # <variant> <n>: kill test, then normal ends, with a look at the leftovers
  swaplib $1; vmreboot 35; login_q 45; state | grep -v Name=root | cut -c1-120
  cat > $W/py/one.py <<'P'
import rd, sys, time
a = rd.Conn(); a.log_in(); a.hold(6); print('up', flush=True); a.hold(float(sys.argv[1])); a.close()
P
  PYTHONPATH=$W/py python3 $W/py/one.py 14 & sleep 9; snap "$1: session open"; vm 'pkill -9 -u alice -f "rustdesk --server"'; wait; sleep 3; snap "$1: after --server was killed"
  cmexit $1-kill $2; snap "$1: after $2 kills"; cmloop $1-normal 10 5 2>&1 | grep -vE "^\| |hwcodec" | head -60; snap "$1: after the normal ends"
}
