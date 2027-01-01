# handid <tag> <before|after> <direct|relay> <m|c|q>: a client that connects by ID sits at the greeter, alice logs in; is the session back afterwards?
. files/hand.sh; . files/fix.sh; [ -e rs.env ] && . ./rs.env
conns() { ss -Htunp 2>/dev/null | grep '"rustdesk"' | awk '{print $1":"$2":"$6}' | grep -vE "127.0.0|\*" | sort | tr '\n' ' '; }
cwatch() { local p= n; while sleep 0.3; do n=$(conns); [ "$n" = "$p" ] || echo "$(date -u +%T.%1N) $n"; p=$n; done; }
handid() {
  local t=$1 v=$2 r=$3 m=$4 a=; [ $r = relay ] && a=--relay; echo "##### $t $v $r login=$m"
  vmreboot 40; watcher; if [ $r = ip ]; then ID=$G; RS=127.0.0.1; else ID=$(vm "rustdesk --get-id" | tail -1); [ ${#ID} -ge 9 ] || echo "no ID"; fi
  xv; rm -rf $W/ch; mkdir -p $W/ch/.config/rustdesk; printf "[options]\ncustom-rendezvous-server = '$RS'\nkey = '$RK'\nallow-auto-update = 'N'\nenable-check-update = 'N'\n" > $W/ch/.config/rustdesk/RustDesk2.toml
  ( cd $W; exec env -u RD_PW -u GH_TOKEN -u XDG_CONFIG_HOME DISPLAY=:1 HOME=$W/ch XDG_RUNTIME_DIR=$W/ch LIBGL_ALWAYS_SOFTWARE=1 setsid dbus-run-session -- $W/cl_$v/usr/share/rustdesk/rustdesk --connect $ID --password $RDPW $a > $W/client.out 2>&1 ) &
  cwatch > cw.txt & local cw=$!; sleep 24; cshot $t-0; echo "before the login: $(conns)"
  conns | grep -q ESTAB || { echo "VOID $t $v $r $m: no session before the login"; kill $cw; client_stop; return; }
  local mp=; [ $m = m ] && { mover & mp=$!; }; echo "login at $(date -u +%T)"; if [ $m = q ]; then type_ $OSPW; mon "sendkey ret"; else cl_type; fi
  local e=$((SECONDS+75)) o= x i=0; while [ $SECONDS -lt $e ]; do x=$(DISPLAY=:1 import -window root $W/s.png; tesseract $W/s.png - --psm 11 2>/dev/null | tr '\n' ' ' | tr -s ' ' | grep -oE "(Connection Error|Failed|Reset|reset|offline|Connecting|Connection closed|Retry|relay|Please|Remote desktop|Waiting).{0,90}" | head -1); [ "${x:0:40}" = "${o:0:40}" ] || { i=$((i+1)); echo "  $(date -u +%T) screen: ${x:-no dialog}"; [ -n "$x" ] && cp $W/s.png $O/c-$t-d$i.png; }; o=$x; sleep 0.5; done
  [ -n "$mp" ] && kill $mp; kill $cw; cshot $t-end; shot $t-guest; echo "after: $(conns)"; echo "-- connections of the client"; tail -14 cw.txt
  echo "-- client log"; cat $(find $W/ch -name '*.log') 2>/dev/null | grep -aE "onnection closed|eset by|onnected|Retry|reconnect|msgbox|punch|relay|irect|Failed|offline|KCP|kcp|error|ERROR" | grep -vE "HTTP|audit|hwcodec" | cut -c12-210 | tail -${LN:-22}
  echo "-- guest"; vm "tail -5 /root/watch.log"
  echo "RESULT $t $v $r $m: session $([ -z "$x" ] && conns | grep -qE "tcp:ESTAB:10.77.0.(2|1:21117)|udp" && echo back || echo "NOT back (${x:0:80})")"
  client_stop
}
