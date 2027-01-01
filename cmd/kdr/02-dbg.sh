. files/idtest.sh; cat rs.env; echo; xv
rm -rf $W/ch; mkdir -p $W/ch/.config/rustdesk; printf "[options]\ncustom-rendezvous-server = '$RS'\nkey = '$RK'\nallow-auto-update = 'N'\nenable-check-update = 'N'\n" > $W/ch/.config/rustdesk/RustDesk2.toml; cat $W/ch/.config/rustdesk/RustDesk2.toml
( cd $W; exec env -u RD_PW -u GH_TOKEN DISPLAY=:1 HOME=$W/ch XDG_RUNTIME_DIR=$W/ch LIBGL_ALWAYS_SOFTWARE=1 setsid dbus-run-session -- $W/cl_before/usr/share/rustdesk/rustdesk --connect 123456789 --password x > $W/client.out 2>&1 ) &
for i in 1 2 3 4 5 6; do sleep 2; echo "== $i"; grep -vE "pass|salt|key_pair" $W/ch/.config/rustdesk/RustDesk2.toml | head -12; done
ls -la $W/ch/.config/rustdesk /tmp/RustDesk*; for f in $(find $W/ch -name '*.log'); do echo "== $f"; head -40 $f | cut -c1-200; done; client_stop
