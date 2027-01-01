. files/idtest.sh
vmreboot 30; ID=$(vm 'rustdesk --get-id' | tail -1)
one() { rm -rf $W/ch; mkdir -p $W/ch/.config/rustdesk; printf "[options]\ncustom-rendezvous-server = '$RS'\nkey = '$RK'\nenable-check-update = 'N'\n" > $W/ch/.config/rustdesk/RustDesk2.toml
( cd $W; exec env -u RD_PW -u GH_TOKEN -u XDG_CONFIG_HOME DISPLAY=:1 HOME=$W/ch XDG_RUNTIME_DIR=$W/ch LIBGL_ALWAYS_SOFTWARE=1 setsid dbus-run-session -- $W/cl_before/usr/share/rustdesk/rustdesk --connect "$@" --password $RDPW $R > $W/client.out 2>&1 ) & sleep 14; cshot $T; conns; echo; client_stop; }
T=w1 R= one $ID; T=w2 R=--relay one $ID; T=w3 R= one $G; T=w4 R= one $ID/r
vm 'grep -E "password|RustDesk.toml" -c /root/.config/rustdesk/RustDesk.toml; L=$(find / -path "*RustDesk/server*" -name "*CURRENT.log" -printf "%T@ %p\n" 2>/dev/null | sort -n | tail -1 | cut -d" " -f2); echo $L; tail -45 $L | cut -c12-190'
